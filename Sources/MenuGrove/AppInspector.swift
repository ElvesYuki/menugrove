import SwiftUI
import GroveCore

enum AppInspection: Identifiable {
    case details(Entry), edit(Entry), presets
    var id: String {
        switch self {
        case .details(let app): "details-" + app.id
        case .edit(let app): "edit-" + app.id
        case .presets: "presets"
        }
    }
}

extension Preferences {
    func sourceName(_ app: Entry) -> String {
        switch app.proxy {
        case .none: L("跟随全局")
        case .custom: L("独立地址")
        case .preset(let id): preset(id)?.name ?? L("预设无效")
        }
    }
}

struct AppActions: View {
    @EnvironmentObject var model: Launcher
    let app: Entry
    let manage: () -> Void
    let open: () -> Void

    var body: some View {
        Button(L("打开"), systemImage: "arrow.up.right", action: open)
        let pinned = model.options.pinned.contains(app.id)
        Button(pinned ? L("取消置顶") : L("置顶到面板"), systemImage: pinned ? "pin.slash" : "pin") { model.togglePin(app.id) }
        Button(L("连接详情"), systemImage: "network") { manage(); model.inspector = .details(app) }
        Button(L("网络诊断"), systemImage: "waveform.path.ecg") {
            model.network.selectedID = app.id
            model.managerPage = .network
            manage()
        }
        Button(L("编辑代理"), systemImage: "slider.horizontal.3") { manage(); model.inspector = .edit(app) }
        if app.running != nil {
            Divider()
            Button(L("重新启动…"), systemImage: "arrow.clockwise") {
                manage()
                model.confirmRestart(app)
            }
        }
    }
}

private struct ConnectionKey: Equatable {
    let entry: Entry
    let endpoint: Endpoint?
    let network: UUID
    let pid: Int32?
}

private struct ConnectionDetails: View {
    @EnvironmentObject var model: Launcher
    let app: Entry
    @State private var test: Task<Void, Never>?
    @State private var portTask: Task<Void, Never>?
    @State private var portResult = ""
    @State private var result = ""
    @State private var busy = false

    var body: some View {
        let endpoint = model.prefs.target(for: app, global: model.resolved)
        let key = ConnectionKey(entry: app, endpoint: endpoint, network: model.networkID, pid: app.running?.processIdentifier)
        VStack(alignment: .leading, spacing: 14) {
            if app.running != nil || model.monitor.today.apps[app.id] != nil {
                MonitorSummary(state: model.monitor, id: app.id)
                Divider()
            }
            LabeledContent(L("启动策略"), value: app.policy.label)
            LabeledContent(L("代理来源"), value: model.prefs.sourceName(app))
            LabeledContent(L("配置地址"), value: endpoint.map { $0.kind.rawValue + "  " + $0.address } ?? L("尚未识别"))
                .monospacedDigit().textSelection(.enabled)
            HStack {
                Text(L("TCP 端口"))
                Spacer()
                Text(portResult).font(.callout).foregroundStyle(.secondary)
                Button(L("检测端口")) {
                    portTask?.cancel()
                    portResult = L("检测中…")
                    portTask = Task {
                        if app.proxy == nil { await model.refresh() }
                        let ok: Bool
                        if app.proxy == nil { ok = model.reachable == true }
                        else if let endpoint { ok = await checkPort(endpoint) }
                        else { ok = false }
                        guard !Task.isCancelled else { return }
                        if app.proxy != nil, let endpoint { model.notePort(ok, for: endpoint) }
                        portResult = ok ? L("可达") : L("不可用")
                        do { try await Task.sleep(for: .seconds(30)) } catch { return }
                        portResult = ""
                    }
                }.disabled(busy || model.needsRecovery)
            }
            Divider()
            if app.running != nil {
                LabeledContent(L("TCP 首跳")) { PeerLabel(id: app.id) }
                LabeledContent(L("代理出口")) { RouteLabel(id: app.id) }
            } else {
                Label(L("应用尚未运行，打开后可查看连接。"), systemImage: "moon")
            }
            Text(app.policy == .standard ? L("默认启动不传入代理设置。首跳仅用于对照配置地址。") :
                 L("首跳按配置地址匹配。未观察到连接时，无法判断是否直连。"))
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("HTTPS · chatgpt.com").font(.headline)
                    Text(result.isEmpty ? L("仅测试配置的代理，无法验证应用会话。") : result)
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(busy ? L("检测中…") : L("通过代理测速")) {
                    guard let endpoint else { return }
                    test?.cancel()
                    busy = true
                    result = L("正在等待响应…")
                    test = Task {
                        let sample = try? await ProxyService.diagnose(endpoint)
                        guard !Task.isCancelled else { return }
                        busy = false
                        result = sample.map { "\($0.milliseconds) ms · HTTP \($0.status)" } ?? L("请求失败，请检查代理及网络")
                        do { try await Task.sleep(for: .seconds(60)) } catch { return }
                        result = ""
                    }
                }.buttonStyle(GroveAction()).disabled(busy || endpoint == nil || model.needsRecovery)
            }
        }
        .onChange(of: key) { _, _ in clear() }
        .onDisappear { clear() }
    }

    private func clear() {
        test?.cancel()
        test = nil
        portTask?.cancel()
        portTask = nil
        portResult = ""
        result = ""
        busy = false
    }
}

