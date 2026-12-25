import SwiftUI
import GroveCore

struct PresetManager: View {
    @EnvironmentObject var model: Launcher
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ProxyPreset?
    @State private var deleting: ProxyPreset?

    private func duplicate(_ preset: ProxyPreset) -> Bool {
        model.prefs.presets.contains { $0.id != preset.id && $0.name.lowercased() == preset.name.lowercased() }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(L("代理预设")).font(.title2.bold())
                Spacer()
                if draft == nil {
                    Button(L("新建预设"), systemImage: "plus") {
                        var endpoint = Endpoint()
                        endpoint.bypass = ""
                        draft = ProxyPreset(name: "", endpoint: endpoint)
                    }.buttonStyle(GroveAction(primary: true))
                }
            }
            if let current = draft {
                let preset = Binding(get: { draft ?? current }, set: { draft = $0 })
                VStack(alignment: .leading, spacing: 12) {
                    TextField(L("预设名称，例如家庭或办公室"), text: preset.name).textFieldStyle(.roundedBorder)
                    EndpointFields(endpoint: preset.endpoint)
                    if duplicate(current) || !current.valid {
                        Text(L("名称需唯一，限 1–40 个字符，首尾不能有空格。")).font(.caption).foregroundStyle(.secondary)
                    }
                    if model.prefs.usesPreset(current.id) {
                        Text(L("使用该预设的应用下次启动时将采用新设置。")).foregroundStyle(.secondary)
                    }
                }.padding(18).background(Color.surface, in: RoundedRectangle(cornerRadius: 16))
                HStack {
                    Spacer()
                    Button(L("取消")) { draft = nil }.keyboardShortcut(.cancelAction)
                    Button(L("保存预设")) {
                        if let i = model.prefs.presets.firstIndex(where: { $0.id == current.id }) {
                            model.prefs.presets[i] = current
                        } else { model.prefs.presets.append(current) }
                        if model.storageError == nil { draft = nil }
                    }.buttonStyle(GroveAction(primary: true))
                        .disabled(!current.valid || duplicate(current) || model.needsRecovery)
                }
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(model.prefs.presets) { preset in
                            let users = model.prefs.apps.filter { $0.proxy == .preset(preset.id) }
                            HStack {
                                Image(systemName: "network").foregroundStyle(Color.grove)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(preset.name).font(.headline)
                                    Text(preset.endpoint.kind.rawValue + "  " + preset.endpoint.address)
                                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                }.lineLimit(1)
                                Spacer()
                                Text(L("{0} 个应用", users.count)).font(.caption)
                                    .help(users.map(\.title).joined(separator: "、"))
                                Button(L("编辑")) { draft = preset }
                                Button(L("删除"), systemImage: "trash") { deleting = preset }
                                    .labelStyle(.iconOnly).disabled(!users.isEmpty)
                                    .help(users.isEmpty ? L("删除预设") : L("请先解除所有应用的关联"))
                            }.padding(12).background(Color.surface, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }.frame(height: 230).overlay {
                    if model.prefs.presets.isEmpty {
                        ContentUnavailableView(L("还没有预设"), systemImage: "network",
                            description: Text(L("保存一个地址，供多个应用共用。")))
                    }
                }
                HStack {
                    Text(L("在应用的「编辑代理」中选择预设。")).foregroundStyle(.secondary)
                    Spacer()
                    Button(L("完成")) { dismiss() }.keyboardShortcut(.cancelAction)
                }
            }
            Feedback()
        }.padding(22).frame(width: 490).background(Color.paper).tint(Color.grove)
        .alert(L("删除预设？"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
               presenting: deleting) { preset in
            Button(L("取消"), role: .cancel) {}
            Button(L("删除"), role: .destructive) {
                guard !model.prefs.usesPreset(preset.id) else { return }
                model.prefs.presets.removeAll { $0.id == preset.id }
            }
        } message: { Text($0.name) }
    }
}
