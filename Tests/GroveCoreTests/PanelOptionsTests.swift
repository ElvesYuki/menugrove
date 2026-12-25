import XCTest
@testable import GroveCore

final class PanelOptionsTests: XCTestCase {
    private let apps = ["a", "b", "c", "d", "e"].map { Entry(id: $0, path: "/\($0).app") }

    func testDefaultsAndRoundTrip() throws {
        var options = PanelOptions()
        XCTAssertFalse(options.enabled)
        XCTAssertEqual(options.metrics, [.cpu, .memory, .speed])
        XCTAssertTrue(options.detailed)
        options.pinned = ["d", "a"]
        options.enabled = true
        options.shortcut.chord = .triple
        options.shortcut.letter = "L"
        options.metrics = []
        let data = try JSONEncoder().encode(options)
        XCTAssertEqual(try JSONDecoder().decode(PanelOptions.self, from: data), options)
        XCTAssertEqual(options.ordered(apps).map(\.id), ["a", "d", "b", "c", "e"])
    }

    func testFilteredMovePreservesOtherSlots() throws {
        var options = PanelOptions()
        options.pinned = ["a", "d"]
        let visible: Set<String> = ["a", "b", "d", "e"]
        let moved = try XCTUnwrap(options.moving("b", onto: "e", in: apps, visible: visible))
        XCTAssertEqual(moved.map(\.id), ["a", "e", "c", "d", "b"])
        XCTAssertEqual(options.moving("e", onto: "b", in: moved, visible: visible), apps)
        XCTAssertNil(options.moving("a", onto: "b", in: apps, visible: visible))
        XCTAssertNil(options.moving("c", onto: "b", in: apps, visible: visible))
        XCTAssertNil(options.moving("b", onto: "b", in: apps, visible: visible))
    }

    func testNavigationWrapsAndHandlesFiltering() {
        let ids = ["a", "b", "c"]
        XCTAssertEqual(PanelOptions.step(nil, ids: ids, forward: true), "a")
        XCTAssertEqual(PanelOptions.step("c", ids: ids, forward: true), "a")
        XCTAssertEqual(PanelOptions.step("a", ids: ids, forward: false), "c")
        XCTAssertEqual(PanelOptions.step("gone", ids: ids, forward: false), "c")
        XCTAssertNil(PanelOptions.step("a", ids: [], forward: true))
    }
}
