import Foundation
import GeoFlyCore

struct DeviceStatus: Equatable {
    enum State: String {
        case starting, none, choose, network, connecting, preparing, ready, locked, untrusted, devmode, unsupported, error
    }
    var state: State = .starting
    var name: String?
    var ios: String?
    var isWireless = false
    var message = "正在啟動…"
}

struct Phone: Identifiable, Equatable {
    var id: String
    var name: String
    var onUSB: Bool
}

/// Runs the bundled Python helper and exchanges JSON lines with it.
@MainActor
final class DeviceHelper {
    enum Event {
        case device(DeviceStatus)
        case phones([Phone], selected: String?)
        case applied(Coordinate)
        case cleared
    }

    var onEvent: ((Event) -> Void)?
    /// Called for every new helper process, before it looks for devices.
    var onStart: (() -> Void)?
    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var stopping = false

    func start() {
        guard let resources = Bundle.main.resourceURL else { return }
        let python = resources.appendingPathComponent("python/bin/python3.13")
        let script = resources.appendingPathComponent("geofly_helper.py")
        let process = Process(), stdin = Pipe(), stdout = Pipe()
        process.executableURL = python
        // -I: ignore the user's own Python settings. -B: never write into the signed bundle.
        process.arguments = ["-I", "-B", "-u", script.path]
            + (ProcessInfo.processInfo.environment["GEOFLY_FAKE"] != nil ? ["--fake"] : [])
            + (ProcessInfo.processInfo.environment["GEOFLY_NO_USB"] != nil ? ["--no-usb"] : [])
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = Self.logHandle() ?? FileHandle.nullDevice
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.receive(data) } }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.exited() } }
        }
        buffer.removeAll()
        do {
            try process.run()
            self.process = process
            input = stdin.fileHandleForWriting
            onStart?()
        } catch {
            onEvent?(.device(DeviceStatus(state: .error, message: "無法啟動連線程式：\(error.localizedDescription)")))
        }
    }

    func set(_ c: Coordinate) { send(["cmd": "set", "lat": c.lat, "lon": c.lon]) }
    func clear() { send(["cmd": "clear"]) }
    func select(_ phone: Phone) { send(["cmd": "select", "udid": phone.id]) }
    func forget(_ phone: Phone) { send(["cmd": "forget", "udid": phone.id]) }
    func allowWiFi(_ on: Bool) { send(["cmd": "wifi", "enabled": on]) }

    /// Closing stdin makes the helper restore the real location, then exit.
    func stop() {
        stopping = true
        try? input?.close()
        let deadline = Date().addingTimeInterval(3)
        while process?.isRunning == true, Date() < deadline { usleep(50_000) }
    }

    private func send(_ message: [String: Any]) {
        guard var data = try? JSONSerialization.data(withJSONObject: message) else { return }
        data.append(0x0A)
        try? input?.write(contentsOf: data)
    }

    private func exited() {
        guard !stopping else { return }
        input = nil
        onEvent?(.device(DeviceStatus(state: .error, message: "連線程式已停止，正在重新啟動…")))
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            MainActor.assumeIsolated { self?.start() }
        }
    }

    private func receive(_ data: Data) {
        buffer.append(data)
        while let end = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<end]
            if let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any] { handle(json) }
            buffer.removeSubrange(buffer.startIndex...end)
        }
    }

    private func handle(_ json: [String: Any]) {
        switch json["event"] as? String {
        case "device":
            onEvent?(.device(DeviceStatus(
                state: DeviceStatus.State(rawValue: json["state"] as? String ?? "") ?? .error,
                name: json["name"] as? String, ios: json["ios"] as? String,
                isWireless: json["link"] as? String == "wifi",
                message: json["message"] as? String ?? "")))
        case "devices":
            let phones = (json["devices"] as? [[String: Any]] ?? []).compactMap { item -> Phone? in
                guard let id = item["udid"] as? String, let name = item["name"] as? String else { return nil }
                return Phone(id: id, name: name, onUSB: item["usb"] as? Bool ?? false)
            }
            onEvent?(.phones(phones, selected: json["selected"] as? String))
        case "applied":
            if let lat = json["lat"] as? Double, let lon = json["lon"] as? Double {
                onEvent?(.applied(Coordinate(lat, lon)))
            }
        case "cleared": onEvent?(.cleared)
        default: break
        }
    }

    private static func logHandle() -> FileHandle? {
        let url = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/GeoFly.log")
        FileManager.default.createFile(atPath: url.path, contents: nil)  // fresh log each launch
        return try? FileHandle(forWritingTo: url)
    }
}
