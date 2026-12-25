import Foundation

package enum ExitRoute: Hashable, Sendable {
    case direct
    case node(String)

    package init?(_ name: String) {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.utf8.count <= 512,
              value.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        switch value.uppercased() {
        case "DIRECT": self = .direct
        case "REJECT", "REJECT-DROP", "PASS", "COMPATIBLE": return nil
        default: self = .node(value)
        }
    }

    package var title: String {
        switch self {
        case .direct: L("直连")
        case .node(let name): name
        }
    }
}

package typealias AppRoutes = [String: Set<ExitRoute>]

package struct RouteOwners: Sendable {
    private let roots: [String: String]
    package let names: [String: String]

    // A separately tracked helper bundle takes precedence over its parent.
    package static func owner(of path: String, roots: [String: String]) -> String? {
        roots.lazy.filter { path.hasPrefix($0.value + "/") }
            .max { $0.value.utf8.count < $1.value.utf8.count }?.key
    }

    package init(roots: [String: String], processes: [String]) {
        self.roots = roots
        var candidates = [String: Set<String>]()
        for path in processes {
            let name = (path as NSString).lastPathComponent
            let id = Self.owner(of: path, roots: roots)
            candidates[name, default: []].insert(id ?? "")
        }
        names = candidates.compactMapValues { ids in
            guard ids.count == 1, let id = ids.first, !id.isEmpty else { return nil }
            return id
        }
    }

    private struct Snapshot: Decodable {
        struct Connection: Decodable {
            struct Metadata: Decodable {
                let processPath: String?
                let process: String?
                let sourceIP: String?
                let network: String?
                let sourcePort: String?

                init(from decoder: Decoder) throws {
                    let fields = try decoder.container(keyedBy: Keys.self)
                    process = try? fields.decode(String.self, forKey: .process)
                    processPath = try? fields.decode(String.self, forKey: .processPath)
                    sourceIP = try? fields.decode(String.self, forKey: .sourceIP)
                    network = try? fields.decode(String.self, forKey: .network)
                    sourcePort = (try? fields.decode(String.self, forKey: .sourcePort))
                        ?? (try? fields.decode(UInt16.self, forKey: .sourcePort)).map(String.init)
                }
                enum Keys: CodingKey { case process, processPath, sourceIP, network, sourcePort }
            }
            let metadata: Metadata?
            let chains: [String]?
        }
        let connections: [Connection]
    }

    package func live(_ data: Data, sources: [String: String] = [:]) throws -> AppRoutes {
        var result = AppRoutes()
        for connection in try JSONDecoder().decode(Snapshot.self, from: data).connections {
            guard let meta = connection.metadata, let first = connection.chains?.first,
                  let route = ExitRoute(first) else { continue }
            let id: String?
            if let path = meta.processPath, path.hasPrefix("/") {
                id = Self.owner(of: path, roots: roots)
            } else if meta.network?.lowercased() == "tcp", let ip = meta.sourceIP, let port = meta.sourcePort,
                      let owner = sources[ip + ":" + port] {
                id = owner
            } else {
                id = names[meta.process ?? ""]
            }
            if let id { result[id, default: []].insert(route) }
        }
        return result
    }
}

package struct RouteCounter: Hashable, Sendable {
    package let app: String
    package let route: ExitRoute
    package init(app: String, route: ExitRoute) {
        self.app = app
        self.route = route
    }
}

// The first sample is a baseline. Never display an entire day's history as live traffic.
package struct RecentRoutes: Sendable {
    private var previous: [RouteCounter: Int64]?
    private var lastSeen = [RouteCounter: TimeInterval]()
    private var sampledAt: TimeInterval?
    private var previousNames = [String: String]()
    package init() {}

    package mutating func sample(_ totals: [RouteCounter: Int64], now: TimeInterval,
                                 names: [String: String] = [:]) -> AppRoutes {
        defer { previous = totals; sampledAt = now; previousNames = names }
        guard let previous, let sampledAt, now >= sampledAt, now - sampledAt <= 15 else {
            lastSeen.removeAll()
            return [:]
        }
        // Aggregates cannot be compared when a helper joins, exits or changes owner.
        var changed = Set<String>()
        for (name, id) in names where previousNames[name] != id { changed.insert(id) }
        for (name, id) in previousNames where names[name] != id { changed.insert(id) }
        lastSeen = lastSeen.filter { key, time in
            !changed.contains(key.app) && now - time < 15 && totals[key] != nil
                && totals[key, default: 0] >= previous[key, default: 0]
        }
        for (key, count) in totals where !changed.contains(key.app) && count > previous[key, default: 0] {
            lastSeen[key] = now
        }
        var result = AppRoutes()
        for key in lastSeen.keys { result[key.app, default: []].insert(key.route) }
        return result
    }
}
