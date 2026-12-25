import Foundation
import GroveCore
import Observation
import UserNotifications

struct DiagnosticResult: Equatable {
    let check: DiagnosticCheck
    let sample: HTTPSMeasurement?
    var text: String {
        guard let sample else { return L("未收到有效响应") }
        let code = sample.status
        let label = check == .socket ? "Pong" : L("状态码 {0}", code) + (code >= 400 ? L(" · 请求被拒或失败") : "")
        return "\(label) · \(sample.milliseconds) ms"
    }
}

@MainActor @Observable
final class NetworkCenter {
    private(set) var journal: NetworkJournal
    private(set) var outage = OutageTracker()
    private(set) var results = [DiagnosticResult]()
    private(set) var checkedAt: Date?
    private(set) var running = false
    private(set) var requesting = false
    private(set) var permissionError = false
    private(set) var saveFailed = false
    private(set) var asleep = false
    private(set) var note = ""
    var selectedID: String? { didSet { if oldValue != selectedID { cancelManual() } } }
    var pathLabel = L("等待检测")

    private let file: URL
    private var work: Task<Void, Never>?
    private var scheduled: Task<Void, Never>?
    private var serial = UUID()
    private var due: Date
    private var grace = Date.distantPast
    private var lastSlow = Date.distantPast
    private var lastPrune = Date.distantPast
    private var priorPath: Bool?

