import UniformTypeIdentifiers
import AppKit
import GroveCore
import Combine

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

@MainActor
final class Launcher: ObservableObject {
    let monitor: MonitorState
    let network: NetworkCenter
    private let displayFile: URL
    @Published var displayError: String?
    @Published var shortcutError: String?
    var registerShortcut: ((PanelShortcut?) -> Bool)?
    @Published var options = PanelOptions() {
        didSet {
            guard options != oldValue else { return }
            if options.enabled != oldValue.enabled || options.shortcut != oldValue.shortcut { applyShortcut() }
            do {
                try FileManager.default.createDirectory(at: displayFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(options).write(to: displayFile, options: .atomic)
                displayError = nil
            } catch { displayError = L("个性化设置暂时无法保存。") }
        }
    }
    @Published var managerPage = ManagerPage.apps
    private(set) var previousTargets = [String: Endpoint]()
    private var knownTargets = [String: Endpoint]()
    @Published private var portFailures = [String: Date]()

    func notePort(_ available: Bool, for endpoint: Endpoint) {
        portFailures = portFailures.filter { $0.value > Date() }
        let address = endpoint.address
        guard !available else { portFailures[address] = nil; return }
        let until = Date().addingTimeInterval(30)
        portFailures[address] = until
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            if self?.portFailures[address] == until { self?.portFailures[address] = nil }
        }
    }

    func availability(_ app: Entry, at date: Date) -> Bool? {
        guard app.proxy != nil else { return resolved == nil ? nil : reachable }
        guard let target = prefs.target(for: app, global: nil) else { return nil }
        return (portFailures[target.address] ?? .distantPast) > date ? false : nil
    }

    private func updateTargets() {
        let ids = Set(prefs.apps.map(\.id))
        previousTargets = previousTargets.filter { ids.contains($0.key) }
        knownTargets = knownTargets.filter { ids.contains($0.key) }
        for app in prefs.apps {
            guard let target = prefs.target(for: app, global: resolved) else { continue }
            if let old = knownTargets[app.id], old.address != target.address { previousTargets[app.id] = old }
            knownTargets[app.id] = target
        }
    }

    @Published var prefs = Preferences() {
        didSet {
            if oldValue.proxy != prefs.proxy {
                if oldValue.proxy.controllerPort != prefs.proxy.controllerPort || prefs.proxy.source != .controller {
                    token = ""
                }
                let controllerChanged = oldValue.proxy.source == .controller || prefs.proxy.source == .controller
                invalidate(keepIndependent: !controllerChanged)
            }
            if oldValue.apps != prefs.apps || oldValue.presets != prefs.presets {
                let entries = Dictionary(uniqueKeysWithValues: prefs.apps.map { ($0.id, $0) })
                let removed = oldValue.apps.filter { old in
                    guard let new = entries[old.id] else { return true }
                    return old.path != new.path || old.proxy != new.proxy ||
                        oldValue.target(for: old, global: nil) != prefs.target(for: new, global: nil)
                }
                if !removed.isEmpty {
                    if removed.contains(where: { $0.id == network.selectedID }) { network.cancel() }
                    routeGeneration = UUID()
                    for app in removed { lastRoutes.removeValue(forKey: app.id) }
                }
            }
            updateTargets()
            if !loading { save() }
            if !needsRecovery && oldValue.apps.map(\.id) != prefs.apps.map(\.id) {
                retainHistory()
                retainPins()
            }
        }
    }
    @Published var reachable: Bool? {
        didSet {
            if oldValue != reachable { globalProbeChanged() }
        }
    }

    private func globalProbeChanged() {
        let independent = prefs.apps.contains { $0.id == network.selectedID && $0.proxy != nil }
        network.cancel(keepManual: independent)
    }

    @Published var resolved: Endpoint? {
        didSet {
            if oldValue != resolved { updateTargets(); globalProbeChanged() }
            if let resolved, resolved != lastEndpoint {
                clearRoutes(keepIndependent: true)
                lastEndpoint = resolved
            }
        }
    }
    @Published var detail = ""
    @Published private(set) var token = ""
    @Published private(set) var confirmed = false
    @Published private(set) var diagnostic = ""
    @Published private(set) var diagnosing = false
    @Published var offline = false
    @Published private(set) var measurement: HTTPSMeasurement?
    private var listener = ListenerState()
    private var lastProbe: ContinuousClock.Instant?
    private let probes = ProbeCoordinator()
    private(set) var routeGeneration = UUID()
    private var lastEndpoint: Endpoint?
    @Published private(set) var lastRoutes = AppRoutes()

