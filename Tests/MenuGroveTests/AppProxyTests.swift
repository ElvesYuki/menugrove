import XCTest
import GroveCore
@testable import MenuGrove

final class AppProxyTests: XCTestCase {
    @MainActor func testPresetEditInvalidatesOnlyAffectedRoutes() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = Launcher(directory: directory)
        let preset = ProxyPreset(name: "办公室", endpoint: Endpoint())
        model.prefs.presets = [preset]
        var a = Entry(id: "a", path: "/A")
        a.proxy = .preset(preset.id)
        model.prefs.apps = [a, Entry(id: "b", path: "/B")]
        let generation = model.routeGeneration
        model.rememberRoutes(["a": [.direct], "b": [.direct]], generation: generation)
        model.prefs.presets[0].endpoint.port = 8888
        model.rememberRoutes(["a": [.direct]], generation: generation)
        XCTAssertNil(model.lastRoutes["a"])
        XCTAssertEqual(model.lastRoutes["b"], [.direct])
        XCTAssertNil(RestartRequest(a, model: model))
    }

    @MainActor func testGlobalRediscoveryPreservesIndependentRoute() {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = Launcher(directory: directory)
        var app = Entry(id: "fixed", path: "/A")
        app.proxy = .custom(Endpoint())
        model.prefs.apps = [app, Entry(id: "global", path: "/B")]
        model.resolved = Endpoint()
        let generation = model.routeGeneration
        model.rememberRoutes(["fixed": [.direct], "global": [.direct]], generation: generation)
        model.resolved?.port = 8080
        model.rememberRoutes(["global": [.direct]], generation: generation)
        XCTAssertEqual(model.lastRoutes, ["fixed": [.direct]])
        model.prefs.proxy.manual.port = 9000
        XCTAssertEqual(model.lastRoutes, ["fixed": [.direct]])
        model.prefs.proxy.source = .controller
        XCTAssertTrue(model.lastRoutes.isEmpty)
    }

    @MainActor func testUnavailableCustomProxyNeverUsesGlobalResult() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = Launcher(directory: directory)
        model.resolved = Endpoint()
        model.reachable = true
        var app = Entry(id: "test", path: "/A", policy: .required)
        var endpoint = Endpoint()
        endpoint.port = 0
        app.proxy = .custom(endpoint)
        let value = await model.checkedEndpoint(for: app)
        XCTAssertNil(value)
        XCTAssertEqual(model.resolved, Endpoint())
        XCTAssertEqual(model.reachable, true)
    }
}
