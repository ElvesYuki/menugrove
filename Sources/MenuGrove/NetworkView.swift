import SwiftUI
import Charts
import GroveCore

private enum NetworkPage: String, CaseIterable {
    case overview = "诊断", events = "事件", trend = "稳定性", settings = "检测与提醒"
}

struct NetworkView: View {
    @EnvironmentObject private var model: Launcher
    @Bindable var center: NetworkCenter
    @State private var page = NetworkPage.overview
    @State private var report: DiagnosticReport?
    @State private var kind: HealthEventKind?
    @State private var filterID: String?
    @State private var hours = 24
    @State private var revealedAt: Date?
    @State private var confirming = false

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("网络健康").font(.system(size: 19, weight: .bold))
                Spacer()
                Button("生成报告", systemImage: "doc.text") { report = DiagnosticReport(model) }
                    .buttonStyle(.borderless)
            }
            Picker("页面", selection: $page) {
                ForEach(NetworkPage.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().pickerStyle(.segmented)
            if center.saveFailed { Text("网络记录读取或保存失败，请检查本机存储。").foregroundStyle(.orange) }
            switch page {
            case .overview: overview
            case .events: events
            case .trend: trend
            case .settings: settings
            }
        }
        .sheet(item: $report) { ReportPreview(report: $0) }
        .onChange(of: model.prefs.apps.map(\.id)) { _, ids in
            if let filterID, !ids.contains(filterID) { self.filterID = nil }
        }
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 11, content: content)
            .frame(maxWidth: .infinity, alignment: .leading).padding(15)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 16))
    }

    private func appPicker(_ id: Binding<String?>, title: String) -> some View {
        Picker(title, selection: id) {
            Text(title).tag(nil as String?)
            ForEach(model.prefs.apps) { app in Text(app.title).tag(Optional(app.id)) }
        }.labelsHidden().frame(maxWidth: 166)
    }

    private var overview: some View {
        ScrollView {
            VStack(spacing: 12) {
                card {
                    HStack {
                        Label(center.pathLabel, systemImage: "network")
                        Spacer()
                        Text("全局端口 " + (model.reachable.map { $0 ? "可达" : "不可用" } ?? "待检测"))
                        Text(model.confirmed ? "协议已确认" : "协议未确认")
                        Button("重新检测", systemImage: "arrow.clockwise") { Task { await model.refresh() } }
                            .labelStyle(.iconOnly).buttonStyle(.borderless).help("重新检测全局端口")
                    }.font(.headline)
                    TimelineView(.periodic(from: .now, by: 5)) { context in
                        let now = context.date
                        let stats = center.journal.stats(since: Calendar.current.startOfDay(for: now), now: now, ongoing: center.outage.start)
                        HStack {
                            Text("今日全局代理中断 \(stats.outages) 次 · 累计 \(stats.seconds) 秒")
                            Spacer()
                            if let event = center.journal.events.last(where: { $0.kind == .restored }) {
                                Text("上次恢复 " + event.date.formatted(date: .abbreviated, time: .shortened))
                            }
                        }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                card {
                    HStack {
                        appPicker($center.selectedID, title: "全局代理")
                        if let endpoint = center.target(model) {
                            Text(endpoint.kind.rawValue + "  " + endpoint.address)
                                .font(.callout.monospacedDigit()).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        if center.running {
                            ProgressView().controlSize(.small)
                            Button("取消") { center.cancelManual() }
                        } else {
                            Button("立即诊断") { center.run(model) }.buttonStyle(GroveAction(primary: true))
                                .disabled(model.offline || center.target(model)?.valid != true)
                        }
                    }
                    if let entry = model.prefs.apps.first(where: { $0.id == center.selectedID }) {
                        HStack {
                            Text(entry.policy == .standard ? "默认启动 · 仅对照" : model.prefs.sourceName(entry))
                            Spacer()
                            if entry.running != nil {
                                PeerLabel(id: entry.id)
                                RouteLabel(id: entry.id)
                            } else { Text("应用未运行") }
                        }.font(.caption).foregroundStyle(.secondary)
                    }
                    Divider()
                    ForEach(DiagnosticCheck.allCases, id: \.self) { check in
                        let result = center.results.first { $0.check == check }
                        HStack(spacing: 8) {
                            Text(check.rawValue).fontWeight(.semibold).frame(width: 79, alignment: .leading)
                            Text(check.target).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            Spacer()
                            Text(result?.text ?? (center.running ? "检测中…" : "未检测"))
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(result == nil ? Color.secondary :
                                    (result?.sample?.status ?? 500) >= 400 ? .orange : .grove)
                        }
                    }
                    Divider()
                    if let checked = center.checkedAt {
                        Text("上次诊断 " + checked.formatted(date: .abbreviated, time: .standard)).font(.caption)
                    }
                    if !center.note.isEmpty { Text(center.note).foregroundStyle(.orange) }
                    Text("通过所选代理访问以上三个目标。HTTP 为明文，WebSocket 只测试握手与 Ping/Pong。结果不代表应用实际会话或登录状态。")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                card {
                    HStack {
                        Label("代理出口", systemImage: "globe.asia.australia").font(.headline)
                        Spacer()
                        if let date = center.exitDate {
                            Text(date.formatted(date: .omitted, time: .standard)).font(.caption).foregroundStyle(.secondary)
                        }
                        if center.querying {
                            ProgressView().controlSize(.small)
                            Button("取消") { center.clearExit() }
                        } else {
                            Button(center.exitDate == nil ? "查询出口" : "重新查询") {
                                revealedAt = nil
                                center.queryExit(model)
                            }.disabled(model.offline || center.asleep || center.target(model)?.valid != true)
                        }
                    }
                    if let info = center.exitResult, let date = center.exitDate {
                        HStack {
                            Text(revealedAt == date ? info.ip : info.masked).monospaced().textSelection(.enabled)
                            Button(revealedAt == date ? "隐藏" : "显示完整 IP") {
                                revealedAt = revealedAt == date ? nil : date
                            }.buttonStyle(.link)
                        }
                        Text(info.region + " · " + info.provider).font(.callout)
                    } else if center.exitDate != nil {
                        Text("查询失败，请检查代理或稍后重试。").foregroundStyle(.orange)
                    }
                    Text("点击后通过所选代理访问 ipwho.is，服务方可见出口 IP。地区仅供参考，分流可能导致应用出口不同。")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }.onDisappear { revealedAt = nil; center.clearExit() }
                Label(center.advice(model), systemImage: "lightbulb")
                    .font(.callout).foregroundStyle(Color.grove)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12).background(Color.mintWash, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    private var events: some View {
        VStack(spacing: 10) {
            HStack {
                Picker("时间", selection: $hours) {
                    Text("近 1 小时").tag(1)
                    Text("近 24 小时").tag(24)
                    Text("近 7 天").tag(168)
                }.labelsHidden().frame(width: 112)
                Picker("类型", selection: $kind) {
                    Text("全部事件").tag(nil as HealthEventKind?)
                    ForEach(HealthEventKind.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                }.labelsHidden().frame(width: 165)
                appPicker($filterID, title: "全部应用")
                Spacer()
                Button("清空…") { confirming = true }.buttonStyle(.borderless)
            }
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let items = center.journal.filtered(since: context.date.addingTimeInterval(-Double(hours * 3600)), kind: kind, app: filterID)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { event in
                            HStack {
                                Text(event.date.formatted(.dateTime.month().day().hour().minute().second()))
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 138, alignment: .leading)
                                Circle().fill(tone(event.kind)).frame(width: 7, height: 7)
                                Text(event.kind.title)
                                Spacer()
                                if let seconds = event.seconds { Text("\(seconds) 秒") }
                                if let app = model.prefs.apps.first(where: { $0.id == event.app }) { Text(app.title).lineLimit(1) }
                            }.padding(.vertical, 11)
                            Divider()
                        }
                    }.padding(.horizontal, 14)
                }.background(Color.surface, in: RoundedRectangle(cornerRadius: 16))
                    .overlay {
                        if items.isEmpty { Text("此范围暂无记录").foregroundStyle(.secondary) }
                    }
            }
            Text("仅保留本机近 7 天的观测。应用筛选仅显示已开启记录的路由变化。")
                .font(.caption).foregroundStyle(.secondary)
        }.alert("清空所有网络事件和延迟样本？", isPresented: $confirming) {
            Button("清空", role: .destructive) { center.clear() }
            Button("取消", role: .cancel) {}
        }
    }

    private func tone(_ kind: HealthEventKind) -> Color {
        switch kind {
        case .down, .offline, .failed, .slow: .orange
        case .restored, .online, .passed: .grove
        default: .secondary
        }
    }

    private var trend: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let now = context.date
            let start = now.addingTimeInterval(-86400)
            let stats = center.journal.stats(since: start, now: now, ongoing: center.outage.start)
            ScrollView {
                card {
                    HStack {
                        Text("全局 HTTPS · 近 24 小时").font(.headline)
                        Spacer()
                        Text("chatgpt.com").foregroundStyle(.secondary)
                    }
                    Chart(stats.points) { point in
                        PointMark(x: .value("时间", point.date), y: .value("毫秒", point.milliseconds ?? 0))
                            .foregroundStyle(point.milliseconds == nil ? Color.orange : .grove)
                            .symbolSize(24)
                    }.chartXScale(domain: start...now)
                        .chartYScale(domain: 0...max(100, stats.peak ?? 0))
                        .frame(height: 145)
                        .overlay { if stats.points.isEmpty { Text("手动诊断或开启定时检测后显示趋势").foregroundStyle(.secondary) } }
                    HStack {
                        Text("平均 " + (stats.mean.map { "\($0) ms" } ?? "—"))
                        Spacer()
                        Text("最高 " + (stats.peak.map { "\($0) ms" } ?? "—"))
                        Spacer()
                        Text("响应率 " + (stats.percent.map { String(format: "%.1f%%", $0) } ?? "—"))
                        Text("（\(stats.responses)/\(stats.points.count)）")
                    }.font(.callout.monospacedDigit())
                    Divider()
                    Text("全局代理中断 \(stats.outages) 次 · 累计观测 \(stats.seconds) 秒")
                    Text("绿点为 HTTPS 总耗时，橙点为未收到响应。401、403 计为有响应。休眠和暂停期间不补测，统计不代表持续在线率。")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func toggle(_ key: WritableKeyPath<NetworkJournal, Bool>) -> Binding<Bool> {
        Binding(get: { center.journal[keyPath: key] }, set: { value in center.configure { $0[keyPath: key] = value } })
    }

    private var settings: some View {
        ScrollView {
            VStack(spacing: 12) {
                card {
                    Text("全局 HTTPS 检测").font(.headline)
                    Picker("检测频率", selection: Binding(get: { center.journal.frequency }, set: { value in
                        center.configure { $0.frequency = value }
                    })) {
                        ForEach(CheckFrequency.allCases, id: \.self) { option in
                            Text(option == .manual ? "仅手动" : "每 \(option.rawValue) 分钟").tag(option)
                        }
                    }.pickerStyle(.segmented).labelsHidden()
                    Text("定时通过全局代理向 chatgpt.com 发送 HTTPS HEAD。离线、休眠或代理不可用时暂停。")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                card {
                    Toggle("系统通知", isOn: Binding(get: { center.journal.alerts }, set: { on in
                        Task { await center.setAlerts(on) }
                    })).disabled(center.requesting)
                    if center.permissionError { Text("通知未获授权或发送失败，请检查系统设置。").foregroundStyle(.orange) }
                    Toggle("恢复时通知", isOn: toggle(\.notifyRecovery)).disabled(!center.journal.alerts)
                    Toggle("连续两次 HTTPS 耗时 ≥ 1,500 ms 时通知", isOn: toggle(\.notifySlow)).disabled(!center.journal.alerts)
                    Text("全局代理不可用持续 15 秒后提醒，5 分钟内合并。唤醒后等待 20 秒。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                card {
                    Toggle("记录应用路由变化", isOn: toggle(\.trackRoutes))
                    Text("仅在可观察到路由时保存应用标识和变化类型，不保存节点名。关闭会清除这些记录。")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }.toggleStyle(.switch)
        }
    }
}
