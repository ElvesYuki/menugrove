import AppKit
import GroveCore

// Cache extracted ports only. A manual import always reads the selected file.
actor ListenerFiles {
    static let shared = ListenerFiles()
    private struct Cached {
        let date: Date
        let size: Int
        let inode: UInt64
        let endpoint: Endpoint
    }
    private var cache = [URL: Cached]()

    func read(_ url: URL, reuse: Bool = false) -> Endpoint? {
        let limit = 8 * 1024 * 1024
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              attrs[.type] as? FileAttributeType == .typeRegular,
              let size = attrs[.size] as? Int, size <= limit,
              let inode = attrs[.systemFileNumber] as? UInt64,
              let date = attrs[.modificationDate] as? Date else { return nil }
        if reuse, let item = cache[url], item.date == date, item.size == size, item.inode == inode {
            return item.endpoint
        }
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        guard let data = try? file.read(upToCount: limit + 1), data.count == size,
              let endpoint = ListenerConfig.importedEndpoint(data) else { return nil }
        if reuse { cache[url] = Cached(date: date, size: size, inode: inode, endpoint: endpoint) }
        return endpoint
    }

    func clients(running: Set<String>, directory: URL) -> [(String, Endpoint)] {
        ProxyDiscovery.candidates(running: running) { path in
            read(directory.appending(path: path), reuse: true)
        }
    }
}

struct ProbeResult: Sendable {
    let endpoint: Endpoint?
    let source: String
    let reachable: Bool
    let confirmed: Bool

    static func run(settings: ProxySettings, token: String, running: Set<String>) async -> Self {
        if Task.isCancelled { return Self(endpoint: nil, source: "", reachable: false, confirmed: false) }
        var api: ListenerConfig?
        var source = settings.source.label
        if settings.source == .controller {
            do {
                api = try await ProxyService.controller(port: settings.controllerPort, token: token)
                if let mode = api?.mode { source += " · " + mode.prefix(32) }
                if api?.endpoint == nil { source = L("API 未返回可用的代理端口") }
            } catch { source = L("无法读取 API，请检查端口和密钥") }
        }
        let system = settings.source == .system || settings.source == .automatic ? ProxyService.system() : nil
        if settings.source == .automatic, system == nil {
            let clients = await ProxyService.clients(running: running)
            let match = await ProxyDiscovery.select(settings: settings, clients: clients,
                reachable: { endpoint in
                    guard !Task.isCancelled, await checkPort(endpoint) else { return false }
                    if endpoint.host != "127.0.0.1" { return true }
                    return await ProxyService.confirmed(endpoint)
                }, scan: ProxyService.commonProxy)
            return Self(endpoint: match.endpoint, source: match.source, reachable: match.endpoint != nil,
                        confirmed: match.endpoint?.host == "127.0.0.1")
        }
        if settings.source == .automatic { source = L("系统代理") }
        guard let endpoint = settings.resolve(system: system, api: api?.endpoint) else {
            if settings.source == .system { source = L("未发现已启用的静态系统代理") }
            return Self(endpoint: nil, source: source, reachable: false, confirmed: false)
        }
        let reachable = await checkPort(endpoint)
        let confirmed = reachable && !Task.isCancelled ? await ProxyService.confirmed(endpoint) : false
        return Self(endpoint: endpoint, source: source, reachable: reachable, confirmed: confirmed)
    }
}

// A generation changes on settings edits or recovery. Never reuse a completed
// UI probe for a launch, or publish stale work after the generation changes.
@MainActor
final class ProbeCoordinator {
    private var active: Task<ProbeResult, Never>?
    private var cached: (time: TimeInterval, value: ProbeResult)?
    private(set) var generation = UUID()

    func invalidate() {
        generation = UUID()
        active?.cancel()
        active = nil
        cached = nil
    }

    func result(fresh: Bool, run: @escaping @Sendable () async -> ProbeResult) async -> ProbeResult? {
        let id = generation
        if let active {
            let value = await active.value
            return generation == id ? value : nil
        }
        if !fresh, let cached, ProcessInfo.processInfo.systemUptime - cached.time < 3 { return cached.value }
        let task = Task { await run() }
        active = task
        let result = await task.value
        guard generation == id else { return nil }
        active = nil
        cached = (ProcessInfo.processInfo.systemUptime, result)
        return result
    }
}
