import XCTest
import GroveCore
@testable import MenuGrove

private actor CheckRecorder {
    var ports = [Int]()
    func measure(_ endpoint: Endpoint) -> HTTPSMeasurement {
        ports.append(endpoint.port)
        return HTTPSMeasurement(status: 403, elapsed: .milliseconds(125))
    }
}

final class NetworkCenterTests: XCTestCase {
    @MainActor private func fixture() throws -> (Launcher, URL) {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        var prefs = Preferences()
        prefs.proxy.source = .manual
        var app = Entry(id: "example.hidden.app", path: "/Users/person/PrivateName.app")
        var independent = Endpoint()
        independent.port = 8217
        independent.host = "local.invalid"
        app.proxy = .custom(independent)
        prefs.apps = [app]
        try PreferenceStore(directory: dir).save(prefs)
        let launcher = Launcher(directory: dir)
        launcher.resolved = prefs.proxy.manual
        launcher.reachable = true
        return (launcher, dir)
    }

    @MainActor func testPermissionDeniedDoesNotEnableNotifications() async throws {
        let (model, dir) = try fixture()
        let center = model.network
        XCTAssertFalse(center.journal.alerts)
        await center.setAlerts(true) { false }
        XCTAssertTrue(center.permissionError)
        XCTAssertFalse(NetworkCenter(directory: dir).journal.alerts)
        await center.setAlerts(true) { true }
        XCTAssertTrue(center.journal.alerts)
        await center.setAlerts(false) { XCTFail("Disabling must not prompt"); return true }
        XCTAssertFalse(center.journal.alerts)
    }

    @MainActor func testScheduledChecksAreOptInAndRespectWakeAndOffline() async throws {
        let (model, _) = try fixture()
        let center = model.network
        let checks = CheckRecorder()
        let start = Date().addingTimeInterval(120)
        center.tick(model, now: start) { await checks.measure($0) }
        center.configure { $0.frequency = .minute }
        center.pause(sleep: true)
        center.tick(model, now: start) { await checks.measure($0) }
        center.wake(at: start)
        center.tick(model, now: start.addingTimeInterval(10)) { await checks.measure($0) }
        model.offline = true
        center.tick(model, now: start.addingTimeInterval(25)) { await checks.measure($0) }
        try await Task.sleep(for: .milliseconds(25))
        let calls = await checks.ports
        XCTAssertTrue(calls.isEmpty)
        model.offline = false
        for n in 30...32 {
            center.tick(model, now: start.addingTimeInterval(Double(n))) { await checks.measure($0) }
        }
        for _ in 0..<100 where center.journal.samples.isEmpty { try await Task.sleep(for: .milliseconds(2)) }
        let ports = await checks.ports
        XCTAssertEqual(ports, [7890])
        XCTAssertEqual(center.journal.samples.first?.status, 403)
        XCTAssertNil(model.measurement)
    }

    @MainActor func testApplicationDiagnosticsStaySeparateAndReportIsSanitized() async throws {
        let (model, dir) = try fixture()
        let center = model.network
        let checks = CheckRecorder()
        center.selectedID = model.prefs.apps.first?.id
        center.run(model) { _, endpoint in await checks.measure(endpoint) }
        for _ in 0..<100 where center.running { try await Task.sleep(for: .milliseconds(2)) }
        let ports = await checks.ports
        XCTAssertEqual(ports, [8217,8217,8217])
        XCTAssertEqual(center.results.map(\.check), DiagnosticCheck.allCases)
        XCTAssertTrue(center.journal.samples.isEmpty)
        model.message = "private-error"
        model.detail = "private-source"
        center.configure { $0.trackRoutes = true }
        center.routes(["example.hidden.app": [.node("private-exit")]], previous: ["example.hidden.app": [.direct]])
        let text = DiagnosticReport(model).text
        XCTAssertTrue(text.contains("403"))
        for value in ["example.hidden.app", "PrivateName", "/Users/", "8217", "local.invalid", "private-error", "private-source", "private-exit"] {
            XCTAssertFalse(text.contains(value))
        }
        let json = try String(contentsOf: dir.appending(path: "network-health.json"), encoding: .utf8)
        XCTAssertFalse(json.contains("private-exit"))
        XCTAssertEqual(NetworkCenter(directory: dir).journal.events.last?.kind, .node)
        center.configure { $0.trackRoutes = false }
        XCTAssertTrue(NetworkCenter(directory: dir).journal.events.isEmpty)
        center.selectedID = "missing"
        XCTAssertNil(center.target(model))
        XCTAssertTrue(center.results.isEmpty)
    }

    @MainActor func testCancellationDropsLateResultsAndClearPersists() async throws {
        let (model, dir) = try fixture()
        let center = model.network
        center.run(model) { _,_ in
            try? await Task.sleep(for: .milliseconds(100))
            return HTTPSMeasurement(status: 200, elapsed: .milliseconds(1))
        }
        model.resetNetwork()
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertFalse(center.running)
        XCTAssertTrue(center.results.isEmpty)
        XCTAssertTrue(center.journal.samples.isEmpty)
        center.record(nil)
        center.clear()
        let restored = NetworkCenter(directory: dir)
        XCTAssertTrue(restored.journal.events.isEmpty)
        XCTAssertTrue(restored.journal.samples.isEmpty)
    }

