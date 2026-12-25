import XCTest
@testable import GroveCore

final class NetworkJournalTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testOutageDebounceCoalescingAndRecovery() {
        var log = NetworkJournal()
        log.alerts = true
        log.notifyRecovery = true
        var tracker = OutageTracker()
        func check(_ up: Bool, _ elapsed: Double) -> HealthEventKind? {
            tracker.update(available: up, at: now.addingTimeInterval(elapsed), journal: &log)
        }
        XCTAssertNil(check(false, 0))
        XCTAssertNil(check(true, 8))
        XCTAssertNil(check(false, 10))
        XCTAssertNil(check(false, 24))
        XCTAssertEqual(check(false, 25), .down)
        XCTAssertNil(check(false, 26))
        XCTAssertEqual(check(true, 30), .restored)
        XCTAssertNil(check(false, 40))
        XCTAssertNil(check(false, 60))
        XCTAssertNil(check(true, 61))
        XCTAssertEqual(log.events.map(\.kind), [.down,.restored,.down,.restored,.down,.restored])
        let summary = log.stats(since: now, now: now.addingTimeInterval(80))
        XCTAssertEqual(summary.outages, 3)
        XCTAssertEqual(summary.seconds, 49)
    }

    func testSleepAndWindowClipping() {
        var log = NetworkJournal()
        var tracker = OutageTracker()
        _ = tracker.update(available: false, at: now.addingTimeInterval(-60), journal: &log)
        tracker.pause(at: now.addingTimeInterval(12), journal: &log)
        XCTAssertEqual(log.events.last?.kind, .interrupted)
        _ = tracker.update(available: true, at: now.addingTimeInterval(120), journal: &log)
        XCTAssertEqual(log.events.count, 2)
        _ = tracker.update(available: false, at: now.addingTimeInterval(125), journal: &log)
        let stats = log.stats(since: now, now: now.addingTimeInterval(135), ongoing: tracker.start)
        XCTAssertEqual(stats.seconds, 22)
        XCTAssertEqual(stats.outages, 1)
    }

    func testSamplesAndFailures() {
        var log = NetworkJournal()
        XCTAssertNil(log.stats(since: now, now: now).percent)
        XCTAssertNil(log.sample(at: now, status: 403, milliseconds: 1500))
        XCTAssertEqual(log.sample(at: now, status: 200, milliseconds: 1800), .slow)
        XCTAssertNil(log.sample(at: now, status: 200, milliseconds: 1800))
        XCTAssertEqual(log.sample(at: now, status: nil, milliseconds: nil), .failed)
        XCTAssertNil(log.sample(at: now, status: nil, milliseconds: nil))
        XCTAssertEqual(log.sample(at: now, status: 204, milliseconds: 100), .passed)
        let s = log.stats(since: now, now: now)
        XCTAssertEqual(s.mean, 1300)
        XCTAssertEqual(s.peak, 1800)
        XCTAssertEqual(s.responses, 4)
        XCTAssertEqual(s.points.count, 6)
    }

    func testRetentionFilterAndClear() throws {
        var log = NetworkJournal()
        log.log(.node, at: now, app: "example")
        XCTAssertTrue(log.events.isEmpty)
        log.trackRoutes = true
        log.frequency = .five
        log.sample(at: now.addingTimeInterval(-700000), status: nil, milliseconds: nil)
        log.log(.node, at: now, app: "example")
        log.log(.path, at: now)
        log.log(.path, at: now)
        XCTAssertEqual(log.events.count, 2)
        XCTAssertTrue(log.samples.isEmpty)
        XCTAssertEqual(log.filtered(since: now, kind: .node, app: "example").count, 1)
        XCTAssertTrue(log.filtered(since: now, kind: .path, app: "example").isEmpty)
        XCTAssertEqual(try JSONDecoder().decode(NetworkJournal.self, from: JSONEncoder().encode(log)), log)
        log.trackRoutes = false
        log.prune(at: now)
        XCTAssertEqual(log.events.map(\.kind), [.path])
        log.clear()
        XCTAssertTrue(log.events.isEmpty)
        XCTAssertEqual(log.frequency, .five)
    }
}
