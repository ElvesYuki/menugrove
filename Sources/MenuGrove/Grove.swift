import SwiftUI
import GroveCore

@main
struct MenuGrove: App {
    @NSApplicationDelegateAdaptor(NotchController.self) private var controller
    var body: some Scene {
        Settings { EmptyView() }
    }
}

extension Policy {
    var symbol: String {
        switch self {
        case .automatic: "arrow.triangle.branch"
        case .required: "lock.shield"
        case .standard: "arrow.up.right"
        }
    }
}

struct Icon: View {
    let entry: Entry
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 48
        return cache
    }()

    static func invalidate() { cache.removeAllObjects() }

    private var icon: NSImage {
        let path = entry.url?.path ?? entry.path
        if let image = Self.cache.object(forKey: path as NSString) { return image }
        let image = NSWorkspace.shared.icon(forFile: path)
        Self.cache.setObject(image, forKey: path as NSString)
        return image
    }

    var body: some View {
        Image(nsImage: icon)
            .resizable().frame(width: 36, height: 36).accessibilityHidden(true)
    }
}

struct Feedback: View {
    @EnvironmentObject var model: Launcher
    var body: some View {
        if let error = model.storageError {
            VStack(alignment: .leading, spacing: 6) {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                HStack {
                    if model.needsRecovery {
                        if model.hasBackup {
                            Button(L("恢复备份")) { model.recover(fromBackup: true) }
                        }
                        Button(L("使用默认配置")) { model.recover(fromBackup: false) }
                    } else {
                        Button(L("重试保存")) { model.save() }
                    }
                }.controlSize(.small)
            }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        }
        if !model.message.isEmpty {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: "info.circle")
                Text(model.message).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(L("关闭提示"), systemImage: "xmark") { model.message = "" }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
            }.font(.callout).foregroundStyle(.secondary)
        }
    }
}

private struct LiveSpeed: View {
    let monitor: MonitorState
    let id: String
    var body: some View { AppSpeed(speed: monitor.apps[id]?.speed).fixedSize() }
}

private struct LaunchRow: View {
    @EnvironmentObject var model: Launcher
    @State private var hovered = false
    @State private var targeted = false
    let navigation: PanelNavigation
    let app: Entry
    let manage: () -> Void
    let launch: (Entry) -> Void
    var narrow = false

