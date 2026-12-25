import Foundation

package enum ProxyDiscovery {
    package struct Client: Sendable {
        package let name: String
        package let bundleID: String
        package let relativePath: String
    }

    package static let clients = [
        Client(name: "FlClash", bundleID: "com.follow.clash", relativePath: "com.follow.clash/config.yaml"),
        Client(name: "Clash Party", bundleID: "party.mihomo.app", relativePath: "mihomo-party/work/config.yaml"),
        Client(name: "Clash Verge Rev", bundleID: "io.github.clash-verge-rev.clash-verge-rev",
               relativePath: "io.github.clash-verge-rev.clash-verge-rev/clash-verge.yaml")
    ]

    // Stable preference order, independent of which network callback finishes first.
    package static let ports = [7890, 7897, 7891, 7892, 1080, 1086, 1087, 2080, 10808, 10809, 6152, 6153, 8080, 8888]

    package static func candidates(running: Set<String>, read: (String) -> Endpoint?) -> [(String, Endpoint)] {
        clients.compactMap { client in
            guard running.contains(client.bundleID), let endpoint = read(client.relativePath) else { return nil }
            return (client.name, endpoint)
        }
    }

    package static func select(settings: ProxySettings, clients: [(String, Endpoint)],
                               reachable: (Endpoint) async -> Bool,
                               scan: () async -> Endpoint?) async -> (endpoint: Endpoint?, source: String) {
        var available = [(String, Endpoint)]()
        for client in clients where await reachable(client.1) {
            available.append(client)
        }
        if let (name, first) = available.first {
            guard available.allSatisfy({ $0.1.port == first.port && $0.1.kind == first.kind }) else {
                return (nil, L("多个代理可用，请手动选择地址"))
            }
            return (settings.resolve(system: first, api: nil), name)
        }
        // The factory default is covered by the common-port checks.
        let fallback = settings.manual
        if (fallback.address != Endpoint().address || fallback.kind != .http),
           await reachable(fallback) {
            return (settings.resolve(system: nil, api: nil), L("备用地址"))
        }
        if let match = await scan() {
            return (settings.resolve(system: match, api: nil), L("本机端口检测"))
        }
        return (nil, L("未发现代理，请检查客户端或手动配置"))
    }

    // A successful status is necessary but not sufficient. The caller also checks
    // that the random greeting from its own loopback listener crossed the tunnel.
    package static func acceptsTunnel(_ reply: Data, greeting: Data) -> Bool {
        guard !greeting.isEmpty, let end = reply.range(of: Data("\r\n\r\n".utf8)),
              reply[end.upperBound...] == greeting,
              let header = String(data: reply[..<end.lowerBound], encoding: .ascii) else { return false }
        let lines = header.lowercased().components(separatedBy: "\r\n")
        let fields = lines[0].split(separator: " ", maxSplits: 2)
        guard fields.count >= 2, ["http/1.1", "http/1.0"].contains(fields[0]),
              fields[1].count == 3, let code = Int(fields[1]), (200...299).contains(code) else { return false }
        return !lines.dropFirst().contains { $0.hasPrefix("content-length:") || $0.hasPrefix("transfer-encoding:") }
    }
}
