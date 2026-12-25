import GroveCore
import Combine
import Sparkle
import SwiftUI

@MainActor
final class Updates: NSObject, ObservableObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    static let shared = Updates()
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
    private var observers = Set<AnyCancellable>()
    @Published private(set) var available: String?
    @Published private(set) var automatic = false
    @Published private(set) var canCheck = false
    @Published private(set) var failed = false

    func start() {
        guard Bundle.main.bundleURL.pathExtension == "app",
              Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil else {
            failed = true
            return
        }
        let updater = controller.updater
        do { try updater.start() }
        catch { failed = true; return }
        updater.publisher(for: \.canCheckForUpdates)
            .sink { [weak self] in self?.canCheck = $0 }.store(in: &observers)
        updater.publisher(for: \.automaticallyChecksForUpdates)
            .sink { [weak self] in self?.automatic = $0 }.store(in: &observers)
    }

    func setAutomatic(_ enabled: Bool) {
        controller.updater.automaticallyChecksForUpdates = enabled
    }

    func check() {
        guard canCheck else { return }
        NSApp.activate(ignoringOtherApps: true)
        controller.updater.checkForUpdates()
    }

    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem,
                                                             andInImmediateFocus immediateFocus: Bool) -> Bool {
        let version = update.displayVersionString
        DispatchQueue.main.async { self.available = version }
        return immediateFocus
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        DispatchQueue.main.async { self.available = nil }
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        available = nil
    }
}

struct UpdateControls: View {
    @ObservedObject private var updates = Updates.shared
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    var body: some View {
        VStack(spacing: 7) {
            if let next = updates.available {
                Text(L("新版 ") + next).foregroundStyle(Color.grove).lineLimit(1)
            }
            if updates.failed {
                Link(L("下载更新"), destination: URL(string: "https://github.com/ElvesYuki/menugrove/releases/latest")!)
                    .help(L("更新组件无法启动，请从 GitHub 下载完整安装包"))
            } else {
                Button(updates.available == nil ? L("检查更新") : L("查看更新"), action: updates.check)
                    .buttonStyle(.link).disabled(!updates.canCheck)
                Toggle(L("自动检查"), isOn: Binding(get: { updates.automatic }, set: { updates.setAutomatic($0) }))
                    .toggleStyle(.checkbox).controlSize(.small)
                    .help(L("每天向 GitHub 检查一次更新，安装前会询问你"))
            }
            Text("v" + (version ?? "—")).monospacedDigit().foregroundStyle(.secondary)
        }.font(.caption)
    }
}
