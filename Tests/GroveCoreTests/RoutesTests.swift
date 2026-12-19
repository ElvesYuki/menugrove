import XCTest
@testable import GroveCore

final class RoutesTests: XCTestCase {
    let owners = RouteOwners(roots: ["a": "/A.app", "b": "/B.app"],
                             processes: ["/A.app/Tools/client", "/A.app/helper", "/B.app/helper"])

    func testPathAndUniqueNameCombineMultipleDestinations() throws {
        let json = """
        {"connections":[
          {"metadata":{"processPath":"/A.app/Tools/client"},"chains":["Node 1","Group"]},
          {"metadata":{"process":"client"},"chains":["DIRECT","Other"]},
          {"metadata":{"process":"client"},"chains":["Node 1"]},
          {"metadata":{"processPath":"/B.app/helper"},"chains":["Node 2"]}
        ]}
        """
        XCTAssertEqual(try owners.live(Data(json.utf8)), ["a": [.node("Node 1"), .direct], "b": [.node("Node 2")]])
    }

    func testNoGuessOnAmbiguousMissingOrRejected() throws {
        let json = """
        {"connections":[
          {"metadata":{"process":"helper"},"chains":["DIRECT"]},
          {"metadata":{"processPath":"/A.app.bak/client","process":"client"},"chains":["DIRECT"]},
          {"metadata":{"process":"client"},"chains":["REJECT"]},
          {"metadata":{"process":"client"},"chains":[]},{}
        ]}
        """
        XCTAssertEqual(try owners.live(Data(json.utf8)), [:])
        XCTAssertThrowsError(try owners.live(Data("{}".utf8)))
    }

    func testSocketMatchEvenWithoutProcessNames() throws {
        let json = """
        {"connections":[
          {"metadata":{"network":"tcp","sourceIP":"127.0.0.1","sourcePort":"1025"},"chains":["X"]},
          {"metadata":{"network":"tcp","sourceIP":"127.0.0.1","sourcePort":1025},"chains":["Y"]},
          {"metadata":{"network":"udp","sourceIP":"127.0.0.1","sourcePort":1025},"chains":["DIRECT"]}
        ]}
        """
        let result = try owners.live(Data(json.utf8), sources: ["127.0.0.1:1025":"b"])
        XCTAssertEqual(result, ["b": [.node("X"), .node("Y")]])
    }

    func testRecentOnlyAfterIncreaseAndExpires() {
        var recent = RecentRoutes()
        let key = RouteCounter(app: "a", route: .direct)
        XCTAssertEqual(recent.sample([key: 100], now: 0), [:])
        XCTAssertEqual(recent.sample([key: 101], now: 2), ["a": [.direct]])
        XCTAssertEqual(recent.sample([key: 101], now: 17), [:])
        XCTAssertEqual(recent.sample([key: 103], now: 40), [:])
        XCTAssertEqual(recent.sample([key: 105], now: 42), ["a": [.direct]])
        XCTAssertEqual(recent.sample([key: 1], now: 44), [:])
    }
}

extension RoutesTests {
    func testNestedBundleWinsForNameAndFullPath() throws {
        let roots = ["parent": "/A.app", "child": "/A.app/Helpers/B.app"]
        let path = "/A.app/Helpers/B.app/Contents/MacOS/worker"
        let owners = RouteOwners(roots: roots, processes: [path])
        XCTAssertEqual(owners.names["worker"], "child")
        let json = """
        {"connections":[{"metadata":{"processPath":"\(path)"},"chains":["X"]}]}
        """
        XCTAssertEqual(try owners.live(Data(json.utf8)), ["child": [.node("X")]])
    }

    func testProcessChangesRebaselineOnlyAffectedApps() {
        var recent = RecentRoutes()
        let a = RouteCounter(app: "a", route: .node("X"))
        let b = RouteCounter(app: "b", route: .direct)
        var names = ["main": "a", "other": "b"]
        XCTAssertEqual(recent.sample([a: 10, b: 20], now: 0, names: names), [:])
        names["worker"] = "a"
        XCTAssertEqual(recent.sample([a: 700, b: 21], now: 2, names: names), ["b": [.direct]])
        XCTAssertEqual(recent.sample([a: 701, b: 21], now: 4, names: names), ["a": [.node("X")], "b": [.direct]])
        names["worker"] = "b"
        XCTAssertEqual(recent.sample([a: 10, b: 712], now: 6, names: names), [:])
    }
}
