import XCTest
@testable import GeoFlyCore

final class GeoTests: XCTestCase {
    let taipei101 = Coordinate(25.033964, 121.564468)

    func testDistanceAndMoveAgree() {
        for bearing in stride(from: 0.0, to: 360, by: 45) {
            let p = taipei101.moved(metres: 500, bearing: bearing)
            XCTAssertEqual(taipei101.distance(to: p), 500, accuracy: 0.01)
        }
        XCTAssertGreaterThan(taipei101.moved(metres: 10, bearing: 0).lat, taipei101.lat)
        XCTAssertGreaterThan(taipei101.moved(metres: 10, bearing: 90).lon, taipei101.lon)
    }

    func testParsing() {
        XCTAssertEqual(Coordinate(parsing: "25.03, 121.56"), Coordinate(25.03, 121.56))
        XCTAssertEqual(Coordinate(parsing: "-33.8，151.2"), Coordinate(-33.8, 151.2))
        XCTAssertNil(Coordinate(parsing: "95, 121"))
        XCTAssertNil(Coordinate(parsing: "台北 101"))
    }

    private var line: [Coordinate] {
        let b = taipei101.moved(metres: 100, bearing: 90)
        return [taipei101, b, b.moved(metres: 100, bearing: 0)]
    }

    func testOnceStopsAtEnd() {
        var w = RouteWalker(path: line, mode: .once)
        XCTAssertEqual(w.length, 200, accuracy: 0.1)
        w.advance(by: 50)
        XCTAssertEqual(taipei101.distance(to: w.position!), 50, accuracy: 0.1)
        w.advance(by: 100)
        XCTAssertEqual(line[1].distance(to: w.position!), 50, accuracy: 0.1)
        w.advance(by: 1000)
        XCTAssertTrue(w.isFinished)
        XCTAssertEqual(w.position!.distance(to: line[2]), 0, accuracy: 0.01)
    }

    func testBackAndForthTurnsAround() {
        var w = RouteWalker(path: line, mode: .backAndForth)
        w.advance(by: 250)
        XCTAssertEqual(line[2].distance(to: w.position!), 50, accuracy: 0.2)
        w.advance(by: 200)
        XCTAssertEqual(taipei101.distance(to: w.position!), 50, accuracy: 0.2)
        XCTAssertFalse(w.isFinished)
    }

    func testLoopClosesThePath() {
        var w = RouteWalker(path: line, mode: .loop)
        XCTAssertEqual(w.length, 200 + 141.42, accuracy: 0.2)
        w.advance(by: w.length + 10)
        XCTAssertEqual(taipei101.distance(to: w.position!), 10, accuracy: 0.1)
    }

    func testDegeneratePaths() {
        XCTAssertTrue(RouteWalker(path: [], mode: .once).isFinished)
        XCTAssertNil(RouteWalker(path: [], mode: .once).position)
        XCTAssertTrue(RouteWalker(path: [taipei101, taipei101], mode: .loop).isFinished)
    }

    func testDateLineTakesShortWay() {
        var w = RouteWalker(path: [Coordinate(0, 179.999), Coordinate(0, -179.999)], mode: .once)
        w.advance(by: w.length / 2)
        XCTAssertEqual(abs(w.position!.lon), 180, accuracy: 0.0001)
    }
}
