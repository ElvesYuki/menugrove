import XCTest
@testable import GroveCore

final class ProxyDiscoveryTests: XCTestCase {
    func testOnlyReadActiveClients() {
        let active = Set(["party.mihomo.app", "unknown"])
        let results = ProxyDiscovery.candidates(running: active) { path in
            XCTAssertEqual(path, "mihomo-party/work/config.yaml")
            return ListenerConfig.importedEndpoint(Data("mixed-port: 17891\nsocks-port: 1080".utf8))
        }
        XCTAssertEqual(results.map { $0.0 }, ["Clash Party"])
        XCTAssertEqual(results.first?.1.address, "127.0.0.1:17891")
        XCTAssertEqual(results.first?.1.kind, .http)
    }

    func testSocksOnlyAndInvalidClients() {
        let active = Set(ProxyDiscovery.clients.map(\.bundleID))
        let matches = ProxyDiscovery.candidates(running: active) { path in
            if path.hasPrefix("com.follow.clash/") { return nil }
            if path.hasSuffix("/clash-verge.yaml") { return ListenerConfig.importedEndpoint(Data("socks-port: 19999".utf8)) }
            return ListenerConfig.importedEndpoint(Data("mixed-port: 65536".utf8))
        }
        XCTAssertEqual(matches.map { $0.0 }, ["Clash Verge Rev"])
        XCTAssertEqual(matches.first?.1.kind, .socks5)
        XCTAssertEqual(matches.first?.1.port, 19999)
    }

    func testTunnelReplies() {
        let marker = Data("fixture".utf8)
        for line in ["HTTP/1.1 200 Connection established", "HTTP/1.0 200 OK", "HTTP/1.1 204"] {
            let header = Data((line + "\r\n\r\n").utf8)
            XCTAssertTrue(ProxyDiscovery.acceptsTunnel(header + marker, greeting: marker))
            XCTAssertFalse(ProxyDiscovery.acceptsTunnel(header, greeting: marker))
            XCTAssertFalse(ProxyDiscovery.acceptsTunnel(header + Data("other".utf8), greeting: marker))
        }
        for line in ["HTTP/1.1 407 Proxy Authentication Required", "HTTP/1.1 200 OK\r\nContent-Length: 50", ""] {
            let reply = Data((line + "\r\n\r\n").utf8) + marker
            XCTAssertFalse(ProxyDiscovery.acceptsTunnel(reply, greeting: marker))
        }
    }
}

extension ProxyDiscoveryTests {
    func testPrecedenceAndConflicts() async {
        var settings = ProxySettings()
        settings.manual.port = 23456
        settings.bypass = .local
        let first = Endpoint()
        var other = first
        other.port = 17890
        func unexpected() async -> Endpoint? { XCTFail("unexpected scan"); return nil }
        let result = await ProxyDiscovery.select(settings: settings, clients: [("A", first), ("B", other)],
                                                 reachable: { $0.port == 17890 }, scan: unexpected)
        XCTAssertEqual(result.source, "B")
        XCTAssertEqual(result.endpoint?.bypass, "localhost,127.0.0.1,::1")
        let conflict = await ProxyDiscovery.select(settings: settings, clients: [("A", first), ("B", other)],
                                                   reachable: { _ in true }, scan: unexpected)
        XCTAssertNil(conflict.endpoint)
        let fallback = await ProxyDiscovery.select(settings: settings, clients: [],
                                                   reachable: { _ in true }, scan: unexpected)
        XCTAssertEqual(fallback.endpoint?.port, 23456)
    }

    func testDefaultRequiresHandshakeAndPreservesBypass() async {
        var settings = ProxySettings()
        settings.bypass = .custom
        settings.manual.bypass = "example.net"
        var found = Endpoint()
        found.kind = .socks5
        found.port = 1080
        let result = await ProxyDiscovery.select(settings: settings, clients: [],
            reachable: { _ in XCTFail("default port must pass protocol detection"); return true }, scan: { found })
        XCTAssertEqual(result.endpoint?.kind, .socks5)
        XCTAssertEqual(result.endpoint?.bypass, "example.net")
        let missing = await ProxyDiscovery.select(settings: settings, clients: [], reachable: { _ in false }, scan: { nil })
        XCTAssertNil(missing.endpoint)
    }
}