    private func clearRoutes(keepIndependent: Bool = false) {
        routeGeneration = UUID()
        guard !lastRoutes.isEmpty else { return }
        if keepIndependent {
            let ids = Set(prefs.apps.filter { $0.proxy != nil }.map(\.id))
            lastRoutes = lastRoutes.filter { ids.contains($0.key) }
        } else {
            lastRoutes = [:]
        }
    }

    // Only positive observations can replace the last known routes for an app.
    func rememberRoutes(_ values: AppRoutes, generation: UUID) {
        guard generation == routeGeneration, !needsRecovery, !values.isEmpty else { return }
        let updates = values.filter { id, routes in
            !routes.isEmpty && lastRoutes[id] != routes && prefs.apps.contains { $0.id == id }
        }
        if !updates.isEmpty {
            network.routes(updates, previous: lastRoutes)
            lastRoutes.merge(updates) { _, latest in latest }
        }
    }

    struct RouteController {
        let port: Int
        let secret: String
    }
    @Published private(set) var routeController: RouteController?

    func useRouteController(_ controller: RouteController?) {
        guard !needsRecovery else { return }
        clearRoutes()
        routeController = controller
    }

    private var observations = Set<AnyCancellable>()
    private var diagnosticTask: Task<Void, Never>?
    private var latestRequest = UUID()
    @Published var message = ""
    @Published var launchingID: String?
    @Published var inspector: AppInspection?
    var networkID: UUID { probes.generation }
    @Published private(set) var storageError: String?
    @Published private(set) var needsRecovery = false
    private var loading = false
    let store: PreferenceStore
    var hasBackup: Bool { store.hasBackup }

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "MenuGrove")) {
        displayFile = directory.appending(path: "panel-options.json")
        monitor = MonitorState(directory: directory)
        network = NetworkCenter(directory: directory)
        if FileManager.default.fileExists(atPath: displayFile.path) {
            do {
                let value = try JSONDecoder().decode(PanelOptions.self, from: Data(contentsOf: displayFile))
                guard PanelHotKey.letters.contains(value.shortcut.letter) else { throw CocoaError(.fileReadCorruptFile) }
                _options = Published(initialValue: value)
            } catch { displayError = L("个性化设置无法读取，暂用默认设置。修改后会重新保存。") }
        }
        store = PreferenceStore(directory: directory)
        do {
            if let saved = try store.load() {
                // Initialize the wrapper directly so opening the app never rotates the backup.
                _prefs = Published(initialValue: saved)
                do { try store.ensureBackup() }
                catch { storageError = L("无法创建配置备份：{0}", error.localizedDescription) }
            } else {
                let url = URL(fileURLWithPath: "/Applications/ChatGPT.app")
                if FileManager.default.fileExists(atPath: url.path) { add(url) }
            }
        } catch {
            needsRecovery = true
            invalidate()
            storageError = L("配置读取失败，已暂停编辑。恢复前会保留原文件。")
        }
        updateTargets()
        if !needsRecovery {
            retainHistory()
            retainPins()
        }
        let workspace = NSWorkspace.shared
        for event in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspace.notificationCenter.publisher(for: event)
                .receive(on: RunLoop.main)
                .sink { [weak self] notification in
                    guard let self else { return }
                    if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                       let id = app.bundleIdentifier, prefs.apps.contains(where: { $0.id == id }) {
                        monitor.processChanged(id)
                        Icon.invalidate()
                        objectWillChange.send()
                    } else if (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == "com.follow.clash" {
                        objectWillChange.send()
                    }
                }
                .store(in: &observations)
        }
    }

    private func retainHistory() {
        let ids = Set(prefs.apps.map(\.id))
        monitor.retain(ids)
        network.retain(ids)
    }

    private func invalidate(keepIndependent: Bool = false) {
        network.pause()
        if needsRecovery { routeController = nil; inspector = nil }
        clearRoutes(keepIndependent: keepIndependent && !needsRecovery)
        lastEndpoint = nil
        resetNetwork()
    }

    private func resetDiagnostic() {
        guard diagnosticTask != nil else { return }
        diagnosticTask?.cancel()
        diagnosticTask = nil
        diagnostic = ""
        diagnosing = false
        measurement = nil
    }

    func resetNetwork() {
        portFailures.removeAll()
        network.cancel()
        probes.invalidate()
        listener = ListenerState()
        lastProbe = nil
        resetDiagnostic()
        resolved = nil
        reachable = nil
        confirmed = false
        detail = needsRecovery ? L("请先恢复配置") : ""
    }

    func apply(_ settings: ProxySettings, secret: String) {
        guard !needsRecovery else { return }
        if prefs.proxy != settings { prefs.proxy = settings }
        if needsRecovery { return }
        let value = settings.source == .controller ? secret : ""
        if value != token { token = value; invalidate() }
    }

    func save() {
        guard !needsRecovery else { return }
        do {
            try store.save(prefs)
            storageError = nil
        } catch {
            do {
                _ = try store.load()
                storageError = L("更改尚未保存：{0}", error.localizedDescription)
            } catch {
                needsRecovery = true
                token = ""
                invalidate()
                storageError = L("配置已无法读取，已暂停编辑。恢复会替换未保存的更改，并保留原文件。")
            }
        }
    }

    func replaceConfiguration(_ next: Preferences, expected: Preferences) throws {
        guard !needsRecovery, launchingID == nil, prefs == expected,
              !next.apps.contains(where: { $0.id == Bundle.main.bundleIdentifier }) else { throw ConfigurationError.stale }
        try store.replace(next, expected: expected)
        token = ""
        routeController = nil
        invalidate()
        loading = true
        prefs = next
        loading = false
        storageError = nil
        message = L("配置已恢复，运行中的应用未重启。")
        if next.proxy.source == .controller { message += L(" 如需密钥请重新填写。") }
        Task { await refresh() }
    }

    func recover(fromBackup: Bool) {
        guard needsRecovery else { return }
        token = ""
        invalidate()
        do {
            let restored = try store.recover(fromBackup: fromBackup)
            loading = true
            prefs = restored
            loading = false
            needsRecovery = false
            retainHistory()
            retainPins()
            storageError = nil
            message = fromBackup ? L("已恢复备份") : L("已恢复默认配置")
            if restored.proxy.source == .controller { message += L("，如需密钥请重新填写") }
            Task { await refresh() }
        } catch {
            storageError = L("恢复失败，已暂停编辑：{0}", error.localizedDescription)
        }
    }

    func add(_ url: URL) {
        guard !needsRecovery else { return }
        guard url.pathExtension == "app", let app = Bundle(url: url),
              let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier,
              app.executableURL != nil else { message = L("请选择其他有效的 Mac 应用"); return }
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

    func refresh(fresh: Bool = true) async {
        _ = await probe(fresh: fresh)
    }

    private func probe(fresh: Bool) async -> Endpoint? {
        guard !needsRecovery else { return nil }
        let request = UUID()
        latestRequest = request
        let settings = prefs.proxy
        let secret = token
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        guard let value = await probes.result(fresh: fresh, run: {
            await ProbeResult.run(settings: settings, token: secret, running: running)
        }), !needsRecovery else { return nil }
        if request == latestRequest {
            lastProbe = .now
            if value.endpoint != nil { _ = listener.record(value.reachable) }
            if value.endpoint != resolved || !value.reachable { resetDiagnostic() }
            if resolved != value.endpoint { resolved = value.endpoint }
            if detail != value.source { detail = value.source }
            if confirmed != value.confirmed { confirmed = value.confirmed }
            if reachable != value.reachable { reachable = value.reachable }
            network.observe(value.reachable)
        }
        return value.reachable ? value.endpoint : nil
    }

    func diagnose(
        using measure: @escaping @Sendable (Endpoint) async throws -> HTTPSMeasurement = {
            try await ProxyService.diagnose($0)
        }
    ) {
        guard !needsRecovery, !diagnosing, reachable == true, let endpoint = resolved else { return }
        resetDiagnostic()
        diagnosing = true
        diagnostic = L("正在通过代理连接 chatgpt.com…")
        diagnosticTask = Task { [weak self] in
            let result = try? await measure(endpoint)
            guard !Task.isCancelled, let self else { return }
            guard self.resolved == endpoint, self.reachable == true else { self.resetDiagnostic(); return }
            self.diagnosing = false
            self.measurement = result
            self.network.record(result)
            if let result {
                self.diagnostic = "chatgpt.com · \(result.milliseconds) ms · HTTP \(result.status)"
            } else {
                self.diagnostic = L("chatgpt.com 测速失败，请检查代理协议、分流和网络")
            }
            self.expireDiagnostic()
        }
    }

    private func expireDiagnostic() {
        diagnosticTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            self?.resetDiagnostic()
        }
    }

    // Fast path checks only the last local listener. Rediscover on a change,
    // or every 30 seconds for remote hosts, unknown endpoints and API updates.
    func checkHealth() async {
        guard !needsRecovery else { return }
        if let lastProbe, lastProbe.duration(to: .now) < .seconds(30) {
            guard let target = resolved ?? lastEndpoint, target.host == "127.0.0.1" else { return }
            let generation = probes.generation
            let available = await checkPort(target)
            guard generation == probes.generation, self.lastProbe == lastProbe,
                  listener.record(available), available != reachable else { return }
        }
        await refresh()
    }

    func checkedEndpoint(for entry: Entry) async -> Endpoint? {
        guard !needsRecovery, entry.policy != .standard else { return nil }
        if entry.proxy == nil { return await probe(fresh: true) }
        guard let target = prefs.target(for: entry, global: nil), target.valid,
              await checkPort(target) else { return nil }
        return target
    }

    func launch(_ entry: Entry, restart: RestartRequest? = nil, onSuccess: @escaping @MainActor () -> Void) {
        guard !needsRecovery, launchingID == nil, prefs.apps.contains(entry) else { return }
        guard entry.proxy == nil || prefs.target(for: entry, global: nil)?.valid == true else {
            message = L("应用代理配置无效，请先检查预设")
            return
        }
        message = ""
        func activate(_ app: NSRunningApplication) {
            if app.isActive || app.activate(options: []) { onSuccess() }
            else { message = L("无法切换到 {0}，请重试", entry.title) }
        }
        if restart == nil, let app = entry.running { activate(app); return }
        guard let url = entry.url else { message = L("应用已移动，请重新添加"); return }
        let generation = probes.generation
        launchingID = entry.id
        let settings = prefs.proxy
        let fixed = prefs.target(for: entry, global: nil)
        let secret = token
        Task {
            defer { launchingID = nil }
            guard !needsRecovery, generation == probes.generation else {
                message = L("网络或配置已变化，请重新打开应用")
                return
            }
            if let restart {
                guard restart.entry == entry, restart.current(in: self) else {
                    message = L("配置或网络已变化，已取消重启")
                    return
                }
                let preflight = await checkedEndpoint(for: entry)
                if entry.policy == .required && preflight == nil {
                    message = L("必需的代理不可用，未退出应用")
                    return
                }
                guard await restart.quit(in: self) else {
                    message = L("退出被取消、超时或配置变化，已停止重启")
                    return
                }
                guard restart.current(in: self), entry.running == nil else {
                    message = L("应用状态或配置已变化，已停止重启")
                    return
                }
            }
            let endpoint = await checkedEndpoint(for: entry)
            guard !needsRecovery, generation == probes.generation else {
                message = L("网络或配置已变化，请重新打开应用")
                return
            }
            guard prefs.proxy == settings, token == secret,
                  prefs.apps.contains(entry), prefs.target(for: entry, global: nil) == fixed, entry.url == url else {
                message = L("配置已变化，请重新启动")
                return
            }
            if let restart, !restart.current(in: self) {
                message = L("代理地址发生变化，已停止重启，请确认后重新打开")
                return
            }
            if let app = entry.running {
                if restart == nil { activate(app) }
                else { message = L("应用已自行重开，请检查代理连接") }
                return
            }
            guard let env = (endpoint ?? settings.manual).environment(for: entry.policy, reachable: endpoint != nil) else {
                message = L("代理不可用，已阻止启动 {0}", entry.title)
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
