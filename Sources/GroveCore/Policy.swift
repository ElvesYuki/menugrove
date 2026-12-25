import Foundation
import Network

public enum Policy: String, Codable, CaseIterable, Sendable {
    case automatic, required, standard
    public var label: String {
        switch self {
        case .automatic: return L("自动检测")
        case .required: return L("代理必需")
        case .standard: return L("默认启动")
        }
    }
}

public struct Endpoint: Codable, Equatable, Sendable {
    public var host = "127.0.0.1"
    public var kind = ProxyKind.http
    public var port = 7890
    public var bypass = "localhost,127.0.0.1,::1,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16"
    public init() {}
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        port = try c.decode(Int.self, forKey: .port)
        bypass = try c.decode(String.self, forKey: .bypass)
        host = try c.decodeIfPresent(String.self, forKey: .host) ?? host
        kind = try c.decodeIfPresent(ProxyKind.self, forKey: .kind) ?? kind
    }
    public var valid: Bool {
        (1...65535).contains(port) && !bypass.utf8.contains(0) &&
        (IPv6Address(host) != nil || (!host.isEmpty && host.utf8.count <= 253 &&
            host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy {
                (1...63).contains($0.count) && !$0.hasPrefix("-") && !$0.hasSuffix("-") &&
                $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
            }))
    }
    public var address: String { (host.contains(":") ? "[\(host)]" : host) + ":\(port)" }

    // nil blocks startup, an empty dictionary leaves the app's defaults intact.
    public func environment(for policy: Policy, reachable: Bool) -> [String: String]? {
        if policy == .standard { return [:] }
        guard valid && reachable else { return policy == .required ? nil : [:] }
        let url = (kind == .http ? "http://" : "socks5h://") + address
        var env = ["HTTPS_PROXY": url, "NO_PROXY": bypass]
        if kind == .socks5 { env["ALL_PROXY"] = url }
        return env
    }
}

public struct Entry: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var path: String
    public var policy: Policy
    public var proxy: AppProxy?
    public init(id: String, path: String, policy: Policy = .automatic) {
        self.id = id
        self.path = path
        self.policy = policy
    }
}

public struct Preferences: Codable, Equatable, Sendable {
    public var proxy = ProxySettings()
    public var presets: [ProxyPreset] = []
    private enum CodingKeys: String, CodingKey { case proxy, endpoint, apps, presets }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        presets = try c.decodeIfPresent([ProxyPreset].self, forKey: .presets) ?? []
        apps = try c.decode([Entry].self, forKey: .apps)
        if let settings = try c.decodeIfPresent(ProxySettings.self, forKey: .proxy) {
            proxy = settings
        } else {
            proxy.source = .manual
            proxy.manual = try c.decode(Endpoint.self, forKey: .endpoint)
            proxy.bypass = .custom
        }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(proxy, forKey: .proxy)
        try c.encode(apps, forKey: .apps)
        if !presets.isEmpty { try c.encode(presets, forKey: .presets) }
    }
    public var apps: [Entry] = []
    public init() {}
    public mutating func add(_ entry: Entry) {
        if let i = apps.firstIndex(where: { $0.id == entry.id }) {
            apps[i].path = entry.path
        } else { apps.append(entry) }
    }
}
