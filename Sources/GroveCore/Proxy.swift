import Foundation

public enum ProxyKind: String, Codable, CaseIterable, Sendable { case http = "HTTP", socks5 = "SOCKS5" }
public enum ProxySource: String, Codable, CaseIterable, Sendable {
    case automatic, system, file, manual, controller
    public var label: String {
        switch self {
        case .automatic: L("自动检测")
        case .system: L("系统代理")
        case .file: L("导入配置文件")
        case .manual: L("手动配置")
        case .controller: L("兼容 API")
        }
    }
}
public enum Bypass: String, Codable, CaseIterable, Sendable {
    case service, local, lan, custom
    public var label: String {
        switch self {
        case .service: L("交由代理服务处理")
        case .local: L("仅本机")
        case .lan: L("本机和局域网")
        case .custom: L("自定义")
        }
    }
}

public struct ProxySettings: Codable, Equatable, Sendable {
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

public struct ListenerConfig: Decodable, Sendable {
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

    private static let keys: Set<String> = ["mixed-port", "port", "socks-port"]

    // JSONDecoder accepts repeated keys. Check just the top-level listener keys,
    // skipping escaped strings and nested arrays/objects without decoding nodes.
    private static func uniqueKeys(_ data: Data) -> Bool {
        var depth = 0, seen = Set<String>()
        var start: Int?
        var escaped = false
        var expectingKey = false
        for i in data.indices {
            let b = data[i]
            if let offset = start {
                if escaped { escaped = false }
                else if b == 92 { escaped = true }
                else if b == 34 {
                    if depth == 1 && expectingKey {
                        guard let key = try? JSONDecoder().decode(String.self, from: data[offset...i]) else { return false }
                        if keys.contains(key), !seen.insert(key).inserted { return false }
                        expectingKey = false
                    }
                    start = nil
                }
            } else {
                switch b {
                case 34: start = i
                case 123, 91: depth += 1; if depth == 1 { expectingKey = true }
                case 125, 93: depth -= 1
                case 44 where depth == 1: expectingKey = true
                default: break
                }
            }
        }
        return true
    }

    public static func importedEndpoint(_ data: Data) -> Endpoint? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let document = text.drop(while: { $0 == "\u{feff}" || $0.isNewline })
        if document.first(where: { !$0.isWhitespace }) == "{" {
            guard let config = try? JSONDecoder().decode(Self.self, from: data),
                  [config.mixed, config.http, config.socks].compactMap({ $0 }).allSatisfy({ (0...65535).contains($0) }),
                  uniqueKeys(data) else { return nil }
            return config.endpoint
        }
        func unquote(_ raw: Substring) -> String? {
            let s = raw.trimmingCharacters(in: .whitespaces)
            guard let first = s.first, first == "'" || first == "\"" else { return s }
            guard s.count >= 2, s.last == first else { return nil }
            return String(s.dropFirst().dropLast())
        }
        var ports = [String: Int]()
        for line in document.split(whereSeparator: \.isNewline) {
            guard line.first?.isWhitespace == false else { continue }
            if line.hasPrefix("---") && !ports.isEmpty { return nil }
            guard let colon = line.firstIndex(of: ":"),
                  let key = unquote(line[..<colon]), keys.contains(key) else { continue }
            let raw = line[line.index(after: colon)...]
            let field = raw.prefix { $0 != "#" }
            if field.count < raw.count && field.last?.isWhitespace != true { return nil }
            guard ports[key] == nil, let value = unquote(field),
                  let port = Int(value), (0...65535).contains(port) else { return nil }
            ports[key] = port
        }
        return Self(mode: nil, mixed: ports["mixed-port"], http: ports["port"], socks: ports["socks-port"]).endpoint
    }
}
