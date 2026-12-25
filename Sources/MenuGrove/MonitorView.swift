import Charts
import GroveCore
import SwiftUI

enum ManagerPage { case apps, proxy, monitor, network, appearance }

private enum Ranking: String, CaseIterable {
    case rate = "网速", volume = "今日流量", cpu = "CPU", memory = "内存"
}

private func volume(_ bytes: UInt64?) -> String {
    guard let bytes else { return "—" }
    if bytes == 0 { return "0 B" }
    return Int64(clamping: bytes).formatted(.byteCount(style: .decimal).locale(AppLanguage.locale))
}

private func rate(_ bytes: UInt64?) -> String {
    bytes.map(Traffic.displayRate) ?? "—"
}

private func cpuLabel(_ value: Double?) -> String {
    value.map { String(format: "%.1f%%", locale: AppLanguage.locale, $0) } ?? "—"
}

struct AppSpeed: View {
    let speed: Traffic?
    var body: some View {
        VStack(spacing: 1) {
            row("↓", speed?.received, .grove)
            row("↑", speed?.sent, .secondary)
        }.font(.system(size: 10, weight: .medium, design: .rounded)).monospacedDigit()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L("下载 {0}，上传 {1}", rate(speed?.received), rate(speed?.sent)))
    }

    private func row(_ arrow: String, _ bytes: UInt64?, _ color: Color) -> some View {
        HStack(spacing: 3) {
            Text(arrow).frame(width: 10)
            Text(rate(bytes)).frame(width: 45, alignment: .leading)
        }.foregroundStyle(color).lineLimit(1)
    }
}

private extension Array where Element == SpeedPoint {
    var windowSeconds: Int {
        guard let first, let last else { return 10 }
        return Swift.min(60, Swift.max(10, Int(ceil(last.time.timeIntervalSince(first.time) / 10)) * 10))
    }
}

struct SpeedChart: View {
    let points: [SpeedPoint]
    var body: some View {
        let end = points.last?.time ?? Date()
        let time = L("时间"), down = L("下载"), up = L("上传"), direction = L("方向")
        Chart(points) { point in
            AreaMark(x: .value(time, point.time), y: .value(down, Double(point.speed.received)))
                .foregroundStyle(LinearGradient(colors: [Color.grove.opacity(0.23), .clear], startPoint: .top, endPoint: .bottom))
            LineMark(x: .value(time, point.time), y: .value(down, Double(point.speed.received)),
                     series: .value(direction, down)).foregroundStyle(Color.grove)
                .lineStyle(StrokeStyle(lineWidth: 1.7, lineJoin: .round))
            LineMark(x: .value(time, point.time), y: .value(up, Double(point.speed.sent)),
                     series: .value(direction, up)).foregroundStyle(Color.orange)
                .lineStyle(StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }
        .chartXAxis(.hidden).chartYAxis(.hidden)
        .chartXScale(domain: end.addingTimeInterval(-Double(points.windowSeconds))...end)
        .chartYScale(domain: 0...Double(max(1, points.map { max($0.speed.received, $0.speed.sent) }.max() ?? 0)))
        .overlay {
            if points.count < 2 { Text(L("等待采样")).font(.caption).foregroundStyle(.secondary) }
        }
        .accessibilityLabel(L("最近 {0} 秒收发速度", points.windowSeconds))
    }
}

struct MonitorSummary: View {
    let state: MonitorState
    let id: String

    var body: some View {
        let app = state.apps[id]
        let points = state.appHistory[id] ?? []
        let today = state.today.apps[id]?.traffic
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("CPU  " + cpuLabel(app?.cpu))
                Spacer()
                Text(L("内存  ") + volume(app?.memory))
            }
            HStack {
                Text("↓ " + rate(app?.speed?.received)).foregroundStyle(Color.grove)
                Text("↑ " + rate(app?.speed?.sent)).foregroundStyle(.orange)
                Spacer()
                Text(L("近 {0} 秒", points.windowSeconds)).foregroundStyle(.secondary)
            }
            SpeedChart(points: points).frame(height: 38)
            HStack {
                Text(L("今日下载 ") + volume(today?.received))
                Spacer()
                Text(L("今日上传 ") + volume(today?.sent))
            }
        }.font(.callout.monospacedDigit())
    }
}

struct MonitorFooter: View {
    let state: MonitorState
    let open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                Image(systemName: "chart.xyaxis.line").foregroundStyle(Color.grove)
                Text(L("今日流量"))
                Text(volume(state.today.system?.traffic.total)).monospacedDigit()
                Spacer()
                Text(L("监控"))
                Image(systemName: "chevron.right")
            }.font(.callout.weight(.medium)).foregroundStyle(.secondary)
                .padding(.horizontal, 19).padding(.bottom, 12).contentShape(Rectangle())
        }.buttonStyle(.plain).help(L("查看整机流量与应用监控"))
    }
}

