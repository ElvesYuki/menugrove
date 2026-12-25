import SwiftUI
import GroveCore
import UniformTypeIdentifiers

private extension ProxySource {
    var symbol: String {
        switch self {
        case .automatic: "wand.and.stars"
        case .system: "desktopcomputer"
        case .file: "doc.badge.plus"
        case .manual: "slider.horizontal.3"
        case .controller: "point.3.connected.trianglepath.dotted"
        }
    }
}

struct ProxyEditor: View {
    @EnvironmentObject var model: Launcher
    @State private var backups = false
    @State private var draft = ProxySettings()
    @State private var port = ""
    @State private var apiPort = ""
    @State private var secret = ""
    @State private var importID = UUID()
    @State private var importError = ""

    private var valid: Bool {
        switch draft.source {
        case .automatic, .manual: draft.manual.valid
        case .file: draft.imported != nil
        case .controller: (1...65535).contains(draft.controllerPort) && !secret.contains(where: \.isNewline)
        case .system: true
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L("代理设置")).font(.system(size: 19, weight: .bold))
                Spacer()
                if draft != model.prefs.proxy || secret != model.token {
                    Text(L("尚未保存")).foregroundStyle(.secondary)
                }
                Button(L("配置备份"), systemImage: "clock.arrow.circlepath") { backups = true }
                    .buttonStyle(.borderless)
                    .disabled(draft != model.prefs.proxy || secret != model.token)
                    .help(L("导出、导入或恢复应用与代理配置。请先保存当前编辑。"))
            }
            Group {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        ForEach(ProxySource.allCases, id: \.self) { source in
                            let selected = draft.source == source
                            Button { draft.source = source } label: {
                                VStack(spacing: 7) {
                                    Image(systemName: source.symbol).font(.system(size: 17))
                                    Text(source.label).font(.callout.weight(.medium))
                                }
                                .frame(maxWidth: .infinity).frame(height: 64)
                                .foregroundStyle(selected ? Color.grove : .secondary)
                                .background(selected ? Color.mintWash : .paper, in: RoundedRectangle(cornerRadius: 13))
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }.padding(.bottom, 4)
                    sourceFields
                    Divider()
                    Picker(L("绕过规则"), selection: $draft.bypass) {
                        ForEach(Bypass.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    if draft.bypass == .custom {
                        TextField(L("NO_PROXY，用英文逗号分隔"), text: $draft.manual.bypass)
                    }
                }.padding(18).groveSurface()
            }
            .textFieldStyle(.roundedBorder)
            .onChange(of: port) { _, value in draft.manual.port = Int(value) ?? 0 }
            .onChange(of: apiPort) { old, value in
                if !old.isEmpty && value != String(model.prefs.proxy.controllerPort) { secret = "" }
                draft.controllerPort = Int(value) ?? 0
            }
            Text(L("DNS 和分流由代理服务或应用处理。端口可达不代表流量已走代理，请使用可信的地址。"))
                .font(.callout).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            HStack {
                Button(L("联网诊断")) { model.diagnose() }
                    .disabled(model.reachable != true || model.diagnosing || draft != model.prefs.proxy || secret != model.token)
                    .help(L("仅通过当前代理向 chatgpt.com 发送一次无登录信息的 HTTPS HEAD 请求"))
                Text(draft != model.prefs.proxy || secret != model.token ? L("请先保存设置") :
                     model.diagnostic.isEmpty ? L("仅点击时连接 chatgpt.com") : model.diagnostic)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Spacer()
                Button(L("保存并检测")) {
                    model.message = ""
                    model.apply(draft, secret: secret)
                    secret = model.token
                    Task { await model.refresh() }
                }.buttonStyle(GroveAction(primary: true)).disabled(!valid)
            }
        }.sheet(isPresented: $backups) {
            ConfigurationBackups(onApply: reloadDraft)
        }.onAppear { reloadDraft() }
    }

    private func reloadDraft() {
        importID = UUID()
        importError = ""
        draft = model.prefs.proxy
        port = String(draft.manual.port)
        apiPort = String(draft.controllerPort)
        secret = model.token
    }

    @ViewBuilder private var sourceFields: some View {
        switch draft.source {
        case .automatic, .manual:
            if draft.source == .automatic {
                hint(L("优先使用系统代理，其次检测运行中的客户端、备用地址和本机常用代理端口。"))
            }
            HStack {
                Picker(L("协议"), selection: $draft.manual.kind) {
                    ForEach(ProxyKind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.frame(width: 145)
                TextField(L("主机名或 IP"), text: $draft.manual.host)
                Text(":")
                TextField(L("端口"), text: $port).frame(width: 80)
            }
            if !valid { hint(L("请填写有效主机和 1–65535 的端口，无需协议前缀。")) }
        case .system:
            hint(L("按 HTTPS、HTTP、SOCKS 顺序读取 macOS 静态代理。未启用时视为不可用。暂不解析 PAC。"))
        case .file:
            HStack {
                Button(L("选择 YAML 或 JSON…"), action: loadFile)
                if let e = draft.imported { Text(e.kind.rawValue + "  " + e.address).monospacedDigit() }
            }
            hint(importError.isEmpty ? L("仅导入本机监听端口，依次读取 mixed-port、port、socks-port。文件更新后需重新导入。") : importError)
        case .controller:
            DisclosureGroup(L("高级设置 · Clash 兼容 API"), isExpanded: $expanded) {
                HStack {
                    Text("127.0.0.1 :")
                    TextField(L("控制端口"), text: $apiPort).frame(width: 72)
                    SecureField(L("密钥（可选，仅本次运行）"), text: $secret)
                }.padding(.top, 6)
            }
            hint(L("读取本机 /configs 和 /connections，显示端口与应用路由。仅向可信控制端口提供密钥。"))
        }
    }
    @State private var expanded = true

    private func hint(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func loadFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.yaml, .json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        draft.imported = nil
        let id = UUID()
        importID = id
        importError = L("正在读取…")
        Task {
            let endpoint = await ListenerFiles.shared.read(url)
            guard importID == id else { return }
            draft.imported = endpoint
            importError = endpoint == nil ? L("无法读取有效的顶层监听端口，请检查格式和大小（最多 8 MB）。") : ""
        }
    }
}
