import XCTest
import GroveCore
@testable import MenuGrove

private actor Counter {
    var calls = 0

    func waitForCall(_ number: Int) async {
        for _ in 0..<200 {
            if calls >= number { return }
            try? await Task.sleep(for: .milliseconds(1))
        }
        XCTFail("probe did not start")
    }

    func probe() async -> ProbeResult {
        calls += 1
        try? await Task.sleep(for: .milliseconds(40))
        return ProbeResult(endpoint: nil, source: "test", reachable: false, confirmed: false)
    }
}

final class ReviewTests: XCTestCase {
    @MainActor func testProbeSharingAndInvalidation() async {
        let counter = Counter()
        let probes = ProbeCoordinator()
        let first = Task { await probes.result(fresh: true) { await counter.probe() } }
        await counter.waitForCall(1)
        _ = await probes.result(fresh: false) { await counter.probe() }
        _ = await first.value
        _ = await probes.result(fresh: false) { await counter.probe() }
        let count = await counter.calls
        XCTAssertEqual(count, 1)
        let launch = Task { await probes.result(fresh: true) { await counter.probe() } }
        await counter.waitForCall(2)
        probes.invalidate()
        let stale = await launch.value
        XCTAssertNil(stale)
    }

    @MainActor func testRecoveryBlocksLaunchBeforeResolvingApplication() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = PreferenceStore(directory: directory)
        var prefs = Preferences()
        prefs.add(Entry(id: UUID().uuidString, path: "/nonexistent.app"))
        try store.save(prefs)
        let launcher = Launcher(directory: directory)
        try Data().write(to: directory.appending(path: "preferences.json"))
        launcher.prefs.apps[0].policy = .required
        XCTAssertTrue(launcher.needsRecovery)
        launcher.launch(launcher.prefs.apps[0]) { XCTFail("unexpected launch") }
        XCTAssertNil(launcher.launchingID)
        XCTAssertTrue(launcher.message.isEmpty)
        XCTAssertNil(launcher.resolved)
    }

    func testListenerCacheRecognizesAtomicFileReplacement() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let files = ListenerFiles()
        for port in [1111, 2222] {
            try Data("mixed-port: \(port)".utf8).write(to: file, options: .atomic)
            let read = await files.read(file, reuse: true)
            XCTAssertEqual(read?.port, port)
        }
        try Data().write(to: file, options: .atomic)
        let missing = await files.read(file, reuse: true)
        XCTAssertNil(missing)
    }
}

extension ReviewTests {
    @MainActor func testLastRoutesSurviveIdleAndFollowIndividualApps() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let launcher = Launcher(directory: dir)
        launcher.prefs.apps = [Entry(id: "a", path: "/A.app"), Entry(id: "b", path: "/B.app")]
        let generation = launcher.routeGeneration
        launcher.rememberRoutes(["a": [.node("X"), .direct], "b": [.direct]], generation: generation)
        launcher.rememberRoutes([:], generation: generation)
        launcher.rememberRoutes(["a": []], generation: generation)
        XCTAssertEqual(launcher.lastRoutes["a"], [.node("X"), .direct])
        launcher.rememberRoutes(["a": [.node("Y")]], generation: generation)
        XCTAssertEqual(launcher.lastRoutes, ["a": [.node("Y")], "b": [.direct]])
        launcher.prefs.apps.removeFirst()
        XCTAssertEqual(launcher.lastRoutes, ["b": [.direct]])
        XCTAssertTrue(Launcher(directory: dir).lastRoutes.isEmpty)
    }

    @MainActor func testRouteSourceChangesRejectOldResults() {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let launcher = Launcher(directory: dir)
        launcher.prefs.apps = [Entry(id: "a", path: "/A.app")]
        launcher.resolved = Endpoint()
        let generation = launcher.routeGeneration
        launcher.rememberRoutes(["a": [.direct]], generation: generation)
        launcher.resolved = nil
        launcher.resolved = Endpoint()
        XCTAssertEqual(launcher.lastRoutes["a"], [.direct])
        launcher.useRouteController(.init(port: 9090, secret: ""))
        launcher.rememberRoutes(["a": [.direct]], generation: generation)
        XCTAssertTrue(launcher.lastRoutes.isEmpty)
        launcher.rememberRoutes(["a": [.direct]], generation: launcher.routeGeneration)
        launcher.resolved?.port = 8888
        XCTAssertTrue(launcher.lastRoutes.isEmpty)
        launcher.rememberRoutes(["a": [.direct]], generation: launcher.routeGeneration)
        launcher.prefs.proxy.manual.port = 8888
        XCTAssertTrue(launcher.lastRoutes.isEmpty)
    }
}
