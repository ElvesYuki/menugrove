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

final class CompletionGate: @unchecked Sendable {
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
    @Published var prefs = Preferences() { didSet { if !loading { save() } } }
    @Published var reachable: Bool?
    @Published var resolved: Endpoint?
    @Published var detail = ""
    @Published var token = ""
    private var probeID = UUID()
    @Published var message = ""
    @Published var launchingID: String?
    @Published private(set) var storageError: String?
    @Published private(set) var needsRecovery = false
    private var loading = false
    private let store: PreferenceStore
    var hasBackup: Bool { store.hasBackup }

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "MenuGrove")) {
        store = PreferenceStore(directory: directory)
        do {
            if let saved = try store.load() {
                // Initialize the wrapper directly so opening the app never rotates the backup.
                _prefs = Published(initialValue: saved)
                do { try store.ensureBackup() }
                catch { storageError = "无法创建配置备份：\(error.localizedDescription)" }
            } else {
                let url = URL(fileURLWithPath: "/Applications/ChatGPT.app")
                if FileManager.default.fileExists(atPath: url.path) { add(url) }
            }
        } catch {
            needsRecovery = true
            storageError = "配置读取失败，已暂停编辑。恢复前会保留原文件。"
        }
    }

    func save() {
        guard !needsRecovery else { return }
        do {
            try store.save(prefs)
            storageError = nil
        } catch {
            do {
                _ = try store.load()
                storageError = "更改尚未保存：\(error.localizedDescription)"
            } catch {
                needsRecovery = true
                storageError = "配置已无法读取，已暂停编辑。恢复会替换未保存的更改，并保留原文件。"
            }
        }
    }

    func recover(fromBackup: Bool) {
        guard needsRecovery else { return }
        do {
            let restored = try store.recover(fromBackup: fromBackup)
            loading = true
            prefs = restored
            loading = false
            needsRecovery = false
            storageError = nil
            message = fromBackup ? "已恢复备份" : "已恢复默认配置"
            Task { await refresh() }
        } catch {
            storageError = "恢复失败，已暂停编辑：\(error.localizedDescription)"
        }
    }

    func add(_ url: URL) {
        guard !needsRecovery else { return }
        guard url.pathExtension == "app", let app = Bundle(url: url),
              let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier,
              app.executableURL != nil else { message = "请选择其他有效的 Mac 应用"; return }
        prefs.add(Entry(id: id, path: url.path))
    }

    func choose() {
        guard !needsRecovery else { return }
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
        let endpoint: Endpoint?
        let ok: Bool
        if settings.source == .automatic, system == nil {
            let result = await discover(settings)
            endpoint = result.endpoint
            description = result.source
            ok = endpoint != nil
        } else {
            if settings.source == .automatic { description = "系统代理" }
            endpoint = settings.resolve(system: system, api: api?.endpoint)
            if let endpoint {
                ok = await checkPort(endpoint)
            } else {
                ok = false
                if settings.source == .system { description = "未发现已启用的静态系统代理" }
                if api != nil { description = "API 未返回可用的代理端口" }
            }
        }
        guard prefs.proxy == settings, token == secret else { return nil }
        if id == probeID {
            resolved = endpoint
            detail = description
            reachable = ok
        }
        return ok ? endpoint : nil
    }

    private func discover(_ settings: ProxySettings) async -> (endpoint: Endpoint?, source: String) {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let clients = await ProxyService.clients(running: running)
        return await ProxyDiscovery.select(settings: settings, clients: clients,
                                           reachable: checkPort, scan: ProxyService.commonProxy)
    }

    func monitor() async {
        while !Task.isCancelled {
            await refresh()
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
        }
    }

    func launch(_ entry: Entry, onSuccess: @escaping @MainActor () -> Void) {
        guard launchingID == nil else { return }
        message = ""
        func activate(_ app: NSRunningApplication) {
            if app.isActive || app.activate(options: []) { onSuccess() }
            else { message = "无法切换到 \(entry.title)，请重试" }
        }
        if let app = entry.running { activate(app); return }
        guard let url = entry.url else { message = "应用已移动，请重新添加"; return }
        launchingID = entry.id
        let settings = prefs.proxy
        let secret = token
        Task {
            defer { launchingID = nil }
            let endpoint = entry.policy == .standard ? nil : await probe()
            guard prefs.proxy == settings, token == secret,
                  prefs.apps.contains(where: { $0.id == entry.id && $0.path == entry.path && $0.policy == entry.policy }) else {
                message = "配置已变化，请重新启动"
                return
            }
            if let app = entry.running { activate(app); return }
            guard let env = (endpoint ?? settings.manual).environment(for: entry.policy, reachable: endpoint != nil) else {
                message = "代理不可用，已阻止启动 \(entry.title)"
                return
            }
            let config = NSWorkspace.OpenConfiguration()
            if !env.isEmpty { config.environment = env }
            do {
                _ = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
                onSuccess()
            } catch { message = error.localizedDescription }
        }
    }
}
