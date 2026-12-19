import XCTest
@testable import GroveCore

final class ProxyTests: XCTestCase {
    func testMigrationPreservesCustomBypass() throws {
        let old = #"{"endpoint":{"port":8811,"bypass":"example.org"},"apps":[{"id":"a","path":"/a","policy":"required"}]}"#
        let prefs = try JSONDecoder().decode(Preferences.self, from: Data(old.utf8))
        XCTAssertEqual(prefs.proxy.source, .manual)
        XCTAssertEqual(prefs.proxy.resolve(system: Endpoint(), api: nil)?.port, 8811)
        XCTAssertEqual(prefs.proxy.resolve(system: nil, api: nil)?.bypass, "example.org")
        XCTAssertEqual(prefs.apps.first?.policy, .required)
        let data = try JSONEncoder().encode(prefs)
        XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: data).proxy, prefs.proxy)
    }

    func testSystemAndFallback() {
        let values: [String: Any] = ["HTTPSEnable": 0, "HTTPSProxy": "off", "HTTPSPort": 443,
            "HTTPEnable": 1, "HTTPProxy": "proxy.local", "HTTPPort": 8080,
            "SOCKSEnable": 1, "SOCKSProxy": "localhost", "SOCKSPort": 1080]
        let system = ProxySettings.systemEndpoint(values)
        var settings = ProxySettings()
        XCTAssertEqual(settings.resolve(system: system, api: nil)?.address, "proxy.local:8080")
        XCTAssertEqual(settings.resolve(system: nil, api: nil)?.port, 7890)
        settings.source = .system
        XCTAssertNil(settings.resolve(system: nil, api: Endpoint()))
        settings.source = .controller
        XCTAssertNil(settings.resolve(system: system, api: nil))
        XCTAssertEqual(settings.resolve(system: system, api: Endpoint())?.port, 7890)
    }

    func testListenerImport() throws {
        let file = """
        port: 8080
        mixed-port: '8900' # local
        proxies:
          - name: example
            port: 443
        secret: private-key
        """
        var prefs = Preferences()
        prefs.proxy.source = .file
        prefs.proxy.imported = ListenerConfig.importedEndpoint(Data(file.utf8))
        XCTAssertEqual(prefs.proxy.resolve(system: nil, api: nil)?.port, 8900)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(prefs), as: UTF8.self).contains("private-key"))
        for bad in ["proxies:\n  port: 443", "port: 0", "mixed-port: 65536", "port: 80\nport: 90"] {
            XCTAssertNil(ListenerConfig.importedEndpoint(Data(bad.utf8)))
        }
    }

    func testAPIAndSOCKS() throws {
        let data = Data(#"{"mixed-port":0,"port":0,"socks-port":1080,"mode":"rule"}"#.utf8)
        let config = try JSONDecoder().decode(ListenerConfig.self, from: data)
        XCTAssertEqual(config.mode, "rule")
        var e = try XCTUnwrap(config.endpoint)
        XCTAssertEqual(e.kind, .socks5)
        e.host = "::1"
        let env = e.environment(for: .required, reachable: true)
        XCTAssertEqual(env?["ALL_PROXY"], "socks5h://[::1]:1080")
        XCTAssertEqual(env?["HTTPS_PROXY"], env?["ALL_PROXY"])
        XCTAssertNil(e.environment(for: .required, reachable: false))
        XCTAssertEqual(e.environment(for: .standard, reachable: false), [:])
    }

    func testBypassAndHostValidation() {
        var settings = ProxySettings()
        XCTAssertEqual(settings.resolve(system: nil, api: nil)?.bypass, "")
        settings.bypass = .local
        XCTAssertEqual(settings.resolve(system: nil, api: nil)?.bypass, "localhost,127.0.0.1,::1")
        settings.bypass = .lan
        XCTAssertEqual(settings.resolve(system: nil, api: nil)?.bypass, Endpoint().bypass)
        for host in ["", "http://host", "user@host", "host:7890", "a b", "x/y"] {
            settings.manual.host = host
            XCTAssertNil(settings.resolve(system: nil, api: nil))
        }
    }
}

extension ProxyTests {
    func testConsistentFileValidation() {
        for bad in ["port: '7890", "port: 7890#bad", "mixed-port: 70000\nport: 8888",
                    #"{"port":8888,"mixed-port":70000}"#, #"{"port":1234,"port":8888}"#,
                    #"{"port":1234,"p\u006frt":8888}"#, "port: 8888\nport: 1234"] {
            XCTAssertNil(ListenerConfig.importedEndpoint(Data(bad.utf8)), bad)
        }
        for valid in ["mixed-port: '8888' # valid\nport: 0",
                      #"{"proxies":[{"port":100},{"port":101}],"port":0,"mixed-port":8888}"#] {
            XCTAssertEqual(ListenerConfig.importedEndpoint(Data(valid.utf8))?.port, 8888)
        }
    }
}
