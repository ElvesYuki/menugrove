import XCTest
@testable import GroveCore

final class PolicyTests: XCTestCase {
    func testOffline() {
        XCTAssertNil(Endpoint().environment(for: .required, reachable: false))
        XCTAssertEqual(Endpoint().environment(for: .automatic, reachable: false), [:])
    }
    func testOnline() {
        let e = Endpoint()
        XCTAssertEqual(e.environment(for: .standard, reachable: true), [:])
        for p in [Policy.automatic, .required] {
            XCTAssertEqual(e.environment(for: p, reachable: true),
                           ["HTTPS_PROXY": "http://127.0.0.1:7890", "NO_PROXY": e.bypass])
        }
    }
    func testInvalidPorts() {
        var e = Endpoint()
        for port in [-1, 0, 65536] {
            e.port = port
            XCTAssertFalse(e.valid)
            XCTAssertNil(e.environment(for: .required, reachable: true))
        }
    }
    func testPersistenceAndRelocation() throws {
        var prefs = Preferences()
        prefs.add(Entry(id: "example", path: "/old", policy: .required))
        prefs.add(Entry(id: "example", path: "/new"))
        let apps = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(prefs)).apps
        XCTAssertEqual(apps.count, 1)
        XCTAssertEqual(apps.first?.policy, .required)
        XCTAssertEqual(apps.first?.path, "/new")
    }
}
