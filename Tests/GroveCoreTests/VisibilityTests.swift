import XCTest
@testable import GroveCore

final class VisibilityTests: XCTestCase {
    func testPeerEvidenceRequiresMatchingAddressAndPort() {
        var ep = Endpoint()
        XCTAssertFalse(ep.matchesPeer("127.0.0.1", port: 7891))
        XCTAssertFalse(ep.matchesPeer("127.0.0.2", port: 7890))
        XCTAssertTrue(ep.matchesPeer("::ffff:127.0.0.1", port: 7890))
        ep.host = "localhost"
        XCTAssertTrue(ep.matchesPeer("::1", port: 7890))
        ep.host = "0:0:0:0:0:0:0:1"
        XCTAssertTrue(ep.matchesPeer("::1", port: 7890))
        XCTAssertEqual(ProxyEvidence(policy: .standard, matched: true, previous: true, reachable: false), .standard)
        XCTAssertEqual(ProxyEvidence(policy: .automatic, matched: false, previous: false, reachable: true), .unknown)
        XCTAssertEqual(ProxyEvidence(policy: .required, matched: false, previous: true, reachable: true), .pending)
        XCTAssertEqual(ProxyEvidence(policy: .required, matched: true, previous: true, reachable: nil), .connected)
        XCTAssertEqual(ProxyEvidence(policy: .automatic, matched: false, previous: false, reachable: false), .unavailable)
    }

    func testMaskedAddressAndInvalidReply() throws {
        let info = try ExitInfo(data: Data(#"{"success":true,"ip":"192.0.2.20","country":"Test","region":"Demo","connection":{"isp":"Fixture"}}"#.utf8))
        XCTAssertEqual(info.masked, "192.•••.•••.20")
        XCTAssertEqual(info.region, "Test · Demo")
        XCTAssertEqual(info.provider, "Fixture")
        let v6 = try ExitInfo(data: Data(#"{"success":true,"ip":"2001:db8::1234"}"#.utf8))
        XCTAssertFalse(v6.masked.contains("1234"))
        XCTAssertThrowsError(try ExitInfo(data: Data(#"{"success":true,"ip":"bad"}"#.utf8)))
        XCTAssertThrowsError(try ExitInfo(data: Data(#"{"success":false,"ip":"192.0.2.5"}"#.utf8)))
    }

    private func fixture() -> (PreferenceStore, URL) {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return (PreferenceStore(directory: dir), dir)
    }

    func testHistoryRotationNoOpAndUndo() throws {
        let (store, _) = fixture()
        var prefs = Preferences()
        for n in 0...7 {
            prefs.proxy.manual.port = 9000 + n
            try store.save(prefs)
            try store.save(prefs)
        }
        let snapshots = try store.history()
        XCTAssertEqual(snapshots.map { $0.preferences.proxy.manual.port }, [9006,9005,9004,9003,9002])
        let next = snapshots[3].preferences
        try store.replace(next, expected: prefs)
        XCTAssertEqual(try store.load(), next)
        XCTAssertEqual(try store.history().first?.preferences, prefs)
        XCTAssertThrowsError(try store.replace(prefs, expected: prefs))
        XCTAssertEqual(try store.load(), next)
    }

    func testBadHistoryBlocksReplacementAndProtectsPrimary() throws {
        let (store, dir) = fixture()
        try store.save(Preferences())
        try Data("invalid".utf8).write(to: dir.appending(path: "preference-history.json"))
        var new = Preferences()
        new.proxy.manual.port = 8181
        XCTAssertThrowsError(try store.replace(new, expected: Preferences()))
        XCTAssertEqual(try store.load(), Preferences())
        XCTAssertTrue(store.contains(dir.appending(path: "preferences.json")))
        XCTAssertFalse(store.contains(dir.deletingLastPathComponent().appending(path: "export.json")))
    }

    func testExportGuardsAlternateDirectoryNames() throws {
        let (store, dir) = fixture()
        try store.save(Preferences())
        let alias = dir.appending(path: "alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: dir)
        XCTAssertTrue(store.contains(alias.appending(path: "preferences.json")))
        XCTAssertTrue(store.contains(URL(fileURLWithPath: dir.path.lowercased()).appending(path: "preferences.json")))
        XCTAssertFalse(store.contains(URL(fileURLWithPath: dir.path + "-other/config.json")))
    }

    func testInactiveInvalidImportedSettingsRejected() throws {
        let (store, _) = fixture()
        var prefs = Preferences()
        prefs.proxy.source = .system
        prefs.proxy.manual.host = "invalid/host"
        XCTAssertThrowsError(try store.export(prefs))
        prefs.proxy.manual = Endpoint()
        prefs.proxy.controllerPort = 65536
        XCTAssertThrowsError(try store.export(prefs))
    }

    func testArchiveRoundTripAndInvalidInputs() throws {
        let (store, _) = fixture()
        var prefs = Preferences()
        let preset = ProxyPreset(name: "Demo", endpoint: Endpoint())
        prefs.presets = [preset]
        prefs.apps = [Entry(id: "demo.app", path: "/Users/private/Demo.app", policy: .required)]
        prefs.apps[0].proxy = .preset(preset.id)
        let data = try store.export(prefs)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("private"))
        let next = try store.imported(data) { _ in "/Applications/Demo.app" }
        prefs.apps[0].path = "/Applications/Demo.app"
        XCTAssertEqual(next, prefs)
        XCTAssertThrowsError(try store.imported(data) { _ in nil })
        XCTAssertThrowsError(try store.imported(Data(repeating: 0, count: PreferenceStore.archiveLimit + 1)) { _ in nil })
        XCTAssertThrowsError(try store.imported(try JSONEncoder().encode(prefs)) { _ in nil })
        var remote = Endpoint()
        remote.host = "example.invalid"
        prefs.proxy.imported = remote
        XCTAssertThrowsError(try store.export(prefs))
        prefs.proxy.imported = nil
        prefs.presets = []
        XCTAssertThrowsError(try store.export(prefs))
        XCTAssertNil(try store.load())
    }
}
