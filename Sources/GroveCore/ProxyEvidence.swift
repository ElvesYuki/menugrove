import Foundation
import Network

package enum ProxyEvidence: String, Sendable {
    case connected = "已连指定代理"
    case pending = "仍连旧代理"
    case unavailable = "端口不可用"
    case unknown = "暂无连接数据"
    case standard = "默认启动"

    package init(policy: Policy, matched: Bool, previous: Bool, reachable: Bool?) {
        if policy == .standard { self = .standard }
        else if matched { self = .connected }
        else if reachable == false { self = .unavailable }
        else if previous { self = .pending }
        else { self = .unknown }
    }
}

extension Endpoint {
    package func matchesPeer(_ ip: String, port: Int) -> Bool {
        guard port == self.port else { return false }
        let peer = ip.hasPrefix("::ffff:") ? String(ip.dropFirst(7)) : ip
        if host.lowercased() == "localhost" { return peer == "127.0.0.1" || peer == "::1" }
        if let a = IPv6Address(host), let b = IPv6Address(ip) { return a.rawValue == b.rawValue }
        return host == peer
    }
}

package struct ExitInfo: Equatable, Sendable {
    package let ip: String
    package let region: String
    package let provider: String
    package var masked: String {
        if ip.contains(":") { return String(ip.prefix(while: { $0 != ":" })) + ":••••:••••" }
        let parts = ip.split(separator: ".")
        return "\(parts.first ?? "").•••.•••.\(parts.last ?? "")"
    }

    private struct Payload: Decodable {
        struct Connection: Decodable { let isp: String? }
        let success: Bool
        let ip: String
        let country, region: String?
        let connection: Connection?
    }

    package init(data: Data) throws {
        let value = try JSONDecoder().decode(Payload.self, from: data)
        guard value.success, !value.ip.contains("%"), value.ip.utf8.count <= 45,
              IPv4Address(value.ip) != nil || IPv6Address(value.ip) != nil else { throw URLError(.badServerResponse) }
        ip = value.ip
        func label(_ raw: String?) -> String? {
            guard let raw, !raw.isEmpty, raw.count <= 100, !raw.contains(value.ip),
                  raw.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
            return raw
        }
        let parts = [label(value.country), label(value.region)].compactMap { $0 }
        region = parts.isEmpty ? L("地区未知") : parts.joined(separator: " · ")
        provider = label(value.connection?.isp) ?? L("运营商未知")
    }
}
