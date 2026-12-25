import XCTest
@testable import GroveCore

final class AppProxyTests: XCTestCase {
    private func makePreset() -> ProxyPreset {
        var endpoint = Endpoint()
        endpoint.kind = .socks5
        endpoint.port = 1080
        endpoint.bypass = "localhost,example.org"
        return ProxyPreset(name: "办公", endpoint: endpoint)
    }

    func testLegacySnapshotAndRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let original = Data(#"{"endpoint":{"port":7777,"bypass":"localhost"},"apps":[{"id":"A","path":"/A.app","policy":"required"}]}"#.utf8)
        try original.write(to: url.appending(path: "preferences.json"))
        let store = PreferenceStore(directory: url)
        var prefs = try XCTUnwrap(store.load())
        XCTAssertNil(prefs.apps[0].proxy)
        XCTAssertEqual(prefs.target(for: prefs.apps[0], global: prefs.proxy.manual)?.port, 7777)
        let preset = makePreset()
        prefs.presets.append(preset)
        prefs.apps[0].proxy = .preset(preset.id)
        try store.save(prefs)
        XCTAssertEqual(try store.load(), prefs)
        prefs.apps[0].proxy = .custom(Endpoint())
        try store.save(prefs)
        XCTAssertEqual(try store.load(), prefs)
        XCTAssertEqual(try Data(contentsOf: url.appending(path: "preferences.before-app-proxies.json")), original)
        XCTAssertEqual(try store.recover(fromBackup: true).apps[0].proxy, .preset(preset.id))
    }

    func testDamagedSnapshotBlocksFirstUpgradeWithoutOverwritingFiles() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = PreferenceStore(directory: url)
        try store.save(Preferences())
        var upgraded = Preferences()
        upgraded.presets = [makePreset()]
        let snapshot = url.appending(path: "preferences.before-app-proxies.json")
        for data in [Data("broken".utf8), try JSONEncoder().encode(upgraded)] {
            try data.write(to: snapshot)
            XCTAssertThrowsError(try store.save(upgraded))
            XCTAssertEqual(try store.load(), Preferences())
            XCTAssertEqual(try Data(contentsOf: snapshot), data)
        }
    }

    func testSharedPresetUpdatesOnlyItsUsers() {
        var prefs = Preferences()
        let preset = makePreset()
        prefs.presets = [preset]
        var a = Entry(id: "a", path: "/A")
        a.proxy = .preset(preset.id)
        var b = Entry(id: "b", path: "/B")
        b.proxy = .custom(preset.endpoint)
        prefs.apps = [a, b]
        XCTAssertTrue(prefs.usesPreset(preset.id))
        prefs.presets[0].endpoint.port = 1081
        XCTAssertEqual(prefs.target(for: a, global: Endpoint())?.port, 1081)
        XCTAssertEqual(prefs.target(for: b, global: Endpoint())?.port, 1080)
        prefs.add(Entry(id: "a", path: "/Moved"))
        XCTAssertEqual(prefs.apps[0].proxy, a.proxy)
        let address = prefs.target(for: a, global: Endpoint())
        let env = address?.environment(for: .required, reachable: true)
        XCTAssertEqual(env?["ALL_PROXY"], "socks5h://127.0.0.1:1081")
        XCTAssertEqual(env?["NO_PROXY"], "localhost,example.org")
        XCTAssertNil(address?.environment(for: .required, reachable: false))
        XCTAssertEqual(address?.environment(for: .automatic, reachable: false), [:])
        XCTAssertEqual(address?.environment(for: .standard, reachable: true), [:])
    }

    func testBrokenReferencesAndInvalidPresetsDoNotOverwriteFile() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = PreferenceStore(directory: url)
        var prefs = Preferences()
        let preset = makePreset()
        var a = Entry(id: "a", path: "/A")
        a.proxy = .preset(preset.id)
        prefs.presets = [preset]
        prefs.apps = [a]
        try store.save(prefs)
        let saved = prefs
        prefs.presets = []
        XCTAssertNil(prefs.target(for: a, global: Endpoint()))
        XCTAssertThrowsError(try store.save(prefs))
        prefs.presets = [preset, preset]
        XCTAssertThrowsError(try store.save(prefs))
        prefs.presets = [preset, makePreset()]
        XCTAssertThrowsError(try store.save(prefs))
        prefs.presets = [preset]
        var invalid = Endpoint()
        invalid.port = 0
        prefs.apps[0].proxy = .custom(invalid)
        XCTAssertThrowsError(try store.save(prefs))
        XCTAssertEqual(try store.load(), saved)
    }
}
