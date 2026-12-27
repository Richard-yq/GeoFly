import Foundation
import Observation

/// Signs and installs the iPhone version, and keeps its seven-day signature fresh.
@MainActor @Observable
final class IPhoneInstaller {
    enum State: Equatable {
        case idle
        case working(String)
        case done(needsTrust: Bool)
        case failed(String)
    }

    private(set) var state = State.idle
    /// When the signature on each phone runs out, by phone.
    private(set) var expiry: [String: Date] = [:] {
        didSet { defaults.set(expiry, forKey: "iphoneExpiry") }
    }
    var autoRenew = false { didSet { defaults.set(autoRenew, forKey: "autoRenew") } }
    var isWorking: Bool { if case .working = state { true } else { false } }

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var lastTry = Date.distantPast

    init() {
        expiry = defaults.dictionary(forKey: "iphoneExpiry") as? [String: Date] ?? [:]
        autoRenew = defaults.bool(forKey: "autoRenew")
    }

    func reset() { if !isWorking { state = .idle } }

    func install(on phone: Phone) { run(phone.id, quietly: false) }

    /// Called often; renews at most once an hour, in the last two days.
    func renewIfNeeded(_ phone: String?) {
        guard autoRenew, let phone, let end = expiry[phone], end.timeIntervalSinceNow < 2 * 86400,
              Date().timeIntervalSince(lastTry) > 3600 else { return }
        run(phone, quietly: true)
    }

    private func run(_ udid: String, quietly: Bool) {
        guard process == nil, let resources = Bundle.main.resourceURL else { return }
        lastTry = Date()
        if !quietly { state = .working("準備中") }
        let process = Process(), output = Pipe()
        process.executableURL = resources.appendingPathComponent("python/bin/python3.13")
        process.arguments = ["-I", "-B", "-u", resources.appendingPathComponent("install_iphone.py").path,
                             "--udid", udid, "--source", resources.appendingPathComponent("iphone").path,
                             "--pair-tool", resources.appendingPathComponent("geofly-probe").path]
            + (quietly ? ["--renew"] : [])
        process.standardOutput = output
        let log = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Logs/GeoFly-iPhone.log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        process.standardError = (try? FileHandle(forWritingTo: log)) ?? FileHandle.nullDevice
        do { try process.run() } catch {
            if !quietly { state = .failed("無法啟動安裝程式") }
            return
        }
        self.process = process
        Task {
            do {
                for try await line in output.fileHandleForReading.bytes.lines { receive(line, udid, quietly) }
            } catch {}
            self.process = nil
            if isWorking { state = .failed("安裝程式意外停止，請再試一次") }
        }
    }

    private struct Message: Decodable {
        var step: String?
        var done: Bool?
        var expires: String?
        var trust: Bool?
        var message: String?
    }

    private func receive(_ line: String, _ udid: String, _ quietly: Bool) {
        guard let message = try? JSONDecoder().decode(Message.self, from: Data(line.utf8)) else { return }
        if message.done == true {
            if let text = message.expires, let date = ISO8601DateFormatter().date(from: text) { expiry[udid] = date }
            if !quietly { state = .done(needsTrust: message.trust == true) }
        } else if !quietly {
            if let step = message.step { state = .working(step) }
            if let text = message.message { state = .failed(text) }
        }
    }
}
