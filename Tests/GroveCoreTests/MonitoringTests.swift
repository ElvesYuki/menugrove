import XCTest
@testable import GroveCore

final class MonitoringTests: XCTestCase {
    private func item(_ owner: String, _ start: UInt64, _ cpu: Double, _ bytes: Traffic?) -> ProcessSample {
        ProcessSample(owner: owner, start: start, cpuSeconds: cpu, footprint: 1024, bytes: bytes)
    }

    func testPerProcessAggregationAndOwnership() throws {
        let before: [Int32: ProcessSample] = [1: item("a", 1, 0, Traffic(20, 40)),
            2: item("a", 2, 3, Traffic(100, 100)), 3: item("b", 3, 3, nil)]
        let after: [Int32: ProcessSample] = [1: item("a", 1, 1, Traffic(120, 120)),
            2: item("a", 2, 5, Traffic(400, 300)), 3: item("b", 3, 4, nil)]
        let result = AppReading.compare(before, after, seconds: 2)
        let app = try XCTUnwrap(result["a"])
        XCTAssertEqual(app.memory, 2048)
        XCTAssertEqual(app.cpu, 150)
        XCTAssertEqual(app.delta, Traffic(400, 280))
        XCTAssertEqual(app.speed, Traffic(200, 140))
        XCTAssertNil(result["b"]?.speed)
        XCTAssertEqual(result["b"]?.cpu, 50)
    }

    func testReuseResetGapAndIdle() {
        let a = item("a", 1, 1, Traffic(10, 20))
        for b in [item("a", 2, 4, Traffic(1000, 2000)), item("b", 1, 4, Traffic(1000, 2000)),
                  item("a", 1, 4, Traffic(0, 5))] {
            XCTAssertNil(AppReading.compare([1:a], [1:b], seconds: 2)[b.owner]?.speed)
        }
        XCTAssertNil(AppReading.compare([:], [1:a], seconds: 1)["a"]?.speed)
        XCTAssertNil(AppReading.compare([1:a], [1:a], seconds: 120)["a"]?.speed)
        XCTAssertEqual(AppReading.compare([1:a], [1:a], seconds: 2)["a"]?.speed, Traffic())
    }

    func testPartialResetKeepsValidDirection() {
        let old = ["en0": Traffic(20, 40)]
        let new = ["en0": Traffic(10, 64)]
        XCTAssertEqual(Traffic.delta(from: old, to: new), Traffic(0, 24))
        XCTAssertEqual(Traffic.rate(from: old, to: new, seconds: 2), Traffic(0, 12))
    }

    func testInterfaceChangesAndOverflow() {
        XCTAssertEqual(Traffic.delta(from: ["en0": Traffic(10, 20)],
            to: ["en0": Traffic(30, 40), "en1": Traffic(5000, 6000)]), Traffic(20, 20))
        XCTAssertNil(Traffic.delta(from: ["en0": Traffic(100, 100)], to: ["en0": Traffic(0, 0)]))
        XCTAssertEqual((Traffic(UInt64.max, 1) + Traffic(2, .max)).total, .max)
    }

    func testTodayResetsAndDoesNotDoubleCountLocalProxy() throws {
        let start = Date(timeIntervalSince1970: 1000)
        var day = DailyTotals(day: start)
        day.record(Traffic(700, 300))
        day.record(Traffic(700, 300), app: "client")
        day.record(Traffic(700, 300), app: "proxy")
        XCTAssertEqual(day.system?.traffic.total, 1000)
        day.retain(["client"])
        XCTAssertNil(day.apps["proxy"])
        XCTAssertEqual(try JSONDecoder().decode(DailyTotals.self, from: JSONEncoder().encode(day)), day)
        day.move(to: start.addingTimeInterval(86400))
        XCTAssertNil(day.system)
        XCTAssertTrue(day.apps.isEmpty)
    }
}
