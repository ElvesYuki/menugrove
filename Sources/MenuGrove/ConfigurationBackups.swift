import SwiftUI
import GroveCore
import UniformTypeIdentifiers

struct ConfigurationBackups: View {
    @EnvironmentObject var model: Launcher
    @Environment(\.dismiss) private var dismiss
    let onApply: () -> Void
    @State private var history = [ConfigurationSnapshot]()
    @State private var preview: ConfigurationPreview?
    @State private var error = ""
    @State private var saved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(preview == nil ? L("配置备份") : L("确认配置变化"), systemImage: "clock.arrow.circlepath")
                    .font(.title3.bold())
                Spacer()
                if preview == nil {
                    Button(L("导入…"), action: load)
                    Button(L("导出…"), action: export)
                }
            }
            if let preview {
                Text(L("确认后替换应用列表与代理设置，清除本次运行的控制密钥。移除应用也会清理其置顶与监控记录。请核对代理地址和绕过规则。"))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(preview.lines.enumerated()), id: \.offset) { _, line in
                            Text(line).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            Divider()
                        }
                    }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                }.background(Color.surface, in: RoundedRectangle(cornerRadius: 14))
            } else {
                Text(L("包含应用、顺序、启动策略、代理预设和绕过规则。导出文件为明文，请妥善保管。密钥、活动历史和个性化设置不随配置转移。"))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text(L("最近快照")).font(.headline)
                VStack(spacing: 0) {
                    if history.isEmpty {
                        Text(L("应用或代理配置更改前自动保存，最多保留 5 份。"))
                            .foregroundStyle(.secondary).padding(.vertical, 24)
                    }
                    ForEach(history) { item in
                        HStack {
                            Text(item.date.display(date: .numeric, time: .standard)).monospacedDigit()
                            Spacer()
                            Text(L("{0} 个应用 · {1}", item.preferences.apps.count, item.preferences.proxy.source.label))
                                .foregroundStyle(.secondary)
                            Button(L("恢复…")) { show(item.preferences) }
                        }.padding(.vertical, 10)
                        if item.id != history.last?.id { Divider() }
                    }
                }.padding(.horizontal, 14).frame(maxWidth: .infinity)
                    .background(Color.surface, in: RoundedRectangle(cornerRadius: 14))
                Spacer()
            }
            if !error.isEmpty { Text(error).foregroundStyle(.orange).lineLimit(3) }
            if saved { Text(L("配置已导出")).foregroundStyle(Color.grove) }
            HStack {
                Spacer()
                Button(preview == nil ? L("完成") : L("返回")) {
                    if preview == nil { dismiss() } else { preview = nil; error = "" }
                }.keyboardShortcut(.cancelAction)
                if let preview {
                    Button(L("确认替换")) {
                        do {
                            try model.replaceConfiguration(preview.next, expected: preview.old)
                            onApply()
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }.buttonStyle(GroveAction(primary: true)).disabled(model.needsRecovery || model.launchingID != nil)
                }
            }
        }.padding(22).frame(width: 510, height: 458).background(Color.paper)
            .onAppear {
                do { history = try model.store.history() }
                catch { self.error = error.localizedDescription }
            }
    }

    private func show(_ value: Preferences) {
        saved = false
        error = ""
        guard value != model.prefs else { error = L("与当前配置相同，无需替换。"); return }
        preview = ConfigurationPreview(old: model.prefs, next: value)
    }

    private func load() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        saved = false
        do {
            guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw ConfigurationError.invalid }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let data = try handle.read(upToCount: PreferenceStore.archiveLimit + 1) ?? Data()
            let next = try model.store.imported(data) { id in
                guard id != Bundle.main.bundleIdentifier,
                      let url = model.prefs.apps.first(where: { $0.id == id })?.url ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
                      url.pathExtension == "app", let bundle = Bundle(url: url), bundle.bundleIdentifier == id,
                      bundle.executableURL != nil else { return nil }
                return url.path
            }
            show(next)
        } catch { self.error = error.localizedDescription }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "MenuGrove-config.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        error = ""
        saved = false
        do {
            guard !model.store.contains(url) else { throw CocoaError(.fileWriteNoPermission) }
            try model.store.export(model.prefs).write(to: url, options: .atomic)
            saved = true
        } catch { self.error = error.localizedDescription }
    }
}

struct ConfigurationPreview {
    let old: Preferences
    let next: Preferences

    var lines: [String] {
        var lines = [L("应用 {0} → {1}　预设 {2} → {3}", old.apps.count, next.apps.count, old.presets.count, next.presets.count)]
        func address(_ value: Endpoint) -> String {
            L("{0} {1}　绕过 {2}", value.kind.rawValue, value.address, value.bypass.isEmpty ? L("无") : value.bypass)
        }
        if old.proxy != next.proxy {
            let before = old.proxy
            let after = next.proxy
            lines.append(L("全局代理 · ") + before.source.label + " → " + after.source.label)
            if before.bypass != after.bypass || before.manual.bypass != after.manual.bypass || after.bypass == .custom {
                func bypass(_ value: ProxySettings) -> String {
                    value.bypass == .custom ? value.manual.bypass : value.bypass.label
                }
                lines.append(L("绕过规则 · ") + bypass(before) + " → " + bypass(after))
                if after.bypass != .custom && before.manual.bypass != after.manual.bypass {
                    lines.append(L("备用自定义规则 · ") + after.manual.bypass)
                }
            }
            func server(_ endpoint: Endpoint) -> String { endpoint.kind.rawValue + " " + endpoint.address }
            if before.manual != after.manual || after.source == .manual || after.source == .automatic {
                lines.append(L("手动或备用地址\n") + server(before.manual) + " → " + server(after.manual))
            }
            if before.imported != after.imported || after.source == .file {
                lines.append(L("导入端口 ") + (before.imported.map(server) ?? L("无")) + " → " + (after.imported.map(server) ?? L("无")))
            }
            if before.controllerPort != after.controllerPort || after.source == .controller {
                lines.append(L("控制端口 {0} → {1}", before.controllerPort, after.controllerPort))
            }
        }
        for preset in old.presets where next.preset(preset.id) == nil { lines.append(L("移除预设 · ") + preset.name) }
        for preset in next.presets where old.preset(preset.id) != preset {
            let prior = old.preset(preset.id).map { $0.name + " · " + address($0.endpoint) + "\n→ " } ?? L("新增预设 · ")
            lines.append(prior + preset.name + " · " + address(preset.endpoint))
        }
        for app in old.apps where !next.apps.contains(where: { $0.id == app.id }) { lines.append(L("移除 · ") + app.id) }
        func detail(_ app: Entry, _ prefs: Preferences) -> String {
            let label = app.policy.label + " · " + prefs.sourceName(app)
            // A shared preset and its bypass list are already shown once above.
            if case .custom(let endpoint) = app.proxy { return label + " · " + address(endpoint) }
            if case .preset(let id) = app.proxy, let preset = prefs.preset(id) {
                return label + " · " + preset.endpoint.kind.rawValue + " " + preset.endpoint.address
            }
            return label
        }
        for app in next.apps {
            let prior = old.apps.first { $0.id == app.id }
            guard prior != app else { continue }
            let change = prior.map { detail($0, old) + "\n→ " } ?? L("新增 · ")
            lines.append(app.id + "\n" + change + detail(app, next) + "\n" + app.path)
        }
        if !next.apps.isEmpty, old.apps.map(\.id) != next.apps.map(\.id) {
            lines.append(L("应用顺序 · ") + next.apps.map(\.id).joined(separator: " → "))
        }
        return lines
    }
}