    var body: some View {
        let running = app.running != nil
        let detailed = model.options.detailed
        let selected = navigation.selection == app.id
        let pinned = model.options.pinned.contains(app.id)
        Button { launch(app) } label: {
            HStack(spacing: narrow ? 4 : 10) {
                Icon(entry: app)
                    .scaleEffect(detailed ? 1 : 0.82)
                    .overlay(alignment: .bottomTrailing) {
                        if pinned {
                            Image(systemName: "pin.fill").font(.caption2).foregroundStyle(Color.grove)
                                .padding(3).background(Color.surface, in: Circle())
                        }
                    }
                VStack(alignment: .leading, spacing: 3) {
                    Text(app.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if detailed && running {
                        RouteLabel(id: app.id, entry: app)
                    } else if detailed {
                        Label(app.policy.label, systemImage: app.policy.symbol)
                            .font(.caption.weight(.medium)).foregroundStyle(app.policy.tone)
                    }
                }
                Spacer(minLength: 0)
                if running && detailed {
                    LiveSpeed(monitor: model.monitor, id: app.id)
                }
                if model.launchingID == app.id {
                    ProgressView().controlSize(.small)
                } else {
                    HStack(spacing: 5) {
                        if !narrow { Image(systemName: running ? "macwindow.on.rectangle" : "arrow.up.right") }
                        Text(L("打开")).lineLimit(1)
                    }.fixedSize().font(.system(size: 12, weight: .medium))
                        .foregroundStyle(hovered || selected ? Color.grove : .secondary)
                        .padding(.vertical, 5).padding(.horizontal, narrow ? 4 : 7)
                        .background(Color.grove.opacity(hovered || selected ? 0.11 : 0), in: Capsule())
                }
            }
            .padding(.horizontal, 10).frame(height: detailed ? 58 : 42)
            .background(Color.grove.opacity(targeted ? 0.25 : selected ? 0.18 : hovered ? 0.10 : 0), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(model.launchingID != nil)
        .onHover { hovered = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(pinned ? L("已置顶") : "")
        .draggable(navigation.payload(for: app.id)) { Icon(entry: app) }
        .dropDestination(for: String.self) { items, _ in
            guard items.count == 1, let payload = items.first else { return false }
            return navigation.move(payload, onto: app.id, model: model)
        } isTargeted: { targeted = $0 }
        .contextMenu { AppActions(app: app, manage: manage, open: { launch(app) }) }
    }
}

struct Panel: View {
    @EnvironmentObject var model: Launcher
    let manage: () -> Void
    let launch: (Entry) -> Void
    var narrow = false
    @Bindable var navigation: PanelNavigation
    var rowLimit = 7
    @FocusState private var searching: Bool
    private var query: String { navigation.query }

    private func headerButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(nsImage: NSImage(systemSymbolName: symbol, accessibilityDescription: title)?
                .withSymbolConfiguration(.init(pointSize: 14, weight: .medium)) ?? NSImage())
                .renderingMode(.template)
                .foregroundStyle(Color.grove)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .help(title)
    }

    var body: some View {
        let apps = navigation.entries(model)
        let detailed = model.options.detailed
        VStack(spacing: 0) {
            HStack {
                GroveMark().frame(width: 28, height: 28)
                Text("MenuGrove").font(.system(size: 17, weight: .bold, design: .rounded))
                Spacer()
                HStack(spacing: 2) {
                    headerButton(L("添加应用…"), "plus") { model.choose() }.disabled(model.needsRecovery)
                    headerButton(L("管理应用与代理"), "slider.horizontal.3", action: manage)
                    headerButton(L("退出 MenuGrove"), "power") { NSApp.terminate(nil) }
                }
            }.frame(height: 28).padding(16)
            if detailed {
                StatusBanner(compact: true, narrow: narrow).padding(.horizontal, 12).padding(.bottom, 9)
                PanelTrend(state: model.monitor).padding(.horizontal, 20).padding(.bottom, 10)
            } else {
                HStack(spacing: 7) {
                    Circle().fill(model.reachable == true && !model.offline ? Color.grove : .orange).frame(width: 7, height: 7)
                    Text(model.offline ? L("网络不可用") : model.reachable == true ? L("全局端口可达") : model.reachable == false ? L("全局代理不可用") : L("正在检测"))
                    Spacer()
                    Text(model.resolved?.address ?? "").monospacedDigit().lineLimit(1).truncationMode(.middle)
                }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 20).padding(.bottom, 12)
            }

            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L("搜索应用"), text: $navigation.query).textFieldStyle(.plain).focused($searching)
                    .onSubmit { if !model.needsRecovery, let target = navigation.target(model) { launch(target) } }
                if !query.isEmpty {
                    Button(L("清空搜索"), systemImage: "xmark.circle.fill") { navigation.query = ""; searching = true }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }.disabled(model.needsRecovery).padding(.horizontal, 13).frame(height: 38)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(searching && !query.isEmpty ? Color.grove.opacity(0.55) : Color.white.opacity(0.06)) }
                .padding(.horizontal, 12)

            if model.needsRecovery {
                Color.clear.frame(height: 12)
            } else if apps.isEmpty {
                VStack(spacing: 9) {
                    Image(systemName: query.isEmpty ? "square.grid.2x2" : "magnifyingglass")
                        .font(.title).foregroundStyle(.secondary)
                    Text(query.isEmpty ? L("添加第一个应用") : L("没有匹配的应用")).font(.headline)
                    if query.isEmpty {
                        Button(L("选择应用…")) { model.choose() }
                    } else {
                        Button(L("清空搜索")) { navigation.query = ""; searching = true }.buttonStyle(.link)
                    }
                }.frame(height: 132)
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(apps) { app in
                                LaunchRow(navigation: navigation, app: app, manage: manage, launch: launch, narrow: narrow)
                                    .id(app.id)
                            }
                        }
                    }.frame(height: CGFloat(min(rowLimit, apps.count) * (detailed ? 58 : 42)))
                        .scrollDisabled(apps.count <= rowLimit)
                        .onChange(of: navigation.selection) { _, id in
                            if let id { reader.scrollTo(id) }
                        }
                        .onChange(of: query) { _, _ in
                            if let id = apps.first?.id { reader.scrollTo(id, anchor: .top) }
                        }
                }
                .padding(5).groveSurface().padding(12)
            }
            MonitorFooter(state: model.monitor) {
                model.managerPage = .monitor
                manage()
            }
            Feedback().padding(.horizontal, 16).padding(.bottom, model.message.isEmpty && model.storageError == nil ? 0 : 10)
        }.background(Color.black).tint(Color.grove)
        .onAppear { model.monitor.visibility(true); searching = true }
        .onDisappear { model.monitor.visibility(false) }
        .monitorRoutes().task { await model.refresh(fresh: false) }
    }
}
