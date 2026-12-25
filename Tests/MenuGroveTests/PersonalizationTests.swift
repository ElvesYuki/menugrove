import XCTest
import GroveCore
@testable import MenuGrove

final class PersonalizationTests: XCTestCase {
    @MainActor func testSamplingTracksOverlappingWindows() throws {
        let state = MonitorState(directory: try fixture())
        XCTAssertEqual(state.samplingInterval, 2)
        state.visibility(true)
        XCTAssertEqual(state.samplingInterval, 1)
        state.visibility(true)
        state.visibility(false)
        XCTAssertEqual(state.samplingInterval, 1)
        state.visibility(false)
        state.visibility(false)
        XCTAssertEqual(state.samplingInterval, 2)
        state.visibility(true)
        XCTAssertEqual(state.samplingInterval, 1)
    }

    private func fixture() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        var prefs = Preferences()
        prefs.apps = ["Alpha", "Beta", "Delta"].map { Entry(id: "test.mg16." + $0, path: "/" + $0 + ".app") }
        try PreferenceStore(directory: url).save(prefs)
        return url
    }

    @MainActor func testIndependentOptionsAndRemoval() throws {
        let url = try fixture()
        let original = try Data(contentsOf: url.appending(path: "preferences.json"))
        let app = Launcher(directory: url)
        let id = app.prefs.apps[2].id
        app.togglePin(id)
        app.options.detailed = false
        app.options.metrics = []
        let restored = Launcher(directory: url)
        XCTAssertEqual(restored.options, app.options)
        XCTAssertEqual(try Data(contentsOf: url.appending(path: "preferences.json")), original)
        XCTAssertEqual(PanelNavigation().target(restored)?.id, id)
        restored.prefs.apps.removeLast()
        XCTAssertTrue(Launcher(directory: url).options.pinned.isEmpty)
        try Data("broken".utf8).write(to: url.appending(path: "panel-options.json"))
        let damaged = Launcher(directory: url)
        XCTAssertFalse(damaged.needsRecovery)
        XCTAssertNotNil(damaged.displayError)
        XCTAssertEqual(damaged.options, PanelOptions())
    }

    @MainActor func testSearchDropScopeAndPersistence() throws {
        let url = try fixture()
        let model = Launcher(directory: url)
        let nav = PanelNavigation()
        let ids = model.prefs.apps.map(\.id)
        nav.selection = ids[0]
        nav.query = "ta"
        XCTAssertNil(nav.selection)
        XCTAssertEqual(nav.target(model)?.id, ids[1])
        XCTAssertFalse(nav.move(PanelNavigation().payload(for: ids[1]), onto: ids[2], model: model))
        XCTAssertFalse(nav.move(nav.payload(for: ids[0]), onto: ids[2], model: model))
        XCTAssertTrue(nav.move(nav.payload(for: ids[1]), onto: ids[2], model: model))
        XCTAssertEqual(Launcher(directory: url).prefs.apps.map(\.id), [ids[0], ids[2], ids[1]])
        nav.query = "no such app"
        XCTAssertNil(nav.target(model))
    }

    @MainActor func testDragPayloadDoesNotExportBundleID() {
        let nav = PanelNavigation()
        let id = "test.mg16.hidden"
        let token = nav.payload(for: id)
        XCTAssertNotNil(UUID(uuidString: token))
        XCTAssertFalse(token.contains(id))
        XCTAssertEqual(token, nav.payload(for: id))
        XCTAssertNotEqual(token, PanelNavigation().payload(for: id))
    }

    @MainActor func testDisappearingSelectionDoesNotOpenAnotherApp() throws {
        let model = Launcher(directory: try fixture())
        let nav = PanelNavigation()
        nav.selection = model.prefs.apps.last?.id
        model.prefs.apps.removeLast()
        XCTAssertNil(nav.target(model))
        nav.query = "Alpha"
        XCTAssertEqual(nav.target(model)?.id, model.prefs.apps.first?.id)
    }

    @MainActor func testRegistrationFailureRetryAndDisable() throws {
        let model = Launcher(directory: try fixture())
        var active: PanelShortcut?
        var busy = true
        model.registerShortcut = { value in
            if value != nil && busy { return false }
            active = value
            return true
        }
        model.options.enabled = true
        XCTAssertNotNil(model.shortcutError)
        XCTAssertNil(active)
        busy = false
        model.applyShortcut()
        XCTAssertEqual(active, model.options.shortcut)
        XCTAssertNil(model.shortcutError)
        model.options.shortcut.letter = "R"
        XCTAssertEqual(active?.letter, "R")
        model.options.enabled = false
        XCTAssertNil(active)
    }

    @MainActor func testAllMenuCombinationsHaveStableWidths() {
        let all = MenuMetric.allCases
        for mask in 0..<(1 << all.count) {
            let set = Set(all.indices.compactMap { mask & (1 << $0) != 0 ? all[$0] : nil })
            let idle = SystemMeter.draw(cpu: nil, memory: nil, traffic: Traffic(), metrics: set)
            let busy = SystemMeter.draw(cpu: 100, memory: 100, traffic: Traffic(999_000_000, 980_000),
                                        metrics: set, total: 999_000_000, proxy: "已确认", latency: 9999)
            XCTAssertGreaterThan(idle.size.width, 0)
            XCTAssertEqual(idle.size, busy.size)
            XCTAssertTrue(idle.isTemplate)
            XCTAssertNotNil(idle.accessibilityDescription)
            if set == PanelOptions().metrics { XCTAssertEqual(idle.size.width, 119) }
        }
    }
}
