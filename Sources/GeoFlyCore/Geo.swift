import Foundation

public struct Coordinate: Codable, Hashable, Sendable {
    public var lat: Double
    public var lon: Double

    public init(_ lat: Double, _ lon: Double) {
        self.lat = lat
        self.lon = lon
    }

    static let earthRadius = 6_371_008.8

    /// Great-circle distance in metres.
    public func distance(to other: Coordinate) -> Double {
        let p1 = lat * .pi / 180, p2 = other.lat * .pi / 180
        let dp = p2 - p1, dl = (other.lon - lon) * .pi / 180
        let a = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * Self.earthRadius * asin(min(1, sqrt(a)))
    }

    /// The point `metres` away, `bearing` degrees clockwise from north.
    public func moved(metres: Double, bearing: Double) -> Coordinate {
        let d = metres / Self.earthRadius, b = bearing * .pi / 180
        let p1 = lat * .pi / 180, l1 = lon * .pi / 180
        let p2 = asin(sin(p1) * cos(d) + cos(p1) * sin(d) * cos(b))
        let l2 = l1 + atan2(sin(b) * sin(d) * cos(p1), cos(d) - sin(p1) * sin(p2))
        return Coordinate(p2 * 180 / .pi, Self.wrap(l2 * 180 / .pi))
    }

    func interpolated(to other: Coordinate, fraction: Double) -> Coordinate {
        // Take the short way round across the 180° meridian.
        let dl = Self.wrap(other.lon - lon)
        return Coordinate(lat + (other.lat - lat) * fraction, Self.wrap(lon + dl * fraction))
    }

    static func wrap(_ lon: Double) -> Double {
        var l = (lon + 180).truncatingRemainder(dividingBy: 360)
        if l < 0 { l += 360 }
        return l - 180
    }

    public var text: String { String(format: "%.6f, %.6f", lat, lon) }

    /// Reads "25.0330, 121.5654" (also with a full-width comma or just a space).
    public init?(parsing text: String) {
        let parts = text.replacingOccurrences(of: "，", with: ",")
            .split(whereSeparator: { $0 == "," || $0.isWhitespace })
        guard parts.count == 2, let lat = Double(parts[0]), let lon = Double(parts[1]),
              (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        self.init(lat, lon)
    }
}

public enum LoopMode: String, CaseIterable, Codable, Sendable {
    case once, backAndForth, loop
}

/// Walks along a polyline by distance.
public struct RouteWalker: Sendable {
    public let path: [Coordinate]
    public let mode: LoopMode
    public let length: Double
    private let cumulative: [Double]
    public private(set) var travelled: Double = 0
    public private(set) var isFinished = false

    /// `.loop` closes the path back to its first point.
    public init(path raw: [Coordinate], mode: LoopMode) {
        var points: [Coordinate] = []
        for p in raw where points.last != p { points.append(p) }
        if mode == .loop, let first = points.first, points.count > 1, points.last != first { points.append(first) }
        var sums: [Double] = points.isEmpty ? [] : [0]
        for i in points.indices.dropFirst() { sums.append(sums[i - 1] + points[i - 1].distance(to: points[i])) }
        path = points
        cumulative = sums
        length = sums.last ?? 0
        self.mode = mode
        isFinished = length == 0
    }

    /// Distance from the start of the path, 0...length.
    public var offset: Double {
        guard length > 0 else { return 0 }
        switch mode {
        case .once: return min(travelled, length)
        case .loop: return travelled.truncatingRemainder(dividingBy: length)
        case .backAndForth:
            let t = travelled.truncatingRemainder(dividingBy: 2 * length)
            return t <= length ? t : 2 * length - t
        }
    }

    public var progress: Double { length > 0 ? offset / length : 1 }

    public mutating func advance(by metres: Double) {
        guard !isFinished else { return }
        travelled += max(0, metres)
        if mode == .once, travelled >= length { isFinished = true }
    }

    public var position: Coordinate? {
        guard let first = path.first, path.count > 1 else { return path.first }
        let o = offset
        if o <= 0 { return first }
        // First vertex at or beyond the offset.
        var low = 1, high = path.count - 1
        while low < high {
            let mid = (low + high) / 2
            if cumulative[mid] < o { low = mid + 1 } else { high = mid }
        }
        let segment = cumulative[low] - cumulative[low - 1]
        let fraction = segment > 0 ? (o - cumulative[low - 1]) / segment : 1
        return path[low - 1].interpolated(to: path[low], fraction: min(1, fraction))
    }
}
