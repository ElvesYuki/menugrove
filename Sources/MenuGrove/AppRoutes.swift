import SwiftUI
import GroveCore
import SQLite3

private struct RouteQuery: Equatable, Sendable {
    var roots: [String: String]
    var endpoints: [String: Endpoint]
    var previous: [String: Endpoint]
    var generation: UUID
    var controller: Int?
    var statistics: Bool
}

private struct RouteDisplay: Equatable, Sendable {
    var values = AppRoutes()
    var source = L("正在检查路由")
    var recent = false
    var oldPeers = Set<String>()
    var peers = Set<String>()
    var addresses = [String: String]()
}

private enum RoutesKey: EnvironmentKey {
    static let defaultValue = RouteDisplay()
}

private extension EnvironmentValues {
    var appRoutes: RouteDisplay {
        get { self[RoutesKey.self] }
        set { self[RoutesKey.self] = newValue }
    }
}

private actor RouteReader {
    private var recent = RecentRoutes()

    func read(_ query: RouteQuery, token: String) async -> RouteDisplay {
        let sockets = ProcessConnections(roots: query.roots, endpoints: query.endpoints, previous: query.previous)
        var display = await routes(query, token: token, sockets: sockets)
        display.oldPeers = sockets.previousPeers
        display.peers = sockets.connected
        display.addresses = query.endpoints.mapValues(\.address)
        return display
    }

    private func routes(_ query: RouteQuery, token: String, sockets: ProcessConnections) async -> RouteDisplay {
        if let port = query.controller {
            do {
                let data = try await ProxyService.controllerData(port: port, token: token, connections: true)
                return RouteDisplay(values: try sockets.owners.live(data, sources: sockets.sources), source: L("兼容 API · 当前可识别的连接"))
            } catch { return RouteDisplay(source: L("无法读取兼容 API 的连接列表，请检查控制端口和密钥")) }
        }
        guard query.statistics else { return RouteDisplay(source: L("选择「兼容 API」可读取支持进程识别的代理连接")) }
        let url = URL.applicationSupportDirectory.appending(path: "com.follow.clash/usage.sqlite")
        guard let totals = UsageReader.read(url, names: sockets.owners.names) else {
            recent = RecentRoutes()
            return RouteDisplay(source: L("无法读取近期流量统计"))
        }
        let values = recent.sample(totals, now: Date.timeIntervalSinceReferenceDate, names: sockets.owners.names)
        return RouteDisplay(values: values, source: L("FlClash · 近 15 秒观察到的流量增量，按进程名匹配"), recent: true)
    }
}

// Optional adapter. Only query aggregate byte counts for tracked executable names.
enum UsageReader {
    static func read(_ url: URL, names: [String: String], date: Date = Date()) -> [RouteCounter: Int64]? {
        guard !names.isEmpty else { return [:] }
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return nil }
        let dateParts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        guard let year = dateParts.year, let month = dateParts.month, let day = dateParts.day else { return nil }
        let placeholders = Array(repeating: "?", count: names.count).joined(separator: ",")
        let sql = """
        SELECT app,node,direct,SUM(up+down) FROM usage_records
        WHERE day=? AND app IN (\(placeholders)) GROUP BY app,node,direct
        """
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK,
              sqlite3_bind_int(statement, 1, Int32(year * 10000 + month * 100 + day)) == SQLITE_OK else { return nil }
        for (index, name) in names.keys.enumerated() {
            guard sqlite3_bind_text(statement, Int32(index + 2), name, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK else { return nil }
        }
        var totals = [RouteCounter: Int64]()
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_DONE: return totals
            case SQLITE_ROW:
                guard let app = sqlite3_column_text(statement, 0), let id = names[String(cString: app)],
                      let node = sqlite3_column_text(statement, 1) else { continue }
                let direct = sqlite3_column_int(statement, 2)
                let route: ExitRoute
                if direct == 1 { route = .direct }
                else if direct == 0, let value = ExitRoute(String(cString: node)), value != .direct { route = value }
                else { continue }
                let key = RouteCounter(app: id, route: route)
                let bytes = sqlite3_column_int64(statement, 3)
                guard bytes >= 0, totals[key, default: 0] <= Int64.max - bytes else { return nil }
                totals[key, default: 0] += bytes
            default: return nil
            }
        }
    }
}

private struct RouteMonitor: ViewModifier {
    @EnvironmentObject var model: Launcher
    @State private var display = RouteDisplay()
    @State private var current: RouteQuery?

    func body(content: Content) -> some View {
        let query = RouteQuery(
            roots: model.needsRecovery ? [:] : Dictionary(uniqueKeysWithValues: model.prefs.apps.compactMap { entry in
                guard let path = entry.running?.bundleURL?.path else { return nil }
                return (entry.id, path)
            }),
            endpoints: Dictionary(uniqueKeysWithValues: model.prefs.apps.compactMap { entry in
                model.prefs.target(for: entry, global: model.resolved).map { (entry.id, $0) }
            }), previous: model.previousTargets, generation: model.routeGeneration,
            controller: model.routeController?.port ?? (model.prefs.proxy.source == .controller ? model.prefs.proxy.controllerPort : nil),
            statistics: !NSRunningApplication.runningApplications(withBundleIdentifier: "com.follow.clash").isEmpty)
        content.environment(\.appRoutes, current == query ? display : RouteDisplay())
            .task(id: query) { [token = model.routeController?.secret ?? model.token] in
                current = query
                display = RouteDisplay()
                guard !query.roots.isEmpty else { return }
                let reader = RouteReader()
                while !Task.isCancelled {
                    let next = await reader.read(query, token: token)
                    guard !Task.isCancelled, query.generation == model.routeGeneration else { return }
                    model.rememberRoutes(next.values, generation: query.generation)
                    if display != next { display = next }
                    if query.endpoints.isEmpty && query.controller == nil && !query.statistics { return }
                    do { try await Task.sleep(for: .seconds(2)) } catch { return }
                }
            }
    }
}

