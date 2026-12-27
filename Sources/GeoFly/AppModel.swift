import CoreLocation
import GeoFlyCore
import MapKit
import Observation
import SwiftUI

extension Coordinate {
    var cl: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
    init(_ c: CLLocationCoordinate2D) { self.init(c.latitude, c.longitude) }
}

struct Place: Codable, Identifiable, Equatable {
    var id: Coordinate { coordinate }
    var title: String
    var subtitle = ""
    var coordinate: Coordinate
}

enum Mode: String, CaseIterable, Identifiable {
    case teleport = "定點", route = "路線", joystick = "搖桿"
    var id: Self { self }
    var icon: String {
        switch self {
        case .teleport: "mappin.and.ellipse"
        case .route: "point.topleft.down.to.point.bottomright.curvepath"
        case .joystick: "dpad"
        }
    }
}

enum Pace: String, CaseIterable, Identifiable {
    case walk, bike, drive
    var id: Self { self }
    var icon: String {
        switch self { case .walk: "figure.walk"; case .bike: "bicycle"; case .drive: "car.fill" }
    }
    var label: String {
        switch self { case .walk: "步行"; case .bike: "單車"; case .drive: "開車" }
    }
    var kmh: Double {
        switch self { case .walk: 5; case .bike: 18; case .drive: 50 }
    }
}

@MainActor @Observable
final class AppModel {
    var installer = IPhoneInstaller()
    // Device
    private(set) var device = DeviceStatus()
    private(set) var phones: [Phone] = []
    private(set) var selectedPhone: String?
    /// What the iPhone confirmed. nil means it reports its real GPS location.
    private(set) var applied: Coordinate?
    var isReady: Bool { device.state == .ready }
    var wifiEnabled = true {
        didSet {
            defaults.set(wifiEnabled, forKey: "wifi")
            helper.allowWiFi(wifiEnabled)
        }
    }

    // Map
    var mode: Mode = .teleport { didSet { if mode != oldValue { modeChanged(from: oldValue) } } }
    var camera: MapCameraPosition = .automatic
    @ObservationIgnored var lastCamera: MapCamera?
    @ObservationIgnored var visibleRegion: MKCoordinateRegion?
    var satellite = false
    var following = false
    var pin: Place?
    var toast: String?

    // Movement
    var speed: Double = 5 { didSet { defaults.set(speed, forKey: "speed") } }
    private(set) var waypoints: [Coordinate] = []
    private(set) var routePath: [Coordinate] = []
    private(set) var isRouting = false
    var followRoads = true { didSet { if followRoads != oldValue { rebuildRoute() } } }
    var loopMode: LoopMode = .once
    private(set) var walker: RouteWalker?
    private(set) var isPlaying = false
    var stick: CGSize = .zero  // -1...1, y down
    private(set) var pressedKeys: Set<UInt16> = []

    // Saved places
    private(set) var favorites: [Place] = [] { didSet { save(favorites, "favorites") } }
    private(set) var recents: [Place] = [] { didSet { save(recents, "recents") } }

    /// Where the simulation should be, ahead of the phone's confirmation.
    @ObservationIgnored private var commanded: Coordinate?
    @ObservationIgnored private let helper = DeviceHelper()
    @ObservationIgnored private let defaults = UserDefaults.standard
    /// Keys pressed since the last tick, so a quick tap still moves one step.
    @ObservationIgnored private var tappedKeys: Set<UInt16> = []
    @ObservationIgnored private var lastTick = Date()
    @ObservationIgnored private var routeTask: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var nameTask: Task<Void, Never>?
    @ObservationIgnored private var legCache: [String: [Coordinate]] = [:]
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored private var started = false

    init() {
        favorites = load("favorites")
        recents = load("recents")
        if defaults.object(forKey: "speed") != nil { speed = min(max(defaults.double(forKey: "speed"), 1), 120) }
        if defaults.object(forKey: "wifi") != nil { wifiEnabled = defaults.bool(forKey: "wifi") }
        let start = recents.first?.coordinate ?? Coordinate(25.033964, 121.564468)
        camera = .camera(MapCamera(centerCoordinate: start.cl, distance: 6000))
    }

