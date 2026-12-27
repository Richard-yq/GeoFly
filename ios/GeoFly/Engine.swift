import CoreLocation
import Foundation
import Network
import Observation

/// Owns the Rust core. Keeps the phone at `wanted`, reconnecting by itself.
@MainActor @Observable
final class Engine {
    enum Phase: Equatable {
        case idle
        case connecting(String)
        case holding
        case reconnecting
        case restoring
        case failed(String)
    }

    private(set) var phase = Phase.idle
    /// What the iPhone confirmed. nil means it reports its real GPS location.
    private(set) var applied: Coordinate?
    /// True while the WireGuard app is talking to us.
    private(set) var linked = false
    private(set) var hasPairing = false
    private(set) var onWiFi = true
    private(set) var detail = ""
    let configFile: URL?
    let background = BackgroundKeeper()

    @ObservationIgnored private(set) var wanted: Coordinate?
    @ObservationIgnored private var core: OpaquePointer?
    @ObservationIgnored private var pairing = Data()
    /// A session exists from `begin` until its "ended" or "failed" event.
    @ObservationIgnored private var active = false
    @ObservationIgnored private var closing = false
    @ObservationIgnored private var heldOnce = false
    @ObservationIgnored private var retries = 0
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private let network = NWPathMonitor(requiredInterfaceType: .wifi)

    private var pairingFile: URL { URL.applicationSupportDirectory.appending(path: "phone.pairing") }

