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
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? L("开发版")
        let system = ProcessInfo.processInfo.operatingSystemVersion
        let scheme = center.target(model)?.kind.rawValue ?? L("未知")
        var lines = [
            L("MenuGrove 网络诊断报告 · {0}", version),
            "macOS \(system.majorVersion).\(system.minorVersion).\(system.patchVersion)",
            L("生成时间  ") + now.display(date: .numeric, time: .shortened),
            L("网络路径  ") + (model.offline ? L("离线") : center.pathLabel == L("等待检测") ? L("未知") : L("未发现离线")),
            L("全局代理端口  ") + (model.reachable.map { $0 ? L("可达") : L("不可用") } ?? L("未知")),
            L("诊断范围  ") + (center.selectedID == nil ? L("全局代理") : L("应用配置的代理")) + " · " + scheme,
            L("检测时间  ") + (center.checkedAt?.display(date: .numeric, time: .standard) ?? L("尚未检测"))
        ]
        for check in DiagnosticCheck.allCases {
            lines.append(check.rawValue + "  " + (center.results.first { $0.check == check }?.text ?? L("未测试")))
        }
        lines += ["", L("近 24 小时全局 HTTPS 响应  {0}/{1}", stats.responses, stats.points.count),
                  L("全局代理中断  {0} 次，观测到 {1} 秒", stats.outages, stats.seconds)]
        lines.append(center.advice(model))
        lines.append(L("独立测试只能反映测试目标的响应，无法证明应用的会话状态。"))
        text = lines.joined(separator: "\n")
    }
}

struct ReportPreview: View {
    let report: DiagnosticReport
    @Environment(\.dismiss) private var dismiss
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(L("诊断报告预览"), systemImage: "doc.text").font(.title3.bold())
            Text(L("已省略应用名称、代理地址、节点、密钥和原始日志。")).foregroundStyle(.secondary)
            ScrollView {
                Text(report.text).textSelection(.enabled).font(.body.monospacedDigit()).lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 286).padding(14).background(Color.surface, in: RoundedRectangle(cornerRadius: 14))
            HStack {
                Text(message).font(.caption)
                Spacer()
                Button(L("完成")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("导出文本…")) {
                    let panel = NSSavePanel()
                    panel.allowedContentTypes = [.plainText]
                    panel.nameFieldStringValue = "MenuGrove.txt"
                    panel.begin { response in
                        guard response == .OK, let url = panel.url else { return }
                        do { try report.text.write(to: url, atomically: true, encoding: .utf8); message = L("已保存") }
                        catch { message = L("保存失败") }
                    }
                }
                Button(L("复制")) {
                    NSPasteboard.general.clearContents()
                    message = NSPasteboard.general.setString(report.text, forType: .string) ? L("已复制") : L("复制失败")
                }.buttonStyle(GroveAction(primary: true))
            }
        }.padding(22).frame(width: 490).background(Color.paper)
    }
}
