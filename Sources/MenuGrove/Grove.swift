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
    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: entry.url?.path ?? entry.path))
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
                            Button("恢复备份") { model.recover(fromBackup: true) }
                        }
                        Button("使用默认配置") { model.recover(fromBackup: false) }
                    } else {
                        Button("重试保存") { model.save() }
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
                Button("关闭提示", systemImage: "xmark") { model.message = "" }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
            }.font(.callout).foregroundStyle(.secondary)
        }
    }
}

private struct LaunchRow: View {
    @EnvironmentObject var model: Launcher
    @State private var hovered = false
    let app: Entry
    let manage: () -> Void
    let launch: (Entry) -> Void
    var narrow = false

    var body: some View {
        let running = app.running != nil
        Button { launch(app) } label: {
            HStack(spacing: narrow ? 4 : 10) {
                Icon(entry: app)
                VStack(alignment: .leading, spacing: 3) {
                    Text(app.title).font(.headline).lineLimit(1)
                    if running {
                        RouteLabel(id: app.id)
                    } else {
                        Label(app.policy.label, systemImage: app.policy.symbol)
                            .font(.caption.weight(.medium)).foregroundStyle(app.policy.tone)
                    }
                }
                Spacer(minLength: 0)
                if running {
                    AppSpeed(speed: model.monitor.apps[app.id]?.speed).fixedSize()
                }
                if model.launchingID == app.id {
                    ProgressView().controlSize(.small)
                } else {
                    HStack(spacing: 5) {
                        if !narrow { Image(systemName: running ? "macwindow.on.rectangle" : "arrow.up.right") }
                        Text("打开")
                    }.fixedSize()
                        .font(.callout).foregroundStyle(hovered ? Color.grove : .secondary)
                }
            }
            .padding(.horizontal, 10).frame(height: 58)
            .background(Color.grove.opacity(hovered ? 0.10 : 0), in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(model.launchingID != nil)
        .onHover { hovered = $0 }
        .contextMenu { AppActions(app: app, manage: manage, open: { launch(app) }) }
    }
}

struct Panel: View {
    @EnvironmentObject var model: Launcher
    let manage: () -> Void
    let launch: (Entry) -> Void
    var narrow = false
    @State private var query = ""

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
        let apps = model.prefs.apps.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
        VStack(spacing: 0) {
            HStack {
                GroveMark().frame(width: 28, height: 28)
                Text("MenuGrove").font(.system(size: 17, weight: .bold, design: .rounded))
                Spacer()
                HStack(spacing: 2) {
                    headerButton("添加应用…", "plus") { model.choose() }.disabled(model.needsRecovery)
                    headerButton("管理应用与代理", "slider.horizontal.3", action: manage)
                    headerButton("退出 MenuGrove", "power") { NSApp.terminate(nil) }
                }
            }.frame(height: 28).padding(16)
            StatusBanner(compact: true, narrow: narrow).padding(.horizontal, 12).padding(.bottom, 12)

            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索应用", text: $query).textFieldStyle(.plain)
                    .onSubmit { if !model.needsRecovery, let first = apps.first { launch(first) } }
                if !query.isEmpty {
                    Button("清空搜索", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }.disabled(model.needsRecovery).padding(11).background(Color.surface, in: Capsule())
                .padding(.horizontal, 14)

            if model.needsRecovery {
                Color.clear.frame(height: 12)
            } else if apps.isEmpty {
                VStack(spacing: 9) {
                    Image(systemName: query.isEmpty ? "square.grid.2x2" : "magnifyingglass")
                        .font(.title).foregroundStyle(.secondary)
                    Text(query.isEmpty ? "添加第一个应用" : "没有匹配的应用").font(.headline)
                    if query.isEmpty {
                        Button("选择应用…") { model.choose() }
                    } else {
                        Button("清空搜索") { query = "" }.buttonStyle(.link)
                    }
                }.frame(height: 132)
            } else {
                Group {
                    if apps.count <= 7 {
                        VStack(spacing: 0) {
                            ForEach(apps) { LaunchRow(app: $0, manage: manage, launch: launch, narrow: narrow) }
                        }
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(apps) { LaunchRow(app: $0, manage: manage, launch: launch, narrow: narrow) }
                            }
                        }.frame(height: 7 * 58)
                    }
                }
                .padding(5).background(Color.surface, in: RoundedRectangle(cornerRadius: 18)).padding(12)
            }
            MonitorFooter(state: model.monitor) {
                model.managerPage = .monitor
                manage()
            }
            Feedback().padding(.horizontal, 16).padding(.bottom, model.message.isEmpty && model.storageError == nil ? 0 : 10)
        }.background(Color.black).tint(Color.grove)
        .onAppear { model.monitor.visibility(true) }
        .onDisappear { model.monitor.visibility(false) }
        .monitorRoutes().task { await model.refresh(fresh: false) }
    }
}
