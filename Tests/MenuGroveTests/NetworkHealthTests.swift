import Darwin
import XCTest
import GroveCore
@testable import MenuGrove

final class NetworkHealthTests: XCTestCase {
    func testUnresolvedProxyDoesNotTriggerRepeatedDiscoveryForOpenPort() {
        var listener = ListenerState()
        XCTAssertTrue(listener.record(true))
        // Discovery now returns no endpoint. The previous listener is still open.
        XCTAssertFalse(listener.record(true))
        XCTAssertFalse(listener.record(true))
        XCTAssertTrue(listener.record(false))
        XCTAssertFalse(listener.record(false))
        XCTAssertTrue(listener.record(true))
    }

    @MainActor private func makeLauncher(_ directory: URL, port: Int) throws -> Launcher {
        var prefs = Preferences()
        prefs.proxy.source = .manual
        prefs.proxy.manual.port = port
        try PreferenceStore(directory: directory).save(prefs)
        return Launcher(directory: directory)
    }

    // A bound but non-listening socket reserves the test port while it is down.
    private func socketOnLoopback() throws -> (Int32, UInt16) {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw POSIXError(.EIO) }
        var address = sockaddr_in()
        var length = socklen_t(MemoryLayout.size(ofValue: address))
        address.sin_len = UInt8(length)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let ok = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, length) == 0 && getsockname(fd, $0, &length) == 0
            }
        }
        guard ok else { close(fd); throw POSIXError(.EADDRINUSE) }
        return (fd, UInt16(bigEndian: address.sin_port))
    }

    @MainActor func testLocalDisconnectRecoveryAndLatency() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let (fd, port) = try socketOnLoopback()
        var closed = false
        defer { if !closed { close(fd) } }
        let model = try makeLauncher(directory, port: Int(port))
        await model.refresh()
        XCTAssertEqual(model.reachable, false)
        XCTAssertEqual(listen(fd, 10), 0)
        await model.checkHealth()
        XCTAssertEqual(model.reachable, true)
        XCTAssertFalse(model.confirmed)
        model.diagnose { _ in HTTPSMeasurement(status: 403, elapsed: .milliseconds(1234)) }
        for _ in 0..<100 where model.diagnosing { try await Task.sleep(for: .milliseconds(2)) }
        XCTAssertEqual(model.measurement?.milliseconds, 1234)
        XCTAssertTrue(model.diagnostic.contains("HTTP 403"))
        closed = close(fd) == 0
        XCTAssertTrue(closed)
        await model.checkHealth()
        XCTAssertEqual(model.reachable, false)
        XCTAssertNil(model.measurement)
        XCTAssertTrue(model.diagnostic.isEmpty)
    }

    @MainActor func testWakeAndNetworkChangesClearStaleMeasurementsAndReprobe() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let (fd, port) = try socketOnLoopback()
        defer { close(fd) }
        let model = try makeLauncher(directory, port: Int(port))
        let health = NetworkHealth(model)
        model.reachable = true
        model.resolved = model.prefs.proxy.manual
        model.diagnose { _ in
            try? await Task.sleep(for: .milliseconds(50))
            return HTTPSMeasurement(status: 200, elapsed: .milliseconds(30))
        }
        health.sleep()
        XCTAssertNil(model.reachable)
        XCTAssertFalse(model.diagnosing)
        health.wake()
        health.pathChanged(offline: true)
        XCTAssertTrue(model.offline)
        health.pathChanged(offline: false)
        XCTAssertFalse(model.offline)
        for _ in 0..<60 where model.reachable == nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(model.reachable, false)
        XCTAssertNil(model.measurement)
        XCTAssertTrue(model.diagnostic.isEmpty)
    }

    @MainActor func testFailedMeasurementDoesNotChangePortStatus() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = try makeLauncher(directory, port: 7890)
        model.resolved = model.prefs.proxy.manual
        model.reachable = true
        model.diagnose { _ in throw URLError(.timedOut) }
        for _ in 0..<100 where model.diagnosing { try await Task.sleep(for: .milliseconds(2)) }
        XCTAssertTrue(model.diagnostic.contains(L("chatgpt.com 测速失败，请检查代理协议、分流和网络")))
        XCTAssertNil(model.measurement)
        XCTAssertEqual(model.reachable, true)
    }
}