    func start() {
        guard !started else { return }
        started = true
        helper.onEvent = { [weak self] in self?.handle($0) }
        helper.onStart = { [weak self] in
            guard let self else { return }
            self.helper.allowWiFi(self.wifiEnabled)
        }
        helper.start()
        Task { [weak self] in
            while let self {
                self.tick()
                self.installer.renewIfNeeded(self.selectedPhone)
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    func shutdown() { helper.stop() }

    // MARK: Device events

    private func handle(_ event: DeviceHelper.Event) {
        switch event {
        case .device(let status):
            let wasReady = isReady
            device = status
            if wasReady, !isReady {
                applied = nil
                // tick() waits for the phone, so a route carries on by itself.
                if isPlaying { show("連線中斷，恢復後會繼續移動") }
            }
            // A restarted helper has forgotten the target, so tell it again.
            if isReady, let commanded { helper.set(commanded) }
        case .phones(let list, let selected):
            phones = list
            selectedPhone = selected
        case .applied(let c):
            if commanded != nil { applied = c }
        case .cleared:
            if commanded == nil { applied = nil }
        }
    }

    // MARK: Choosing an iPhone

    func use(_ phone: Phone) {
        guard phone.id != selectedPhone else { return }
        endSimulation()  // the location belongs to the previous phone
        selectedPhone = phone.id
        helper.select(phone)
        show("切換到\(phone.name)")
    }

    func forget(_ phone: Phone) {
        if phone.id == selectedPhone { endSimulation() }
        helper.forget(phone)
    }

    /// The name, with part of the identifier added when two phones share a name.
    func label(_ phone: Phone) -> String {
        phones.filter { $0.name == phone.name }.count > 1 ? "\(phone.name)（\(phone.id.suffix(4))）" : phone.name
    }

    private func command(_ c: Coordinate) {
        commanded = c
        helper.set(c)
        if activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleSystemSleepDisabled], reason: "Simulating location")
        }
    }

    // MARK: Teleport

    func mapClicked(_ c: Coordinate) {
        switch mode {
        case .teleport, .joystick: drop(Place(title: "已選位置", coordinate: c), lookUpName: true)
        case .route: addWaypoint(c)
        }
    }

