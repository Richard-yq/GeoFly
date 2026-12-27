import CoreLocation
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
    case walk = "步行", bike = "單車", drive = "開車"
    var id: Self { self }
    var icon: String {
        switch self { case .walk: "figure.walk"; case .bike: "bicycle"; case .drive: "car.fill" }
    }
    var kmh: Double {
        switch self { case .walk: 5; case .bike: 18; case .drive: 50 }
    }
}

@MainActor @Observable
final class FlyModel {
    let engine = Engine()
    var applied: Coordinate? { engine.applied }
    var isSimulating: Bool { engine.phase != .idle && !isFailed }
    var isFailed: Bool { if case .failed = engine.phase { true } else { false } }

    // Map
    var mode: Mode = .teleport { didSet { if mode != oldValue { modeChanged(from: oldValue) } } }
    var camera: MapCameraPosition = .automatic
    @ObservationIgnored var lastCamera: MapCamera?
    @ObservationIgnored var visibleRegion: MKCoordinateRegion?
    var satellite = false
    private(set) var following = false
    private(set) var pin: Place?
    private(set) var toast: String?
    var showSetup = false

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

    // Saved places
    private(set) var favorites: [Place] = [] { didSet { save(favorites, "favorites") } }
    private(set) var recents: [Place] = [] { didSet { save(recents, "recents") } }

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var lastTick = Date()
    @ObservationIgnored private var routeTask: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var nameTask: Task<Void, Never>?
    @ObservationIgnored private var legCache: [String: [Coordinate]] = [:]

    init() {
        favorites = load("favorites")
        recents = load("recents")
        if defaults.object(forKey: "speed") != nil { speed = min(max(defaults.double(forKey: "speed"), 1), 120) }
        let start = recents.first?.coordinate ?? Coordinate(25.033964, 121.564468)
        camera = .camera(MapCamera(centerCoordinate: start.cl, distance: 6000))
        showSetup = !engine.hasPairing || !defaults.bool(forKey: "setupDone")
        Task { [weak self] in
            while let self {
                self.tick()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    func sceneChanged(_ phase: ScenePhase) {
        Log.write("scene \(phase)")
        if phase == .active { engine.collectPairing() } else { stick = .zero }
    }

    func finishSetup() {
        defaults.set(true, forKey: "setupDone")
        showSetup = false
    }

    // MARK: Teleport

    func mapTapped(_ c: Coordinate) {
        if mode == .route { addWaypoint(c) } else { drop(Place(title: "已選位置", coordinate: c), lookUpName: true) }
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
        guard let pin, ready() else { return }
        stopRoute()
        engine.set(pin.coordinate)
        recents = Array(([pin] + recents.filter { $0.coordinate != pin.coordinate }).prefix(12))
    }

    func restoreRealLocation() {
        stopRoute()
        setFollowing(false)
        engine.clear()
        show("已恢復真實位置")
    }

    /// Opens the setup guide instead when the phone has not been paired yet.
    private func ready() -> Bool {
        if !engine.hasPairing { showSetup = true }
        return engine.hasPairing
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
        if waypoints.isEmpty, let here = engine.wanted { waypoints = [here] }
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
        if walker != nil {
            isPlaying.toggle()
        } else {
            guard ready() else { return }
            let w = RouteWalker(path: routePath, mode: loopMode)
            guard !w.isFinished, let first = w.position else { return }
            walker = w
            isPlaying = true
            engine.set(first)
            setFollowing(true)
        }
        lastTick = Date()
    }

    func stopRoute() {
        walker = nil
        isPlaying = false
    }

    // MARK: Movement

    /// Starts the joystick at the pin when nothing is simulated yet.
    func startJoystick() {
        guard let pin, ready() else { return }
        engine.set(pin.coordinate)
        setFollowing(true)
    }

    private func tick() {
        let now = Date()
        // After a stall, do not leap ahead by the whole gap.
        let dt = min(now.timeIntervalSince(lastTick), 2)
        lastTick = now
        // A route waits here while the engine reconnects, then carries on.
        guard engine.phase == .holding else {
            if isFailed, walker != nil { stopRoute() }
            return
        }
        let step = speed / 3.6 * dt
        if isPlaying, var w = walker {
            w.advance(by: step)
            if let p = w.position { engine.set(p) }
            if w.isFinished { stopRoute(); show("已抵達終點") } else { walker = w }
        } else if mode == .joystick {
            let strength = hypot(stick.width, stick.height)
            guard strength > 0.08, let from = engine.wanted else { return }
            if !following { setFollowing(true) }
            let bearing: Double = atan2(Double(stick.width), Double(-stick.height)) * 180 / Double.pi
            engine.set(from.moved(metres: step * Double(strength), bearing: bearing))
        } else { return }
        if following, let here = engine.wanted { move(to: here, duration: 0.5) }
    }

    private func modeChanged(from old: Mode) {
        stick = .zero
        if old == .route, walker != nil {
            stopRoute()
            show("已停止路線")
        }
    }

    // MARK: Camera

    func setFollowing(_ on: Bool) {
        following = on
        if on, let here = engine.wanted { move(to: here, duration: 0.4) }
    }

    private func move(to c: Coordinate, duration: Double) {
        withAnimation(.linear(duration: duration)) {
            camera = .camera(MapCamera(centerCoordinate: c.cl, distance: min(lastCamera?.distance ?? 1500, 4000),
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
