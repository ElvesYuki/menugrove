import GroveCore
import SwiftUI
import UniformTypeIdentifiers

struct DiagnosticReport: Identifiable {
    let id = UUID()
    let text: String

    // Build from a fixed allowlist. Never interpolate user text, URLs, paths or raw errors.
    @MainActor init(_ model: Launcher, now: Date = Date()) {
        let center = model.network
        let stats = center.journal.stats(since: now.addingTimeInterval(-86400), now: now, ongoing: center.outage.start)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "开发版"
        let system = ProcessInfo.processInfo.operatingSystemVersion
        let scheme = center.target(model)?.kind.rawValue ?? "未知"
        var lines = [
            "MenuGrove 网络诊断报告 · \(version)",
            "macOS \(system.majorVersion).\(system.minorVersion).\(system.patchVersion)",
            "生成时间  " + now.formatted(date: .numeric, time: .shortened),
            "网络路径  " + (model.offline ? "离线" : center.pathLabel == "等待检测" ? "未知" : "未发现离线"),
            "全局代理端口  " + (model.reachable.map { $0 ? "可达" : "不可用" } ?? "未知"),
            "诊断范围  " + (center.selectedID == nil ? "全局代理" : "应用配置的代理") + " · " + scheme,
            "检测时间  " + (center.checkedAt?.formatted(date: .numeric, time: .standard) ?? "尚未检测")
        ]
        for check in DiagnosticCheck.allCases {
            lines.append(check.rawValue + "  " + (center.results.first { $0.check == check }?.text ?? "未测试"))
        }
        lines += ["", "近 24 小时全局 HTTPS 响应  \(stats.responses)/\(stats.points.count)",
                  "全局代理中断  \(stats.outages) 次，观测到 \(stats.seconds) 秒"]
        lines.append(center.advice(model))
        lines.append("独立测试只能反映测试目标的响应，无法证明应用的会话状态。")
        text = lines.joined(separator: "\n")
    }
}

struct ReportPreview: View {
    let report: DiagnosticReport
    @Environment(\.dismiss) private var dismiss
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("诊断报告预览", systemImage: "doc.text").font(.title3.bold())
            Text("已省略应用名称、代理地址、节点、密钥和原始日志。").foregroundStyle(.secondary)
            ScrollView {
                Text(report.text).textSelection(.enabled).font(.body.monospacedDigit()).lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 286).padding(14).background(Color.surface, in: RoundedRectangle(cornerRadius: 14))
            HStack {
                Text(message).font(.caption)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("导出文本…") {
                    let panel = NSSavePanel()
                    panel.allowedContentTypes = [.plainText]
                    panel.nameFieldStringValue = "MenuGrove.txt"
                    panel.begin { response in
                        guard response == .OK, let url = panel.url else { return }
                        do { try report.text.write(to: url, atomically: true, encoding: .utf8); message = "已保存" }
                        catch { message = "保存失败" }
                    }
                }
                Button("复制") {
                    NSPasteboard.general.clearContents()
                    message = NSPasteboard.general.setString(report.text, forType: .string) ? "已复制" : "复制失败"
                }.buttonStyle(GroveAction(primary: true))
            }
        }.padding(22).frame(width: 490).background(Color.paper)
    }
}
