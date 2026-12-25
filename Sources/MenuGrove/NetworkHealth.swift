import GroveCore
import AppKit
import Combine
import Network
import SystemConfiguration

// Path updates cover route changes. AirPort can change while the default
// interface stays en0. Subscribe to changes only, without reading SSIDs.
private let interfaceChanged = Notification.Name("MenuGrove.interfaceChanged")

@MainActor
final class NetworkHealth {
    private let path = NWPathMonitor()
    private var observations = Set<AnyCancellable>()
    private var polling: Task<Void, Never>?
    private var pending: Task<Void, Never>?
    private var asleep = false
    private let launcher: Launcher

    init(_ launcher: Launcher) {
        self.launcher = launcher
    }

    func start() {
        guard polling == nil else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.publisher(for: NSWorkspace.willSleepNotification)
            .sink { [weak self] _ in self?.sleep() }.store(in: &observations)
        workspace.publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in self?.wake() }.store(in: &observations)
        NotificationCenter.default.publisher(for: interfaceChanged)
            .sink { [weak self] _ in self?.interfaceDidChange() }.store(in: &observations)

        let store = SCDynamicStoreCreate(nil, "MenuGrove" as CFString, { _, _, _ in
            NotificationCenter.default.post(name: interfaceChanged, object: nil)
        }, nil)
        if let store {
            let patterns = ["State:/Network/Interface/[^/]+/AirPort", "State:/Network/Global/Proxies"]
            if SCDynamicStoreSetNotificationKeys(store, nil, patterns as CFArray),
               SCDynamicStoreSetDispatchQueue(store, .main) {
                AnyCancellable { SCDynamicStoreSetDispatchQueue(store, nil) }.store(in: &observations)
            }
        }
        path.pathUpdateHandler = { [weak self] path in
            let offline = path.status == .unsatisfied
            let label = offline ? L("离线") : path.status != .satisfied ? L("等待连接") :
                path.usesInterfaceType(.wifi) ? "Wi-Fi" : path.usesInterfaceType(.wiredEthernet) ? L("以太网") :
                path.usesInterfaceType(.cellular) ? L("蜂窝网络") : L("其他网络")
            Task { @MainActor in self?.pathChanged(offline: offline, label: label) }
        }
        path.start(queue: .main)
        polling = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(5), tolerance: .milliseconds(500)) }
                catch { return }
                guard let self else { return }
                if !self.asleep && self.pending == nil {
                    await self.launcher.checkHealth()
                    self.launcher.network.tick(self.launcher)
                }
            }
        }
    }

    func sleep() {
        launcher.network.pause(sleep: true)
        asleep = true
        pending?.cancel()
        pending = nil
        launcher.resetNetwork()
    }

    func wake() {
        launcher.network.wake()
        asleep = false
        scheduleCheck()
    }

    private func interfaceDidChange() {
        guard !asleep else { return }
        launcher.network.path(offline: launcher.offline, label: launcher.network.pathLabel)
        scheduleCheck()
    }

    func pathChanged(offline: Bool, label: String = L("网络")) {
        launcher.network.path(offline: offline, label: label)
        launcher.offline = offline
        scheduleCheck()
    }

    private func scheduleCheck() {
        guard !asleep else { return }
        launcher.resetNetwork()
        pending?.cancel()
        pending = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(700)) } catch { return }
            guard let self else { return }
            self.pending = nil
            await self.launcher.refresh()
        }
    }

    deinit {
        pending?.cancel()
        polling?.cancel()
        path.cancel()
    }
}

// An open TCP port can outlive the proxy protocol or its controller.
// Keep the observed listener state separate from the discovery result.
struct ListenerState {
    private var available = false

    mutating func record(_ current: Bool) -> Bool {
        defer { available = current }
        return current != available
    }
}

struct HTTPSMeasurement: Equatable, Sendable {
    let status: Int
    let milliseconds: Int

    init(status: Int, elapsed: Duration) {
        self.status = status
        let parts = elapsed.components
        milliseconds = max(1, Int(parts.seconds * 1000 + parts.attoseconds / 1_000_000_000_000_000))
    }
}
