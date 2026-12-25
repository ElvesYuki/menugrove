import XCTest
import GroveCore
@testable import MenuGrove

final class MonitorTests: XCTestCase {
    func testTrendBreaksOnMissingDataAndClockRollback() {
        let start = Date(timeIntervalSince1970: 100)
        var points = [SpeedPoint]()
        for n in 0...65 {
            points.record(Traffic(), at: start.addingTimeInterval(Double(n)))
        }
        XCTAssertEqual(points.first?.time, start.addingTimeInterval(5))
        points.record(nil, at: start.addingTimeInterval(66))
        XCTAssertTrue(points.isEmpty)
        points.record(Traffic(20, 30), at: start.addingTimeInterval(67))
        points.record(Traffic(), at: start)
        XCTAssertEqual(points.map(\.time), [start])
    }

    func testLargeProcessGroupsRespectNettopLimit() {
        for count: Int32 in [0, 1, 20, 21, 33, 41] {
            let ids = Set(Int32(0)..<count)
            var seen = Set<Int32>()
            let totals = NetworkCounters.read(ids) { batch in
                XCTAssertTrue((1...20).contains(batch.count))
                XCTAssertTrue(seen.isDisjoint(with: batch))
                seen.formUnion(batch)
                return Dictionary(uniqueKeysWithValues: batch.map { ($0, Traffic(1, 2)) })
            }
            XCTAssertEqual(seen, ids)
            XCTAssertEqual(Set(totals.keys), ids)
        }
    }

    func testNumericProcessRowsAndColumns() {
        let csv = ",bytes_out,bytes_in,\nMy.App, Helper.12,321,55,\nignore.13,33,44,\nbad.17,4,-1,\n"
        XCTAssertEqual(NetworkCounters.parse(csv, pids: [12,17]), [12: Traffic(55,321)])
        XCTAssertTrue(NetworkCounters.parse("unknown\napp.12,3,4,", pids: [12]).isEmpty)
    }

    @MainActor func testPersistenceAcrossRelaunchAndCorruptFile() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try PreferenceStore(directory: directory).save(Preferences())
        let model = Launcher(directory: directory)
        model.monitor.tick(cpu: 42, memory: 30, speed: Traffic(2,3), delta: Traffic(20,30), launcher: model)
        model.monitor.flush()
        let restored = MonitorState(directory: directory)
        XCTAssertEqual(restored.today.system?.traffic, Traffic(20,30))
        XCTAssertTrue(restored.history.isEmpty)
        try Data("broken".utf8).write(to: directory.appending(path: "traffic-today.json"))
        let reopened = Launcher(directory: directory)
        XCTAssertFalse(reopened.needsRecovery)
        XCTAssertNil(reopened.monitor.today.system)
    }
}
