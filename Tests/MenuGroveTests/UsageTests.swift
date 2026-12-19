import XCTest
import SQLite3
import GroveCore
@testable import MenuGrove

final class UsageTests: XCTestCase {
    func testReadOnlyCounters() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let names = ["client":"a"]
        XCTAssertNil(UsageReader.read(url, names: names))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let setup = """
        CREATE TABLE usage_records (day INTEGER,app TEXT,node TEXT,direct INTEGER,up INTEGER,down INTEGER);
        INSERT INTO usage_records VALUES (20261201,'client','X',0,1,2),(20261201,'client','X',0,2,3),
         (20261201,'client','',1,1,1),(20261201,'other','Y',0,9,9),(20261202,'client','Z',0,9,9);
        """
        XCTAssertEqual(sqlite3_exec(db, setup, nil, nil, nil), SQLITE_OK)
        let date = try XCTUnwrap(Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 1)))
        XCTAssertEqual(UsageReader.read(url, names: names, date: date),
                       [RouteCounter(app: "a", route: .node("X")): 8, RouteCounter(app: "a", route: .direct): 2])
    }
}
