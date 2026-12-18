import UniformTypeIdentifiers
import AppKit
import GroveCore
import Network

extension Entry {
    var url: URL? {
        let saved = URL(fileURLWithPath: path)
        if Bundle(url: saved)?.bundleIdentifier == id { return saved }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
    }
    var title: String { (url ?? URL(fileURLWithPath: path)).deletingPathExtension().lastPathComponent }
    var running: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: id).first { !$0.isTerminated }
    }
}

private final class CompletionGate: @unchecked Sendable {
    private let lock = NSLock()
    private var finished = false
    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return false }
        finished = true
        return true
    }
}

// Complete exactly once, including when a listener never responds.
func checkPort(_ endpoint: Endpoint) async -> Bool {
    guard let value = UInt16(exactly: endpoint.port), value > 0,
          let number = NWEndpoint.Port(rawValue: value) else { return false }
    return await withCheckedContinuation { continuation in
        let connection = NWConnection(host: NWEndpoint.Host(endpoint.host), port: number, using: .tcp)
        let queue = DispatchQueue(label: "MenuGrove.probe")
        let gate = CompletionGate()
        @Sendable func finish(_ success: Bool) {
            guard gate.claim() else { return }
            connection.stateUpdateHandler = nil
            connection.cancel()
            continuation.resume(returning: success)
        }
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready: finish(true)
            case .failed, .cancelled: finish(false)
            default: break
            }
        }
        queue.asyncAfter(deadline: .now() + 1.2) { finish(false) }
        connection.start(queue: queue)
    }
}

@MainActor
final class Launcher: ObservableObject {
    @Published var prefs = Preferences() { didSet { save() } }
    @Published var reachable: Bool?
    @Published var resolved: Endpoint?
    @Published var detail = ""
    @Published var token = ""
    private var probeID = UUID()
    @Published var message = ""
    @Published var launchingID: String?
    private var writable = true
    private let file = URL.applicationSupportDirectory.appending(path: "MenuGrove/preferences.json")

    init() {
        if FileManager.default.fileExists(atPath: file.path) {
            do { prefs = try JSONDecoder().decode(Preferences.self, from: Data(contentsOf: file)) }
            catch { writable = false; message = "配置读取失败，已暂停保存以保护原文件" }
        } else {
            let url = URL(fileURLWithPath: "/Applications/ChatGPT.app")
            if FileManager.default.fileExists(atPath: url.path) { add(url) }
        }
    }

    private func save() {
        guard writable else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(prefs).write(to: file, options: .atomic)
        } catch { message = "保存失败：\(error.localizedDescription)" }
    }

    func add(_ url: URL) {
        guard url.pathExtension == "app", let app = Bundle(url: url),
              let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier,
              app.executableURL != nil else { message = "请选择其他有效的 Mac 应用"; return }
        prefs.add(Entry(id: id, path: url.path))
    }

    func choose() {
        NSApp.activate(ignoringOtherApps: true)
        let picker = NSOpenPanel()
        picker.directoryURL = URL(fileURLWithPath: "/Applications")
        picker.allowedContentTypes = [.applicationBundle]
        picker.allowsMultipleSelection = true
        if picker.runModal() == .OK { picker.urls.forEach(add) }
    }

    func refresh() async {
        _ = await probe()
    }

    private func probe() async -> Endpoint? {
        let id = UUID()
        probeID = id
        let settings = prefs.proxy
        let secret = token
        reachable = nil
        resolved = nil
        detail = "正在读取配置…"
        var api: ListenerConfig?
        var description = settings.source.label
        if settings.source == .controller {
            do {
                api = try await ProxyService.controller(port: settings.controllerPort, token: secret)
                if let mode = api?.mode { description += " · " + String(mode.prefix(32)) }
            } catch { description = "无法读取 API，请检查端口和密钥" }
        }
        let system = settings.source == .system || settings.source == .automatic ? ProxyService.system() : nil
        if settings.source == .automatic { description = system == nil ? "备用地址" : "系统代理" }
        let endpoint = settings.resolve(system: system, api: api?.endpoint)
        if endpoint == nil {
            if settings.source == .system { description = "未发现已启用的静态系统代理" }
            if api != nil { description = "API 未返回可用的代理端口" }
        }
        var ok = false
        if let endpoint { ok = await checkPort(endpoint) }
        guard prefs.proxy == settings, token == secret else { return nil }
        if id == probeID {
            resolved = endpoint
            detail = description
            reachable = ok
        }
        return ok ? endpoint : nil
    }

    func monitor() async {
        while !Task.isCancelled {
            await refresh()
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
        }
    }

    func launch(_ entry: Entry) {
        guard launchingID == nil else { return }
        if let app = entry.running {
            app.activate(options: [])
            message = "已切换到 \(entry.title)，新策略需退出应用后再启动"
            return
        }
        guard let url = entry.url else { message = "应用已移动，请重新添加"; return }
        launchingID = entry.id
        let settings = prefs.proxy
        let secret = token
        Task {
            defer { launchingID = nil }
            let endpoint = entry.policy == .standard ? nil : await probe()
            guard prefs.proxy == settings, token == secret,
                  prefs.apps.first(where: { $0.id == entry.id })?.policy == entry.policy else {
                message = "配置已变化，请重新启动"
                return
            }
            guard let env = (endpoint ?? settings.manual).environment(for: entry.policy, reachable: endpoint != nil) else {
                message = "代理不可用，已阻止启动 \(entry.title)"
                return
            }
            let config = NSWorkspace.OpenConfiguration()
            if !env.isEmpty { config.environment = env }
            do {
                _ = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
                message = entry.title + (env.isEmpty ? " · 默认启动" : " · 已传入代理设置")
            } catch { message = error.localizedDescription }
        }
    }
}
