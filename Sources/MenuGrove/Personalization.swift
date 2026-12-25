import SwiftUI
import GroveCore

extension Launcher {
    func applyShortcut() {
        guard let registerShortcut else { return }
        if registerShortcut(options.enabled ? options.shortcut : nil) {
            shortcutError = nil
        } else {
            _ = registerShortcut(nil)
            shortcutError = "快捷键已被占用或不可用，请换一个组合。"
        }
    }

    func retainPins() {
        guard !needsRecovery else { return }
        let keep = options.pinned.intersection(prefs.apps.map(\.id))
        if keep != options.pinned { options.pinned = keep }
    }

    func togglePin(_ id: String) {
        guard !needsRecovery, prefs.apps.contains(where: { $0.id == id }) else { return }
        if options.pinned.contains(id) { options.pinned.remove(id) }
        else { options.pinned.insert(id) }
    }
}

struct Personalization: View {
    @EnvironmentObject private var model: Launcher

    private func metric(_ metric: MenuMetric) -> Binding<Bool> {
        Binding(get: { model.options.metrics.contains(metric) }, set: { on in
            if on { model.options.metrics.insert(metric) }
            else { model.options.metrics.remove(metric) }
        })
    }

    private func card<Content: View>(_ title: String, _ symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: symbol).font(.headline).foregroundStyle(Color.grove)
            content()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 18))
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("个性化").font(.system(size: 19, weight: .bold))
                Spacer()
                Button("恢复默认显示") {
                    var defaults = PanelOptions()
                    defaults.pinned = model.options.pinned
                    defaults.shortcut = model.options.shortcut
                    defaults.enabled = model.options.enabled
                    model.options = defaults
                }.buttonStyle(.link)
            }
            ScrollView {
                VStack(spacing: 12) {
                    if let error = model.displayError { Text(error).foregroundStyle(.orange) }
                    card("菜单栏", "menubar.rectangle") {
                        HStack {
                            Image(nsImage: SystemMeter.preview(model)).foregroundStyle(.primary)
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(Color.secondary.opacity(0.12), in: Capsule())
                            Spacer()
                            Text("实时预览").font(.caption).foregroundStyle(.secondary)
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), spacing: 12) {
                            ForEach(MenuMetric.allCases, id: \.self) { value in
                                Toggle(value.rawValue, isOn: metric(value)).toggleStyle(.checkbox)
                            }
                        }
                        Text("全部关闭时保留菜单图标。手动测速后显示延迟 60 秒，不会自动联网。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    card("刘海面板", "rectangle.topthird.inset.filled") {
                        Picker("显示模式", selection: $model.options.detailed) {
                            Text("简洁").tag(false)
                            Text("详细").tag(true)
                        }.pickerStyle(.segmented).labelsHidden()
                        Text(model.options.detailed ? "显示代理详情、应用网速和最近一分钟的整机网速趋势。" : "保留代理状态、搜索和紧凑应用列表。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    card("全局快捷键", "keyboard") {
                        HStack {
                            Toggle("展开或收起面板", isOn: $model.options.enabled).toggleStyle(.switch)
                            Spacer()
                            Picker("修饰键", selection: $model.options.shortcut.chord) {
                                ForEach(PanelShortcut.Chord.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                            }.labelsHidden().frame(width: 92)
                            Picker("字母键", selection: $model.options.shortcut.letter) {
                                ForEach(PanelHotKey.letters, id: \.self) { Text($0).tag($0) }
                            }.labelsHidden().frame(width: 62)
                        }
                        if let error = model.shortcutError {
                            HStack {
                                Text(error).foregroundStyle(.orange)
                                Button("重试") { model.applyShortcut() }
                            }
                        }
                        Text("输入名称搜索，↑ ↓ 选择，回车打开，Esc 收起。右键可置顶，拖动应用图标可在组内排序。")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }.scrollIndicators(.hidden)
        }
    }
}