    @MainActor func testDisableDuringScheduledCheckDropsLateSample() async throws {
        let (model, dir) = try fixture()
        let center = model.network
        let recorder = CheckRecorder()
        center.configure { $0.frequency = .minute }
        center.tick(model, now: Date().addingTimeInterval(65)) { endpoint in
            let result = await recorder.measure(endpoint)
            try? await Task.sleep(for: .seconds(5))
            return result
        }
        for _ in 0..<100 {
            if await !recorder.ports.isEmpty { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        let ports = await recorder.ports
        XCTAssertEqual(ports, [7890])
        center.configure { $0.frequency = .manual }
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertTrue(center.journal.samples.isEmpty)
        XCTAssertEqual(NetworkCenter(directory: dir).journal.frequency, .manual)
    }

    @MainActor func testPortChangeInvalidatesOnlyDependentDiagnostics() async throws {
        let (model, _) = try fixture()
        let center = model.network
        let recorder = CheckRecorder()
        center.run(model) { _, endpoint in await recorder.measure(endpoint) }
        for _ in 0..<100 where center.running { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(center.results.count, 3)
        model.reachable = false
        XCTAssertTrue(center.results.isEmpty)
        XCTAssertNil(center.checkedAt)
        center.selectedID = model.prefs.apps.first?.id
        center.run(model) { _, endpoint in await recorder.measure(endpoint) }
        for _ in 0..<100 where center.running { try await Task.sleep(for: .milliseconds(5)) }
        model.reachable = true
        model.resolved = nil
        XCTAssertEqual(center.results.count, 3)
        model.resetNetwork()
        XCTAssertTrue(center.results.isEmpty)
    }

    @MainActor func testCorruptHistoryDoesNotBlockPreferences() throws {
        let (_, dir) = try fixture()
        try Data("broken".utf8).write(to: dir.appending(path: "network-health.json"))
        let model = Launcher(directory: dir)
        XCTAssertFalse(model.needsRecovery)
        XCTAssertTrue(model.network.saveFailed)
        XCTAssertEqual(model.network.journal.frequency, .manual)
        XCTAssertFalse(model.network.journal.alerts)
        XCTAssertFalse(model.network.journal.trackRoutes)
    }
}

extension NetworkCenterTests {
    @MainActor func testExitUsesSelectedProxyAndNeverEntersReport() async throws {
        let (model, dir) = try fixture()
        let center = model.network
        let recorder = CheckRecorder()
        let info = try ExitInfo(data: Data(#"{"success":true,"ip":"192.0.2.17","country":"Fixture"}"#.utf8))
        center.selectedID = "example.hidden.app"
        center.queryExit(model) { endpoint in
            _ = await recorder.measure(endpoint)
            return info
        }
        for _ in 0..<100 where center.querying { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(center.exitResult, info)
        XCTAssertFalse(DiagnosticReport(model).text.contains(info.ip))
        XCTAssertTrue(center.journal.samples.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appending(path: "network-health.json").path))
        center.selectedID = nil
        XCTAssertNil(center.exitResult)
        center.queryExit(model) { endpoint in
            _ = await recorder.measure(endpoint)
            return info
        }
        for _ in 0..<100 where center.querying { try await Task.sleep(for: .milliseconds(5)) }
        let ports = await recorder.ports
        XCTAssertEqual(ports, [8217,7890])
        model.resetNetwork()
        XCTAssertNil(center.exitDate)
        XCTAssertNil(center.exitResult)
    }

    @MainActor func testExitCancellationOfflineAndProxyIsolation() async throws {
        let (model, _) = try fixture()
        let center = model.network
        let recorder = CheckRecorder()
        let info = try ExitInfo(data: Data(#"{"success":true,"ip":"2001:db8::1"}"#.utf8))
        model.offline = true
        center.queryExit(model) { ep in _ = await recorder.measure(ep); return info }
        XCTAssertFalse(center.querying)
        model.offline = false
        center.selectedID = "absent"
        center.queryExit(model) { ep in _ = await recorder.measure(ep); return info }
        XCTAssertFalse(center.querying)
        center.selectedID = nil
        center.queryExit(model) { ep in
            _ = await recorder.measure(ep)
            try? await Task.sleep(for: .seconds(3))
            return info
        }
        for _ in 0..<100 {
            if await !recorder.ports.isEmpty { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        center.selectedID = "example.hidden.app"
        try await Task.sleep(for: .milliseconds(20))
        let ports = await recorder.ports
        XCTAssertEqual(ports, [7890])
        XCTAssertNil(center.exitResult)
        XCTAssertFalse(center.querying)
        let session = try ProxyService.diagnosticSession(Endpoint())
        defer { session.invalidateAndCancel() }
        XCTAssertEqual(session.configuration.proxyConfigurations.first?.allowFailover, false)
        XCTAssertNil(session.configuration.urlCredentialStorage)
        XCTAssertNil(session.configuration.httpCookieStorage)
        XCTAssertNil(session.configuration.urlCache)
    }

    @MainActor func testNoDiscoveredAddressDoesNotMeanPortFailure() throws {
        let (model, _) = try fixture()
        var app = model.prefs.apps[0]
        app.proxy = nil
        model.reachable = false
        XCTAssertEqual(model.availability(app, at: Date()), false)
        model.resolved = nil
        XCTAssertNil(model.availability(app, at: Date()))
    }

    @MainActor func testAddressChangeHistoryAndPortExpiry() throws {
        let (model, _) = try fixture()
        let app = model.prefs.apps[0]
        let old = try XCTUnwrap(model.prefs.target(for: app, global: nil))
        model.notePort(false, for: old)
        XCTAssertEqual(model.availability(app, at: Date()), false)
        XCTAssertNil(model.availability(app, at: Date().addingTimeInterval(31)))
        model.prefs.apps[0].proxy = nil
        XCTAssertEqual(model.previousTargets[app.id], old)
        model.prefs.apps = []
        XCTAssertNil(model.previousTargets[app.id])
    }
}