extension View {
    func monitorRoutes() -> some View { modifier(RouteMonitor()) }
}

struct PeerLabel: View {
    @Environment(\.appRoutes) private var display
    let id: String
    var body: some View {
        if display.peers.contains(id), let address = display.addresses[id] {
            Label(L("已连接 ") + address, systemImage: "link").foregroundStyle(Color.grove)
        } else {
            Text(L("未观察到匹配连接")).foregroundStyle(.secondary)
        }
    }
}

struct RouteLabel: View {
    @EnvironmentObject private var model: Launcher
    @Environment(\.appRoutes) private var display
    let id: String
    var entry: Entry? = nil

    var body: some View {
        let live = display.values[id] ?? []
        let routes = live.isEmpty ? model.lastRoutes[id] ?? [] : live
        let historical = live.isEmpty && !routes.isEmpty
        let names = routes.map(\.title).sorted()
        let linked = display.peers.contains(id)
        let unknown = linked ? L("已连代理 · 节点未知") : L("路由未知")
        let peer = linked ? L("已连接 ") + (display.addresses[id] ?? "") + "\n" : ""
        let prefix = historical ? L("上次 · ") : display.recent ? L("近期 · ") : ""
        let summary = names.isEmpty ? unknown : prefix + names.joined(separator: " + ")
        let symbol = historical ? "clock" : names.isEmpty ? (linked ? "link" : "questionmark.circle")
            : routes == [.direct] ? "arrow.up.right" : "point.3.connected.trianglepath.dotted"
        let source = historical ? L("上次观察到的路由，当前出口尚未确认") : display.source
        if let entry {
            let state = ProxyEvidence(policy: entry.policy, matched: linked, previous: display.oldPeers.contains(id),
                                      reachable: model.availability(entry, at: Date()))
            let tone: Color = switch state {
            case .connected: .grove
            case .pending: .orange
            case .unavailable: .red
            default: .secondary
            }
            HStack(spacing: 4) {
                Circle().fill(tone).frame(width: 6, height: 6)
                if names.isEmpty {
                    Text(L(state.rawValue)).foregroundStyle(tone)
                } else {
                    ViewThatFits(in: .horizontal) {
                        Text(L(state.rawValue) + " · " + summary).fixedSize()
                        Text(summary).lineLimit(1).minimumScaleFactor(0.8).truncationMode(.middle)
                    }.foregroundStyle(tone)
                }
            }.font(.caption.weight(.medium))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L(state.rawValue) + " " + summary)
                .help(L(state.rawValue) + L(" · 仅表示 TCP 首跳观测，不能证明实际出口。\n") + peer + source + "\n" + summary)
        } else {
            Label(summary, systemImage: symbol)
            .font(.caption.weight(.medium)).foregroundStyle(historical || (names.isEmpty && !linked) ? Color.secondary : Color.grove)
            .lineLimit(1).truncationMode(.middle)
            .help(peer + source + (names.isEmpty ? L("。暂无可归属的数据，不代表直连。") : "\n" + names.joined(separator: " + ")))
        }
    }
}

struct RouteSourceButton: View {
    @EnvironmentObject var model: Launcher
    @Environment(\.appRoutes) private var display
    @State private var editing = false
    @State private var port = ""
    @State private var secret = ""

    var body: some View {
        Button(L("路由来源"), systemImage: "arrow.triangle.branch") {
            port = String(model.routeController?.port ?? model.prefs.proxy.controllerPort)
            secret = ""
            editing = true
        }
        .buttonStyle(.borderless)
        .popover(isPresented: $editing) {
            VStack(alignment: .leading, spacing: 12) {
                Text(L("应用路由")).font(.headline)
                Text(model.routeController.map { L("独立控制端口 · {0}", $0.port) } ?? L("自动 · 跟随代理设置"))
                Text(display.source).font(.callout).foregroundStyle(.secondary)
                Divider()
                Text(L("单独指定数据源")).font(.headline)
                Text(L("只读本机 Clash 兼容接口 /connections，不改变应用启动代理。仅本次运行有效。"))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text("127.0.0.1")
                    TextField(L("控制端口"), text: $port).frame(width: 80)
                        .onChange(of: port) { _, _ in secret = "" }
                }
                SecureField(L("密钥（可选，仅向可信控制端口提供）"), text: $secret)
                HStack {
                    Button(L("恢复自动")) { model.useRouteController(nil); editing = false }
                    Spacer()
                    Button(L("应用设置")) {
                        guard let value = Int(port) else { return }
                        model.useRouteController(.init(port: value, secret: secret))
                        editing = false
                    }
                    .disabled(!(1...65535).contains(Int(port) ?? 0) || secret.rangeOfCharacter(from: .controlCharacters) != nil)
                    .buttonStyle(.borderedProminent)
                }
            }.padding(18).frame(width: 340)
                .onDisappear { secret = "" }
        }
    }
}
