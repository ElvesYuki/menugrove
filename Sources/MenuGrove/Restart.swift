import AppKit
import GroveCore

@MainActor
struct RestartRequest {
    let entry: Entry
    let application: NSRunningApplication
    let url: URL
    let target: Endpoint?
    let generation: UUID

    init?(_ entry: Entry, model: Launcher) {
        let instances = NSRunningApplication.runningApplications(withBundleIdentifier: entry.id).filter { !$0.isTerminated }
        guard !model.needsRecovery, model.storageError == nil, model.launchingID == nil,
              model.prefs.apps.contains(entry), instances.count == 1, let app = instances.first,
              app != NSRunningApplication.current, app.activationPolicy == .regular,
              let url = entry.url, url.resolvingSymlinksInPath() == app.bundleURL?.resolvingSymlinksInPath(),
              let binary = Bundle(url: url)?.executableURL,
              FileManager.default.isExecutableFile(atPath: binary.path) else { return nil }
        self.entry = entry
        application = app
        self.url = url
        generation = model.networkID
        target = model.prefs.target(for: entry, global: model.resolved)
    }

    func current(in model: Launcher) -> Bool {
        !model.needsRecovery && model.storageError == nil && generation == model.networkID &&
        model.prefs.apps.contains(entry) && entry.url == url &&
        (entry.policy == .standard || target == model.prefs.target(for: entry, global: model.resolved))
    }

    func quit(in model: Launcher) async -> Bool {
        guard current(in: model), !Task.isCancelled, !application.isTerminated,
              NSRunningApplication.runningApplications(withBundleIdentifier: entry.id)
                .filter({ !$0.isTerminated }) == [application],
              application.terminate() else { return false }
        for _ in 0..<150 {
            if application.isTerminated { return true }
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return false }
        }
        return application.isTerminated
    }
}

extension Launcher {
    func confirmRestart(_ entry: Entry) {
        guard let request = RestartRequest(entry, model: self) else {
            message = L("请确认应用只有一个运行实例、已保存配置且应用位置正确")
            return
        }
        let alert = NSAlert()
        alert.messageText = L("退出并重新打开 {0}？", entry.title)
        let address = entry.policy == .standard ? L("不注入代理") : request.target?.address ?? L("待检测")
        alert.informativeText = L("{0} · {1}\n请先保存工作。只请求正常退出，15 秒内未退出将停止重启。", entry.policy.label, address)
        if entry.policy == .automatic { alert.informativeText += L("\n代理不可用时将按原环境打开。") }
        alert.addButton(withTitle: L("取消")).keyEquivalent = "\r"
        alert.addButton(withTitle: L("重新启动")).hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        launch(entry, restart: request) {}
    }
}
