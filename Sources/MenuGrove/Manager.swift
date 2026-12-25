import SwiftUI
import GroveCore

struct Manager: View {
    @EnvironmentObject var model: Launcher
    @State private var targeted = false
    private var proxyTab: Bool { model.managerPage == .proxy }
    private var showingOverlay: Bool { !proxyTab && model.managerPage != .apps }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 12) {
                GroveMark().frame(width: 46, height: 46).padding(.bottom, 12)
                navigation("应用", "square.grid.2x2.fill", .apps)
                navigation("代理", "network", .proxy)
                navigation("监控", "chart.xyaxis.line", .monitor)
                navigation("网络", "waveform.path.ecg", .network)
                navigation("个性化", "paintpalette", .appearance)
                    .overlay(alignment: .topTrailing) {
                        if model.shortcutError != nil || model.displayError != nil {
                            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                                .allowsHitTesting(false)
                        }
                    }
                Spacer()
                UpdateControls()
                LoginItem().padding(.bottom, 22)
            }.frame(width: 92).padding(.top, 44)
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 16) {
                    StatusBanner()
                    ZStack(alignment: .top) {
                        applications.opacity(proxyTab ? 0 : 1).disabled(proxyTab).allowsHitTesting(!proxyTab).accessibilityHidden(proxyTab)
                        ProxyEditor().opacity(proxyTab ? 1 : 0).disabled(!proxyTab).allowsHitTesting(proxyTab).accessibilityHidden(!proxyTab)
                    }.disabled(model.needsRecovery).id(model.needsRecovery)
                }.disabled(showingOverlay).opacity(showingOverlay ? 0 : 1).accessibilityHidden(showingOverlay).allowsHitTesting(!showingOverlay)
                .overlay {
                    if model.managerPage == .monitor { MonitorView(state: model.monitor).disabled(model.needsRecovery) }
                    if model.managerPage == .network { NetworkView(center: model.network).disabled(model.needsRecovery) }
                    if model.managerPage == .appearance { Personalization() }
                }
                Feedback()
            }.padding(22).background(Color.paper, in: RoundedRectangle(cornerRadius: 26)).padding([.trailing, .bottom], 10)
        }.frame(width: 746).background(Color.surface).tint(Color.grove)
        .sheet(item: $model.inspector) { item in
            switch item {
            case .details(let app): AppInspector(app: app, edit: false)
            case .edit(let app): AppInspector(app: app, edit: true)
            case .presets: PresetManager()
            }
        }
        .onAppear { model.monitor.visibility(true) }
        .onDisappear { model.monitor.visibility(false) }
        .monitorRoutes().task { await model.refresh(fresh: false) }
    }

    private func navigation(_ title: String, _ symbol: String, _ tab: ManagerPage) -> some View {
        Button { model.managerPage = tab } label: {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 17, weight: .medium))
                    .frame(width: 58, height: 34).background(model.managerPage == tab ? Color.mintWash : .clear, in: Capsule())
                Text(title).font(.callout.weight(.medium))
            }.foregroundStyle(model.managerPage == tab ? Color.grove : .secondary).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(model.managerPage == tab ? .isSelected : [])
    }

    private var applications: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("我的应用").font(.system(size: 19, weight: .bold))
                Text("\(model.prefs.apps.count)").foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                Button("代理预设", systemImage: "square.stack.3d.up") { model.inspector = .presets }
                    .buttonStyle(.borderless)
                RouteSourceButton()
                Button("添加应用", systemImage: "plus") { model.choose() }
                    .buttonStyle(GroveAction(primary: true))
            }
            appList
            Label("代理不可用时，仅“代理必需”会阻止启动。新策略在应用完全退出后生效。", systemImage: "info.circle")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

        }
    }

    private var appList: some View {
        List {
            ForEach($model.prefs.apps) { $app in
                HStack(spacing: 10) {
                    Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary).help("拖动排序")
                    Icon(entry: app).overlay(alignment: .bottomTrailing) {
                        if model.options.pinned.contains(app.id) {
                            Image(systemName: "pin.fill").font(.caption).foregroundStyle(Color.grove)
                                .padding(3).background(Color.surface, in: Circle())
                        }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.title).font(.headline).lineLimit(1)
                        if app.running != nil {
                            RouteLabel(id: app.id, entry: app)
                        } else {
                            Text(app.path).font(.caption).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                        }
                    }.help(app.path)
                    Spacer()
                    Button { model.inspector = .details(app) } label: {
                        Label(model.prefs.sourceName(app), systemImage: "network").lineLimit(1)
                    }.buttonStyle(.borderless).frame(maxWidth: 104).help("连接详情与代理设置")
                    Menu {
                        Picker("启动策略", selection: $app.policy) {
                            ForEach(Policy.allCases, id: \.self) { policy in
                                Label(policy.label, systemImage: policy.symbol).tag(policy)
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: app.policy.symbol)
                            Text(app.policy.label)
                            Image(systemName: "chevron.down").font(.caption)
                        }.font(.callout.weight(.medium)).foregroundStyle(app.policy.tone)
                            .padding(.horizontal, 12).frame(height: 30)
                            .background(app.policy.tone.opacity(0.11), in: Capsule())
                    }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    Button("移除应用", systemImage: "minus.circle") {
                        model.prefs.apps.removeAll { $0.id == app.id }
                    }.labelStyle(.iconOnly).buttonStyle(.borderless).help("从列表移除，保留应用")
                }.padding(.vertical, 9).padding(.horizontal, 8)
                .contextMenu {
                    AppActions(app: app, manage: {}, open: { model.launch(app) {} })
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }.onMove { model.prefs.apps.move(fromOffsets: $0, toOffset: $1) }
        }
        .listStyle(.plain).scrollContentBackground(.hidden).frame(height: 270).padding(5).background(Color.surface)
        .overlay {
            if model.prefs.apps.isEmpty {
                ContentUnavailableView("还没有应用", systemImage: "square.grid.2x2",
                                       description: Text("将 .app 拖到这里，或点击上方的“添加应用”"))
                    .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(targeted ? Color.accentColor : Color.clear, lineWidth: targeted ? 2 : 1)
                .allowsHitTesting(false)
        }
        .dropDestination(for: URL.self) { urls, _ in
            urls.forEach(model.add)
            return !urls.isEmpty
        } isTargeted: { targeted = $0 }
    }
}
