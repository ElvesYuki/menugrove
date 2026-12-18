import Foundation

public enum ProxyKind: String, Codable, CaseIterable { case http = "HTTP", socks5 = "SOCKS5" }
public enum ProxySource: String, Codable, CaseIterable {
    case automatic, system, file, manual, controller
    public var label: String {
        switch self {
        case .automatic: "自动检测"
        case .system: "系统代理"
        case .file: "导入配置文件"
        case .manual: "手动配置"
        case .controller: "兼容 API"
        }
    }
}
public enum Bypass: String, Codable, CaseIterable {
    case service, local, lan, custom
    public var label: String {
        switch self {
        case .service: "交由代理服务处理"
        case .local: "仅本机"
        case .lan: "本机和局域网"
        case .custom: "自定义"
        }
    }
}

public struct ProxySettings: Codable, Equatable {
    public var source = ProxySource.automatic
    public var manual = Endpoint()
    public var imported: Endpoint?
    public var controllerPort = 9090
    public var bypass = Bypass.service
    public init() {}

    public func resolve(system: Endpoint?, api: Endpoint?) -> Endpoint? {
        var selected: Endpoint?
        switch source {
        case .automatic: selected = system ?? manual
        case .system: selected = system
        case .manual: selected = manual
        case .file: selected = imported
        case .controller: selected = api
        }
        guard var endpoint = selected else { return nil }
        switch bypass {
        case .service: endpoint.bypass = ""
        case .local: endpoint.bypass = "localhost,127.0.0.1,::1"
        case .lan: endpoint.bypass = Endpoint().bypass
        case .custom: endpoint.bypass = manual.bypass
        }
        return endpoint.valid ? endpoint : nil
    }

    public static func systemEndpoint(_ values: [String: Any]) -> Endpoint? {
        for key in ["HTTPS", "HTTP", "SOCKS"] {
            guard values[key + "Enable"] as? Int == 1,
                  let host = values[key + "Proxy"] as? String,
                  let port = values[key + "Port"] as? Int else { continue }
            var e = Endpoint()
            e.host = host
            e.port = port
            e.kind = key == "SOCKS" ? .socks5 : .http
            if e.valid { return e }
        }
        return nil
    }
}

public struct ListenerConfig: Decodable {
    public let mode: String?
    private let mixed, http, socks: Int?
    enum CodingKeys: String, CodingKey {
        case mixed = "mixed-port", http = "port", socks = "socks-port", mode
    }
    public var endpoint: Endpoint? {
        for (port, kind) in [(mixed, ProxyKind.http), (http, .http), (socks, .socks5)] {
            guard let port, (1...65535).contains(port) else { continue }
            var e = Endpoint()
            e.kind = kind
            e.port = port
            return e
        }
        return nil
    }

    // Read only top-level scalar listener ports. Never interpret tags, subscriptions or node lists.
    public static func importedEndpoint(_ data: Data) -> Endpoint? {
        if let config = try? JSONDecoder().decode(Self.self, from: data) { return config.endpoint }
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        var ports = [String: Int]()
        for line in text.trimmingCharacters(in: CharacterSet(charactersIn: "\u{feff}")).split(whereSeparator: \.isNewline) {
            guard line.first?.isWhitespace == false else { continue }
            if line.hasPrefix("---") && !ports.isEmpty { return nil }
            let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            let trim = CharacterSet(charactersIn: " \t'\"")
            let key = parts[0].trimmingCharacters(in: trim)
            guard ["mixed-port", "port", "socks-port"].contains(key) else { continue }
            let value = parts[1].prefix { $0 != "#" }.trimmingCharacters(in: trim)
            guard ports[key] == nil, let port = Int(value), (0...65535).contains(port) else { return nil }
            ports[key] = port
        }
        return Self(mode: nil, mixed: ports["mixed-port"], http: ports["port"], socks: ports["socks-port"]).endpoint
    }
}