    func drop(_ place: Place, lookUpName: Bool = false) {
        nameTask?.cancel()
        pin = place
        guard lookUpName else { return }
        nameTask = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let location = CLLocation(latitude: place.coordinate.lat, longitude: place.coordinate.lon)
            guard let found = try? await CLGeocoder().reverseGeocodeLocation(location).first,
                  !Task.isCancelled, pin?.coordinate == place.coordinate else { return }
            pin?.title = found.name ?? place.title
            pin?.subtitle = [found.locality, found.administrativeArea, found.country]
                .compactMap { $0 }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
                .joined(separator: "・")
        }
    }

    func choose(_ place: Place) {
        if mode == .route { addWaypoint(place.coordinate) } else { drop(place, lookUpName: place.subtitle.isEmpty) }
        fly(to: place.coordinate)
    }

    func teleport() {
        guard isReady, let pin else { return }
        stopRoute()
        command(pin.coordinate)
        recents = Array(([pin] + recents.filter { $0.coordinate != pin.coordinate }).prefix(12))
        show("已傳送到\(pin.title)")
    }

    func restoreRealLocation() {
        endSimulation()
        show("已恢復真實位置")
    }

    private func endSimulation() {
        stopRoute()
        commanded = nil
        applied = nil
        helper.clear()
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    func isFavorite(_ c: Coordinate) -> Bool { favorites.contains { $0.coordinate == c } }

    func toggleFavorite(_ place: Place) {
        if isFavorite(place.coordinate) {
            favorites.removeAll { $0.coordinate == place.coordinate }
        } else {
            favorites.insert(place, at: 0)
        }
    }

    func clearRecents() { recents = [] }

    // MARK: Route

    func addWaypoint(_ c: Coordinate) {
        guard walker == nil else { return show("請先停止目前路線再加點") }
        // Continue from where the phone already is.
        if waypoints.isEmpty, let commanded { waypoints = [commanded] }
        waypoints.append(c)
        rebuildRoute()
    }

    func undoWaypoint() {
        guard walker == nil, !waypoints.isEmpty else { return }
        waypoints.removeLast()
        rebuildRoute()
    }

    func clearRoute() {
        stopRoute()
        waypoints = []
        rebuildRoute()
    }

    private func rebuildRoute() {
        guard walker == nil else { return }
        routeTask?.cancel()
        guard waypoints.count > 1 else { routePath = []; isRouting = false; return }
        guard followRoads else { routePath = waypoints; isRouting = false; return }
        isRouting = true
        let points = waypoints
        let driving = speed > 25
        routeTask = Task {
            var path: [Coordinate] = [], missing = false
            for (a, b) in zip(points, points.dropFirst()) {
                if let leg = await roadLeg(a, b, driving: driving) {
                    path += [a] + leg + [b]
                } else {
                    path += [a, b]
                    missing = true
                }
                if Task.isCancelled { return }
            }
            routePath = path
            isRouting = false
            if missing { show("部分路段找不到道路，改用直線") }
        }
    }

    private func roadLeg(_ a: Coordinate, _ b: Coordinate, driving: Bool) async -> [Coordinate]? {
        let key = "\(a.text)|\(b.text)|\(driving)"
        if let hit = legCache[key] { return hit }
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: a.cl))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: b.cl))
        request.transportType = driving ? .automobile : .walking
        guard let line = try? await MKDirections(request: request).calculate().routes.first?.polyline else { return nil }
        var coords = [CLLocationCoordinate2D](repeating: .init(), count: line.pointCount)
        line.getCoordinates(&coords, range: NSRange(location: 0, length: line.pointCount))
        let leg = coords.map { Coordinate($0) }
        legCache[key] = leg
        return leg
    }

    func playPause() {
        guard isReady else { return }
        if walker != nil {
            isPlaying.toggle()
        } else {
            let w = RouteWalker(path: routePath, mode: loopMode)
            guard !w.isFinished, let first = w.position else { return }
            walker = w
            isPlaying = true
            command(first)
            setFollowing(true)
        }
        lastTick = Date()
    }

    func stopRoute() {
        walker = nil
        isPlaying = false
    }

    // MARK: Joystick

    /// Returns true when the key was used. Arrow keys and WASD, by physical key so an IME cannot interfere.
    func key(_ code: UInt16, down: Bool) -> Bool {
        guard mode == .joystick, Self.directions[code] != nil else { return false }
        if down { pressedKeys.insert(code); tappedKeys.insert(code) } else { pressedKeys.remove(code) }
        return true
    }

    func releaseKeys() { pressedKeys = []; tappedKeys = [] }

    private static let directions: [UInt16: CGSize] = [
        126: .init(width: 0, height: -1), 13: .init(width: 0, height: -1),
        125: .init(width: 0, height: 1), 1: .init(width: 0, height: 1),
        123: .init(width: -1, height: 0), 0: .init(width: -1, height: 0),
        124: .init(width: 1, height: 0), 2: .init(width: 1, height: 0),
    ]

    var steering: CGSize { steering(keys: pressedKeys) }

    private func steering(keys: Set<UInt16>) -> CGSize {
        var v = stick
        for k in keys { if let d = Self.directions[k] { v.width += d.width; v.height += d.height } }
        let length = hypot(v.width, v.height)
        return length > 1 ? CGSize(width: v.width / length, height: v.height / length) : v
    }

    var canSteer: Bool { isReady && (applied != nil || pin != nil) }

    // MARK: Movement

    private func tick() {
        let now = Date()
        // After a sleep or stall, do not leap ahead by the whole gap.
        let dt = min(now.timeIntervalSince(lastTick), 2)
        lastTick = now
        guard isReady else { return }
        let step = speed / 3.6 * dt
        if isPlaying, var w = walker {
            w.advance(by: step)
            if let p = w.position { command(p) }
            if w.isFinished { stopRoute(); show("已抵達終點") } else { walker = w }
        } else if mode == .joystick {
            let v = steering(keys: pressedKeys.union(tappedKeys))
            tappedKeys = []
            let strength = hypot(v.width, v.height)
            guard strength > 0.08, let from = commanded ?? pin?.coordinate else { return }
            if !following { setFollowing(true) }
            let bearing: Double = atan2(Double(v.width), Double(-v.height)) * 180 / Double.pi
            command(from.moved(metres: step * Double(strength), bearing: bearing))
        } else { return }
        if following, let commanded { move(to: commanded, duration: 0.5) }
    }

    private func modeChanged(from old: Mode) {
        releaseKeys()
        stick = .zero
        if old == .route, walker != nil {
            stopRoute()
            show("已停止路線")
        }
    }

    // MARK: Camera

    func setFollowing(_ on: Bool) {
        following = on
        if on, let commanded { move(to: commanded, duration: 0.4) }
    }

    private func move(to c: Coordinate, duration: Double) {
        withAnimation(.linear(duration: duration)) {
            camera = .camera(MapCamera(centerCoordinate: c.cl, distance: lastCamera?.distance ?? 1500,
                                       heading: lastCamera?.heading ?? 0, pitch: lastCamera?.pitch ?? 0))
        }
    }

    func fly(to c: Coordinate) {
        following = false
        withAnimation(.smooth(duration: 0.8)) {
            camera = .camera(MapCamera(centerCoordinate: c.cl, distance: min(lastCamera?.distance ?? 2500, 2500)))
        }
    }

    // MARK: Search

    func search(_ text: String) async -> [Place] {
        if let c = Coordinate(parsing: text) { return [Place(title: "座標", subtitle: c.text, coordinate: c)] }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        if let visibleRegion { request.region = visibleRegion }
        guard let items = try? await MKLocalSearch(request: request).start().mapItems else { return [] }
        return items.prefix(6).map {
            Place(title: $0.name ?? text, subtitle: $0.placemark.title ?? "", coordinate: Coordinate($0.placemark.coordinate))
        }
    }

    // MARK: Helpers

    func show(_ text: String) {
        toastTask?.cancel()
        withAnimation(.smooth) { toast = text }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.4))
            if !Task.isCancelled { withAnimation(.smooth) { toast = nil } }
        }
    }

    private func save(_ places: [Place], _ key: String) {
        defaults.set(try? JSONEncoder().encode(places), forKey: key)
    }

    private func load(_ key: String) -> [Place] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([Place].self, from: $0) } ?? []
    }
}