    init(directory: URL) {
        file = directory.appending(path: "network-health.json")
        let now = Date()
        var value = NetworkJournal()
        if FileManager.default.fileExists(atPath: file.path) {
            do {
                value = try JSONDecoder().decode(NetworkJournal.self, from: Data(contentsOf: file))
            } catch { saveFailed = true }
        }
        due = now.addingTimeInterval(Double(value.frequency.rawValue * 60))
        journal = value
        prune(now)
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(journal).write(to: file, options: .atomic)
            saveFailed = false
        } catch { saveFailed = true }
    }

    private func prune(_ now: Date) {
        lastPrune = now
        let before = journal
        journal.prune(at: now)
        if before != journal { save() }
    }

    func configure(_ update: (inout NetworkJournal) -> Void) {
        let old = journal
        update(&journal)
        if old.frequency != journal.frequency {
            scheduled?.cancel()
            scheduled = nil
            due = Date().addingTimeInterval(Double(journal.frequency.rawValue * 60))
        }
        if old.trackRoutes != journal.trackRoutes { journal.prune(at: Date()) }
        save()
    }

    func setAlerts(_ enabled: Bool, authorize: @escaping () async throws -> Bool = {
        guard Bundle.main.bundleURL.pathExtension == "app", Bundle.main.bundleIdentifier != nil else { return false }
        return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
    }) async {
        guard !requesting else { return }
        requesting = true
        defer { requesting = false }
        var granted = false
        if enabled { granted = (try? await authorize()) == true }
        permissionError = enabled && !granted
        configure { $0.alerts = granted }
    }

    private func notify(_ event: HealthEventKind) {
        guard journal.alerts, Bundle.main.bundleURL.pathExtension == "app", Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = "MenuGrove"
        content.body = event.title
        let request = UNNotificationRequest(identifier: "MenuGrove.\(event.rawValue)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { [weak self] error in
            if error != nil { Task { @MainActor in self?.permissionError = true } }
        }
    }

    func clear() {
        cancel()
        journal.clear()
        outage = OutageTracker()
        save()
    }

    func retain(_ ids: Set<String>) {
        if let selectedID, !ids.contains(selectedID) { self.selectedID = nil }
        let count = journal.events.count
        journal.retain(ids)
        if count != journal.events.count { save() }
    }

    func routes(_ updates: AppRoutes, previous: AppRoutes) {
        guard journal.trackRoutes, !asleep else { return }
        var changed = false
        for (id, current) in updates {
            guard let old = previous[id], !old.isEmpty, !current.isEmpty, old != current else { continue }
            let kind: HealthEventKind = current == [.direct] ? .direct : old == [.direct] && !current.contains(.direct) ? .node : .route
            journal.log(kind, at: Date(), app: id)
            changed = true
        }
        if changed { save() }
    }

    func path(offline: Bool, label: String) {
        pathLabel = label
        defer { priorPath = offline }
        guard !asleep else { return }
        if let priorPath {
            journal.log(priorPath == offline ? .path : offline ? .offline : .online, at: Date())
        } else if offline { journal.log(.offline, at: Date()) }
        else { return }
        save()
    }

    func pause(sleep: Bool = false) {
        cancel()
        let now = Date()
        let changed = outage.start != nil
        outage.pause(at: now, journal: &journal)
        if sleep {
            asleep = true
            journal.log(.sleep, at: now)
        }
        if changed || sleep { save() }
    }

    func wake(at now: Date = Date()) {
        asleep = false
        grace = now.addingTimeInterval(20)
        journal.log(.wake, at: now)
        save()
    }

    func observe(_ available: Bool, now: Date = Date()) {
        guard !asleep, now >= grace else { return }
        let start = outage.start
        if let event = outage.update(available: available, at: now, journal: &journal) { notify(event) }
        if start != outage.start { save() }
    }

    func record(_ measurement: HTTPSMeasurement?, at now: Date = Date()) {
        let change = journal.sample(at: now, status: measurement?.status, milliseconds: measurement?.milliseconds)
        if change == .slow, journal.notifySlow, journal.alerts, now.timeIntervalSince(lastSlow) >= 900 {
            lastSlow = now
            notify(.slow)
        }
        save()
    }

    func tick(_ model: Launcher, now: Date = Date(),
              measure: @escaping @Sendable (Endpoint) async -> HTTPSMeasurement? = { await DiagnosticCheck.https.measure($0) }) {
        if abs(now.timeIntervalSince(lastPrune)) >= 60 { prune(now) }
        guard !asleep, !model.needsRecovery, now >= grace else { return }
        if let available = model.reachable { observe(available, now: now) }
        guard journal.frequency != .manual, now >= due, !running, !model.diagnosing, scheduled == nil,
              !model.offline, model.reachable == true, let endpoint = model.resolved, endpoint.valid else { return }
        due = now.addingTimeInterval(Double(journal.frequency.rawValue * 60))
        scheduled = Task { [weak self, weak model] in
            guard !Task.isCancelled else { return }
            let sample = await measure(endpoint)
            guard !Task.isCancelled, let self else { return }
            self.scheduled = nil
            guard let model, !model.offline, !model.needsRecovery, model.resolved == endpoint, model.reachable == true else { return }
            self.record(sample)
        }
    }

    func cancel(keepManual: Bool = false) {
        scheduled?.cancel()
        scheduled = nil
        if !keepManual { cancelManual() }
    }

    private(set) var exitResult: ExitInfo?
    private(set) var exitDate: Date?
    private(set) var querying = false
    private var lookup: Task<Void, Never>?

    func clearExit() {
        lookup?.cancel()
        lookup = nil
        querying = false
        exitResult = nil
        exitDate = nil
    }

    func queryExit(_ model: Launcher, fetch: @escaping @Sendable (Endpoint) async throws -> ExitInfo = {
        try await ProxyService.exitInfo($0)
    }) {
        clearExit()
        guard !model.offline, !asleep, !model.needsRecovery, let endpoint = target(model), endpoint.valid else { return }
        querying = true
        lookup = Task { [weak self, weak model] in
            guard !Task.isCancelled else { return }
            let result = try? await fetch(endpoint)
            guard !Task.isCancelled, let self else { return }
            self.querying = false
            self.lookup = nil
            guard let model, !model.offline, !model.needsRecovery, !self.asleep, self.target(model) == endpoint else { return }
            self.exitResult = result
            self.exitDate = Date()
        }
    }

    func cancelManual() {
        clearExit()
        serial = UUID()
        work?.cancel()
        work = nil
        running = false
        results = []
        checkedAt = nil
        note = ""
    }

    func advice(_ model: Launcher) -> String {
        if model.offline { return L("系统网络路径不可用，请先检查 Wi-Fi 或网线。") }
        if selectedID == nil && model.reachable == false { return L("请确认代理客户端正在运行，并核对监听端口。") }
        if results.isEmpty { return L("遇到重连时，可先运行独立诊断，再到「事件」对照异常时间。") }
        if results.allSatisfy({ $0.sample == nil }) { return L("三项测试均未收到有效响应，请检查代理协议及上游网络。") }
        if results.contains(where: { $0.check == .socket && $0.sample == nil }) {
            return L("未收到 Pong，请核对测试站点可用性、WebSocket 支持和分流规则。")
        }
        if results.contains(where: { $0.sample == nil }) { return L("部分目标未响应，请检查对应站点和分流规则。") }
        if results.contains(where: { ($0.sample?.status ?? 0) >= 400 }) { return L("目标返回错误状态码。请区分站点拒绝与代理连接失败。") }
        return L("三个测试目标均有响应。若应用仍在重连，请对照实际连接与事件时间线。")
    }

    func target(_ model: Launcher) -> Endpoint? {
        guard let selectedID else { return model.resolved }
        guard let entry = model.prefs.apps.first(where: { $0.id == selectedID }) else { return nil }
        return model.prefs.target(for: entry, global: model.resolved)
    }

    func run(_ model: Launcher, measure: @escaping @Sendable (DiagnosticCheck, Endpoint) async -> HTTPSMeasurement? = {
        await $0.measure($1)
    }) {
        guard !running, !model.needsRecovery, !asleep else { return }
        cancel()
        guard !model.offline, let endpoint = target(model), endpoint.valid else {
            note = L("网络或代理地址不可用，请先检查配置。")
            return
        }
        let id = serial
        running = true
        work = Task { [weak self, weak model] in
            let values = await withTaskGroup(of: DiagnosticResult.self) { group in
                for check in DiagnosticCheck.allCases {
                    group.addTask { DiagnosticResult(check: check, sample: await measure(check, endpoint)) }
                }
                var values = [DiagnosticResult]()
                for await result in group { values.append(result) }
                return DiagnosticCheck.allCases.compactMap { check in values.first { $0.check == check } }
            }
            guard let self, let model, self.serial == id, !Task.isCancelled else { return }
            self.running = false
            self.work = nil
            guard !model.needsRecovery, !model.offline, endpoint == self.target(model) else { return }
            self.results = values
            self.checkedAt = Date()
            if self.selectedID == nil { self.record(values.first { $0.check == .https }?.sample) }
        }
    }
}
