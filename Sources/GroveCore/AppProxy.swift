import Foundation

public enum AppProxy: Codable, Equatable, Sendable {
    case custom(Endpoint)
    case preset(UUID)
}

public struct ProxyPreset: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var endpoint: Endpoint

    public init(name: String, endpoint: Endpoint) {
        self.id = UUID()
        self.name = name
        self.endpoint = endpoint
    }

    public var valid: Bool {
        endpoint.valid && !name.isEmpty && name.count <= 40 &&
            name == name.trimmingCharacters(in: .whitespacesAndNewlines) &&
            name.rangeOfCharacter(from: .controlCharacters) == nil
    }
}

extension Preferences {
    public func preset(_ id: UUID) -> ProxyPreset? {
        presets.first { $0.id == id }
    }

    public func usesPreset(_ id: UUID) -> Bool {
        apps.contains { $0.proxy == .preset(id) }
    }

    public func target(for entry: Entry, global: Endpoint?) -> Endpoint? {
        switch entry.proxy {
        case .none: return global
        case .custom(let endpoint): return endpoint
        case .preset(let id): return preset(id)?.endpoint
        }
    }

    public var validAppProxies: Bool {
        guard Set(presets.map(\.id)).count == presets.count,
              Set(presets.map { $0.name.lowercased() }).count == presets.count,
              presets.allSatisfy(\.valid) else { return false }
        return apps.allSatisfy { $0.proxy == nil || target(for: $0, global: nil)?.valid == true }
    }

    var hasAppProxies: Bool { !presets.isEmpty || apps.contains { $0.proxy != nil } }
}