    init() {
        let folder = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let keys = Self.keys(in: folder)
        configFile = Self.writeConfig(keys)
        core = gf_engine_new(keys, { context, json in
            guard let context else { return }
            let engine = Unmanaged<Engine>.fromOpaque(context).takeUnretainedValue()
            let data = Data(String(cString: json).utf8)
            // The main queue keeps events in order; separate tasks might not.
            DispatchQueue.main.async { MainActor.assumeIsolated { engine.receive(data) } }
        }, Unmanaged.passUnretained(self).toOpaque())
        if core == nil { phase = .failed("無法啟動連線核心") }
        network.pathUpdateHandler = { [weak self] path in
            let wifi = path.status == .satisfied
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self, self.onWiFi != wifi else { return }
                self.onWiFi = wifi
                Log.write("wifi \(wifi)")
            } }
        }
        network.start(queue: .global())
        collectPairing()
        #if targetEnvironment(simulator)
        linked = true
        #endif
    }

    // MARK: Commands

    func set(_ place: Coordinate) {
        wanted = place
        if active, !closing {
            send(place)
        } else if !active, retry == nil {
            heldOnce = false
            retries = 0
            begin()
        }  // Otherwise the next session picks up `wanted`.
    }

    func clear() {
        wanted = nil
        retry?.cancel()
        retry = nil
        if active {
            closing = true
            phase = .restoring
            #if targetEnvironment(simulator)
            simulate(["cleared", "ended"], after: 0.3)
            #else
            if let core { gf_engine_clear(core) }
            #endif
        } else {
            finish(.idle)
        }
    }

    private func begin() {
        guard let wanted else { return }
        active = true
        closing = false
        if phase != .reconnecting { phase = .connecting("準備連線") }
        background.start()
        send(wanted)
    }

    private func send(_ place: Coordinate) {
        #if targetEnvironment(simulator)
        simulated = place
        simulate(["applied"], after: heldOnce ? 0.02 : 0.6)
        #else
        guard let core else { return }
        pairing.withUnsafeBytes {
            gf_engine_set(core, $0.bindMemory(to: UInt8.self).baseAddress, $0.count, nil, place.lat, place.lon)
        }
        #endif
    }

    /// Ends the simulation for good.
    private func finish(_ last: Phase) {
        wanted = nil
        applied = nil
        phase = last
        background.stop()
    }

    // MARK: Events

    private struct Message: Decodable {
        var event: String
        var step: String?
        var detail: String?
        var ok: Bool?
        var lat: Double?
        var lon: Double?
    }

    private func receive(_ data: Data) {
        guard let message = try? JSONDecoder().decode(Message.self, from: data) else { return }
        switch message.event {
        case "step":
            if case .connecting = phase { phase = .connecting(Self.working[message.step ?? ""] ?? "連線中") }
        case "applied":
            guard !closing, let lat = message.lat, let lon = message.lon else { return }
            if phase != .holding { Log.write("holding") }
            Log.beat()
            applied = Coordinate(lat, lon)
            phase = .holding
            heldOnce = true
            retries = 0
            detail = ""
        case "ended", "failed":
            sessionEnded(message)
        case "link":
            linked = message.ok == true
            Log.write("link \(linked)")
        case "tunnel" where message.ok == false:
            Log.write("tunnel \(message.detail ?? "")")
        default:
            break
        }
    }

    private func sessionEnded(_ message: Message) {
        active = false
        closing = false
        applied = nil
        Log.write("\(message.event) \(message.step ?? "") \(message.detail ?? "")")
        guard wanted != nil else { return finish(.idle) }
        guard message.event == "failed" else { return begin() }  // moved again while restoring
        let step = message.step ?? ""
        detail = [step, message.detail].compactMap { $0 }.joined(separator: ": ")
        if heldOnce, step != "pairing", step != "file" {
            phase = .reconnecting
            retries += 1
            let wait = Double(min(retries, 5) * 2 - 1)
            retry = Task { [weak self] in
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled, let self else { return }
                self.retry = nil
                self.begin()
            }
        } else {
            finish(.failed(explain(step)))
        }
    }

    private func explain(_ step: String) -> String {
        switch step {
        case "reach" where !linked: "通道沒有開啟，請打開 WireGuard 的 GeoFly 開關"
        case "reach" where !onWiFi: "只有行動網路時，請先開飛航模式再傳送，成功後即可關閉"
        case "reach": "連不到這支 iPhone，請確認已連上 Wi‑Fi"
        case "file", "pairing": "配對已失效，請接上 Mac 重新配對"
        case "tunnel": "無法建立安全通道，請再試一次"
        case "developer": "開發者服務沒有回應，請確認已開啟「開發者模式」"
        case "location": "無法開啟定位模擬，請再試一次"
        default: "連線中斷，已恢復真實位置"
        }
    }

    private static let working = [
        "reach": "尋找這支 iPhone", "pairing": "驗證配對", "tunnel": "建立安全通道",
        "developer": "開啟開發者服務", "location": "開啟定位模擬",
    ]

    // MARK: Pairing file

    /// GeoFly on the Mac drops the pairing file into Documents. Move it somewhere
    /// the Files app cannot see, because it is a key to this phone.
    func collectPairing() {
        let dropped = URL.documentsDirectory.appending(path: "GeoFly.pairing")
        if FileManager.default.fileExists(atPath: dropped.path), importPairing(dropped) {
            try? FileManager.default.removeItem(at: dropped)
        }
        pairing = (try? Data(contentsOf: pairingFile)) ?? Data()
        hasPairing = !pairing.isEmpty
        #if targetEnvironment(simulator)
        hasPairing = hasPairing || UserDefaults.standard.bool(forKey: "paired")
        #endif
    }

    @discardableResult
    func importPairing(_ source: URL) -> Bool {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: source),
              let content = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              content["private_key"] != nil else { return false }
        do {
            try data.write(to: pairingFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var url = pairingFile
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
        } catch { return false }
        pairing = data
        hasPairing = true
        return true
    }

    // MARK: Tunnel keys

    private static func keys(in folder: URL) -> String {
        let file = folder.appending(path: "tunnel.keys")
        if let saved = try? String(contentsOf: file, encoding: .utf8), take(gf_wireguard_config(saved)) != nil {
            return saved
        }
        let keys = take(gf_keys_new()) ?? ""
        try? Data(keys.utf8).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return keys
    }

    private static func writeConfig(_ keys: String) -> URL? {
        guard let config = take(gf_wireguard_config(keys)) else { return nil }
        // WireGuard names the tunnel after the file.
        let url = URL.temporaryDirectory.appending(path: "GeoFly.conf")
        do { try Data(config.utf8).write(to: url, options: .atomic) } catch { return nil }
        return url
    }

    private static func take(_ string: UnsafeMutablePointer<CChar>?) -> String? {
        guard let string else { return nil }
        defer { gf_string_free(string) }
        return String(cString: string)
    }

    // MARK: Simulator

    #if targetEnvironment(simulator)
    // The simulator has no developer services, so it plays the phone's part.
    // Launch with "-drop 5" to lose the connection once, 5 s after it holds.
    @ObservationIgnored private var simulated = Coordinate(0, 0)
    @ObservationIgnored private var dropped = false

    private func simulate(_ events: [String], after delay: Double) {
        let place = simulated
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.active else { return }
            for event in events {
                self.receive(Data(#"{"event":"\#(event)","lat":\#(place.lat),"lon":\#(place.lon)}"#.utf8))
            }
            let drop = UserDefaults.standard.double(forKey: "drop")
            guard drop > 0, !self.dropped, self.phase == .holding else { return }
            self.dropped = true
            DispatchQueue.main.asyncAfter(deadline: .now() + drop) {
                self.receive(Data(#"{"event":"failed","step":"connection","detail":"test"}"#.utf8))
            }
        }
    }
    #endif
}

/// Keeps the app running behind other apps and the lock screen, because the place
/// is only held while the app runs.
@MainActor @Observable
final class BackgroundKeeper: NSObject, CLLocationManagerDelegate {
    private(set) var authorization = CLAuthorizationStatus.notDetermined
    @ObservationIgnored private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        authorization = manager.authorizationStatus
        // iOS may suspend an app that asks for less accuracy than this, filters by
        // distance, or hides the background indicator.
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true
    }

    var isAllowed: Bool { authorization == .authorizedWhenInUse || authorization == .authorizedAlways }

    func ask() { manager.requestWhenInUseAuthorization() }

    func start() {
        if authorization == .notDetermined { ask() }
        manager.allowsBackgroundLocationUpdates = true
        manager.startUpdatingLocation()
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        MainActor.assumeIsolated { authorization = status }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {}
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

/// A short log of connection events, without any locations.
@MainActor
enum Log {
    static let file = URL.cachesDirectory.appending(path: "GeoFly.log")
    private static var last = Date.distantPast

    static func write(_ text: String) {
        let line = Data("\(Date().formatted(.iso8601)) \(text)\n".utf8)
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if size < 200_000, let handle = try? FileHandle(forWritingTo: file) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            try? line.write(to: file, options: .completeFileProtectionUntilFirstUserAuthentication)
        }
    }

    /// Notes at most every 30 s that the place is still held.
    static func beat() {
        guard Date().timeIntervalSince(last) > 30 else { return }
        last = Date()
        write("still holding")
    }
}