struct MonitorView: View {
    @EnvironmentObject var model: Launcher
    let state: MonitorState
    @State private var order = Ranking.rate

    private func score(_ app: Entry) -> Double {
        let sample = state.apps[app.id]
        switch order {
        case .rate: return sample?.speed.map { Double($0.total) } ?? -1
        case .volume: return state.today.apps[app.id].map { Double($0.traffic.total) } ?? -1
        case .cpu: return sample?.cpu ?? -1
        case .memory: return sample.map { Double($0.memory) } ?? -1
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(L("实时监控")).font(.system(size: 19, weight: .bold))
                Spacer()
                Text(L("整机")).foregroundStyle(.secondary)
                Text("CPU " + (state.cpu.map { "\($0)%" } ?? "—"))
                Text(L("内存 ") + (state.memory.map { "\($0)%" } ?? "—"))
            }.font(.callout.monospacedDigit())
            overview
            HStack {
                Text(L("应用排行")).font(.headline)
                Spacer()
                Picker(L("排序"), selection: $order) {
                    ForEach(Ranking.allCases, id: \.self) { Text(L($0.rawValue)).tag($0) }
                }.labelsHidden().pickerStyle(.segmented).frame(width: 284)
            }
            VStack(spacing: 6) {
                HStack {
                    Text(L("应用"))
                    Spacer()
                    Text(L("下载 / 上传")).frame(width: 80)
                    Text(L("今日流量")).frame(width: 90, alignment: .trailing)
                    Text("CPU").frame(width: 66, alignment: .trailing)
                    Text(L("内存")).frame(width: 84, alignment: .trailing)
                }.font(.caption).foregroundStyle(.secondary)
                Divider()
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.prefs.apps.sorted { score($0) > score($1) }) { app in
                            row(app)
                        }
                    }
                }.overlay {
                    if model.prefs.apps.isEmpty {
                        Text(L("在「应用」页添加要监控的应用")).foregroundStyle(.secondary)
                    }
                }
            }.padding(14).groveSurface()
            Text(state.saveFailed ? L("今日流量暂时无法保存，稍后自动重试。") :
                 L("仅统计运行期间观察到的增量。应用含包内子进程和本机代理连接，不计入整机合计。— 表示暂无数据。"))
                .foregroundStyle(state.saveFailed ? Color.orange : .secondary).font(.caption)
                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var overview: some View {
        let today = state.today.system?.traffic
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("↓ " + rate(state.speed?.received)).foregroundStyle(Color.grove)
                Text("↑ " + rate(state.speed?.sent)).foregroundStyle(.orange)
                Spacer()
                Text(L("近 {0} 秒", state.history.windowSeconds)).font(.caption).foregroundStyle(.secondary)
            }.font(.system(size: 16, weight: .semibold, design: .rounded))
            SpeedChart(points: state.history).frame(height: 74)
            HStack {
                Text(L("今日流量")).foregroundStyle(.secondary)
                Text(volume(today?.total)).bold()
                Spacer()
                Text(L("下载 ") + volume(today?.received))
                Text(L("上传 ") + volume(today?.sent))
            }.font(.callout)
        }.monospacedDigit().padding(16).groveSurface()
    }

    private func row(_ app: Entry) -> some View {
        let sample = state.apps[app.id]
        return Button { model.inspector = .details(app) } label: {
            HStack {
                Icon(entry: app).scaleEffect(0.78)
                Text(app.title).lineLimit(1).fontWeight(.medium)
                Spacer()
                AppSpeed(speed: sample?.speed).frame(width: 80)
                Text(volume(state.today.apps[app.id]?.traffic.total)).frame(width: 90, alignment: .trailing)
                Text(cpuLabel(sample?.cpu)).frame(width: 66, alignment: .trailing)
                Text(volume(sample?.memory)).frame(width: 84, alignment: .trailing)
            }.font(.callout.monospacedDigit()).frame(height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).help(L("查看连接和资源用量。CPU 以一个逻辑核心为 100%。"))
    }
}

struct PanelTrend: View {
    let state: MonitorState

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("↓ " + rate(state.speed?.received)).foregroundStyle(Color.grove)
                Text("↑ " + rate(state.speed?.sent)).foregroundStyle(.orange)
            }.font(.caption.monospacedDigit().weight(.medium)).frame(width: 68, alignment: .leading)
            SpeedChart(points: state.history).frame(height: 26)
            Text(L("{0} 秒", state.history.windowSeconds)).font(.caption2).foregroundStyle(.secondary)
        }.help(L("整机网速趋势，绿色为下载，橙色为上传"))
    }
}