struct EndpointFields: View {
    @Binding var endpoint: Endpoint
    @State private var port = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker(L("协议"), selection: $endpoint.kind) {
                    ForEach(ProxyKind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().frame(width: 105)
                TextField(L("主机名或 IP"), text: $endpoint.host)
                TextField(L("端口"), text: $port).frame(width: 74)
                    .onChange(of: port) { _, text in endpoint.port = Int(text) ?? 0 }
            }
            TextField(L("NO_PROXY · 逗号分隔，留空不指定绕过"), text: $endpoint.bypass)
            if !endpoint.valid {
                Text(L("请填写有效的主机名或 IP，端口范围为 1–65535。")).foregroundStyle(.orange).font(.caption)
            }
        }
        .onAppear { port = String(endpoint.port) }
        .textFieldStyle(.roundedBorder)
    }
}

private enum Source: Hashable {
    case global, custom, preset(UUID)
}

struct AppInspector: View {
    @EnvironmentObject var model: Launcher
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Entry
    @State private var custom: Endpoint
    @State private var editing: Bool
    @State private var pendingRestart = false

    init(app: Entry, edit: Bool) {
        _draft = State(initialValue: app)
        _editing = State(initialValue: edit)
        var endpoint = Endpoint()
        endpoint.bypass = ""
        if case .custom(let current) = app.proxy { endpoint = current }
        _custom = State(initialValue: endpoint)
    }

    private var source: Binding<Source> {
        Binding(get: {
            switch draft.proxy {
            case .none: return .global
            case .custom: return .custom
            case .preset(let id): return .preset(id)
            }
        }, set: { value in
            switch value {
            case .global: draft.proxy = nil
            case .custom: draft.proxy = .custom(custom)
            case .preset(let id): draft.proxy = .preset(id)
            }
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Icon(entry: draft)
                VStack(alignment: .leading) {
                    Text(draft.title).font(.title3.bold())
                    Text(draft.running == nil ? L("未运行") : L("运行中")).foregroundStyle(.secondary)
                }
                Spacer()
                if !editing {
                    Button(L("编辑代理")) { editing = true }.buttonStyle(GroveAction())
                }
            }
            Group {
                if editing {
                    VStack(alignment: .leading, spacing: 14) {
                        Picker(L("启动策略"), selection: $draft.policy) {
                            ForEach(Policy.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        Picker(L("代理来源"), selection: source) {
                            Text(L("跟随全局")).tag(Source.global)
                            Text(L("独立地址")).tag(Source.custom)
                            ForEach(model.prefs.presets) { preset in
                                Text(L("预设 · ") + preset.name).tag(Source.preset(preset.id))
                            }
                        }
                        if source.wrappedValue == .custom {
                            EndpointFields(endpoint: $custom)
                        } else if let address = model.prefs.target(for: draft, global: model.resolved) {
                            Text(address.kind.rawValue + "  " + address.address).monospacedDigit()
                        }
                        Text(draft.policy == .standard ? L("默认启动不会传入代理。切换到自动检测或代理必需即可启用。") :
                             L("下次启动生效。可在管理窗口的「代理预设」中维护共享地址。"))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        if pendingRestart && draft.running != nil {
                            Label(L("已保存。下次启动时应用新设置。"), systemImage: "info.circle")
                                .font(.callout).foregroundStyle(Color.grove)
                        }
                        ConnectionDetails(app: draft)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(18).background(Color.surface, in: RoundedRectangle(cornerRadius: 16))
            Feedback()
            HStack {
                if !editing && draft.running != nil {
                    Button(L("重新启动…")) { model.confirmRestart(draft) }.disabled(model.launchingID != nil)
                }
                Spacer()
                Button(editing ? L("取消") : L("完成")) { dismiss() }.keyboardShortcut(.cancelAction)
                if editing {
                    Button(L("保存")) {
                        guard let index = model.prefs.apps.firstIndex(where: { $0.id == draft.id }) else { return }
                        if source.wrappedValue == .custom { draft.proxy = .custom(custom) }
                        if model.prefs.apps[index] != draft && draft.running != nil { pendingRestart = true }
                        model.prefs.apps[index] = draft
                        if model.storageError == nil { editing = false }
                    }.buttonStyle(GroveAction(primary: true))
                        .disabled(model.needsRecovery || (source.wrappedValue == .custom && !custom.valid))
                }
            }
        }.padding(22).frame(width: 490).background(Color.paper).tint(Color.grove)
        .onChange(of: draft.running?.processIdentifier) { _, _ in pendingRestart = false }
    }
}
