import SwiftUI
import Combine
import UserNotifications
import GroveCore

private final class NotchWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    var cancel: (() -> Void)?
    var moving = true
    override func cancelOperation(_ sender: Any?) { cancel?() }

    // Consume clicks here instead of passing them through to the app behind us.
    override func sendEvent(_ event: NSEvent) {
        if moving {
            switch event.type {
            case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
                 .otherMouseDown, .otherMouseUp, .scrollWheel:
                return
            default: break
            }
        }
        super.sendEvent(event)
    }
}

// Keep the layout fixed. The shell and content share one top-centred animation.
private final class NotchViewport: NSView {
    static let shoulder: CGFloat = 12
    private let collapsed: CGSize
    private let silhouette = CAShapeLayer()
    private var expanded = false

    init(frame: CGRect, collapsed: CGSize) {
        self.collapsed = collapsed
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.mask = silhouette
    }

    required init?(coder: NSCoder) { nil }

    private func outline(_ progress: CGFloat) -> CGPath {
        let shoulder = Self.shoulder * progress
        let width = collapsed.width + (bounds.width - collapsed.width) * progress - 2 * shoulder
        let height = collapsed.height + (bounds.height - collapsed.height) * progress
        let x = (bounds.width - width) / 2
        let radius = min(height / 2, 10 + 20 * progress)
        var path = Path()
        path.move(to: CGPoint(x: x - shoulder, y: 0))
        path.addLine(to: CGPoint(x: x + width + shoulder, y: 0))
        path.addQuadCurve(to: CGPoint(x: x + width, y: shoulder), control: CGPoint(x: x + width, y: 0))
        path.addLine(to: CGPoint(x: x + width, y: height - radius))
        path.addQuadCurve(to: CGPoint(x: x + width - radius, y: height),
                          control: CGPoint(x: x + width, y: height))
        path.addLine(to: CGPoint(x: x + radius, y: height))
        path.addQuadCurve(to: CGPoint(x: x, y: height - radius), control: CGPoint(x: x, y: height))
        path.addLine(to: CGPoint(x: x, y: shoulder))
        path.addQuadCurve(to: CGPoint(x: x - shoulder, y: 0), control: CGPoint(x: x, y: 0))
        path.closeSubpath()
        let flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: bounds.height)
        return layer?.isGeometryFlipped == true ? path.cgPath : path.applying(flip).cgPath
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        silhouette.frame = bounds
        silhouette.path = outline(expanded ? 1 : 0)
        CATransaction.commit()
    }

    func animate(opening: Bool, completion: @escaping () -> Void) {
        guard let body = subviews.first?.layer else { completion(); return }
        let labels = subviews.dropFirst().first?.layer
        let labelOpacity = labels?.presentation()?.opacity ?? labels?.opacity ?? 0
        let visible = silhouette.presentation()?.path?.boundingBox.height
        let progress = visible.map { ($0 - collapsed.height) / max(1, bounds.height - collapsed.height) }
        let from = min(1, max(0, progress ?? (expanded ? 1 : 0)))
        expanded = opening
        let end: CGFloat = opening ? 1 : 0
        let distance = abs(end - from)
        let bounce = min(0.012, 4 / bounds.height) * distance
        let steps: [CGFloat] = opening ? [from, 1, 1 - bounce, 1] : [from, 0]
        let duration = (opening ? 0.36 : 0.23) * distance

        func animation(_ key: String, _ values: [Any]) -> CAKeyframeAnimation {
            let motion = CAKeyframeAnimation(keyPath: key)
            motion.values = values
            motion.keyTimes = opening ? [0, 0.68, 0.84, 1] : [0, 1]
            motion.duration = duration
            motion.timingFunctions = opening ? [
                CAMediaTimingFunction(controlPoints: 0.19, 0.64, 0.32, 1),
                CAMediaTimingFunction(name: .easeInEaseOut),
                CAMediaTimingFunction(name: .easeInEaseOut)
            ] : [CAMediaTimingFunction(controlPoints: 0.42, 0.04, 0.64, 0.96)]
            return motion
        }

        // Scale text and icons uniformly, keeping their top edge below the camera.
        func transform(_ t: CGFloat) -> CATransform3D {
            let scale = t + (1 - t) * collapsed.width / (bounds.width - 2 * Self.shoulder)
            let top = layer?.isGeometryFlipped == true ? 0.0 : 1.0
            var result = CATransform3DMakeScale(scale, scale, 1)
            result.m42 = (top - body.anchorPoint.y) * (bounds.height - collapsed.height) * (1 - scale)
            return result
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        silhouette.path = outline(end)
        body.transform = transform(end)
        body.opacity = Float(end)
        labels?.opacity = Float(end)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || duration < 0.01 {
            silhouette.removeAnimation(forKey: "notch")
            body.removeAnimation(forKey: "scale")
            body.removeAnimation(forKey: "fade")
            labels?.removeAnimation(forKey: "fade")
            CATransaction.commit()
            completion()
            return
        }
        CATransaction.setCompletionBlock(completion)
        if let labels {
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [labelOpacity, opening ? labelOpacity : 0, Float(end)]
            fade.keyTimes = opening ? [0, 0.4, 1] : [0, 0.25, 1]
            fade.duration = duration
            labels.add(fade, forKey: "fade")
        }
        silhouette.add(animation("path", steps.map(outline)), forKey: "notch")
        body.add(animation("transform", steps.map { NSValue(caTransform3D: transform($0)) }), forKey: "scale")
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = body.presentation()?.opacity ?? Float(from)
        fade.toValue = Float(end)
        fade.duration = duration * (opening ? 0.66 : 1)
        fade.timingFunction = CAMediaTimingFunction(name: opening ? .easeOut : .easeIn)
        body.add(fade, forKey: "fade")
        CATransaction.commit()
    }
}

private struct NotchIndicators: View {
    @ObservedObject var launcher: Launcher
    let side: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                Circle()
                    .fill(launcher.offline ? .orange : launcher.reachable == nil ? Color.secondary : launcher.reachable == true ? .grove : .orange)
                    .frame(width: 6, height: 6)
                if launcher.offline {
                    Text(L("无网络"))
                } else if let reachable = launcher.reachable {
                    Text(side >= 74 ? (reachable ? L("端口可达") : L("端口不可达")) : (reachable ? L("可达") : L("不可达")))
                } else {
                    Text(L("检测中"))
                }
            }
            .lineLimit(1).minimumScaleFactor(0.75).frame(width: side)
            Spacer(minLength: 0)
            Group {
                if let result = launcher.measurement {
                    Text(verbatim: "\(result.milliseconds) ms").minimumScaleFactor(0.8)
                        .help(launcher.diagnostic)
                } else if let endpoint = launcher.resolved {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 5) {
                            Text(endpoint.kind.rawValue).foregroundStyle(Color.grove)
                            Text(String(endpoint.port))
                        }.fixedSize()
                        Text(String(endpoint.port))
                    }
                } else {
                    Text("—")
                }
            }
            .frame(width: side - 12)
            .padding(.horizontal, 6)
        }
        .font(.system(size: 11, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(.white.opacity(0.9))
        .lineLimit(1)
        .environment(\.colorScheme, .dark)
    }
}

private struct NotchContent: View {
    let width: CGFloat
    let overlap: CGFloat
    let launch: (Entry) -> Void
    let manage: () -> Void
    let navigation: PanelNavigation
    let rowLimit: Int
    let resize: (CGSize) -> Void
    var body: some View {
        Panel(manage: manage, launch: launch, narrow: width < 365, navigation: navigation, rowLimit: rowLimit)
            .frame(width: width)
            .padding(.top, overlap + 10)
            .padding(.bottom, 4)
            .background(Color.black)
            .padding(.horizontal, NotchViewport.shoulder)
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { resize($0) }
            .environment(\.colorScheme, .dark)
    }
}

@MainActor
final class NotchController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let launcher = Launcher()
    private let hotKey = PanelHotKey()
    private let notificationDelegate = HealthNotificationDelegate()
    private lazy var health = NetworkHealth(launcher)
    private lazy var meter = SystemMeter(launcher: launcher)
    private var subscription: AnyCancellable?
    private var item: NSStatusItem?
    private var panel: NotchWindow?
    private var closing = false
    private var transition = 0
    private var outside: Any?
    private var local: Any?
    private var manager: NSWindow?

    func applicationWillTerminate(_ notification: Notification) {
        hotKey.stop()
        launcher.network.pause()
        launcher.monitor.flush()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item = status
        status.button?.target = self
        status.button?.action = #selector(toggle)
        status.button?.sendAction(on: .leftMouseDown)
        hotKey.toggle = { [weak self] in self?.toggle() }
        launcher.registerShortcut = { [weak self] in self?.hotKey.register($0) ?? false }
        launcher.applyShortcut()
        Updates.shared.start()
        if Bundle.main.bundleURL.pathExtension == "app", Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().delegate = notificationDelegate
        }
        health.start()
        let warning = launcher.$offline.combineLatest(launcher.$reachable)
            .map { offline, port -> String? in
                if offline { return L("网络不可用") }
                return port == false ? L("代理不可用，请检查代理客户端和端口") : nil
            }.removeDuplicates()
        subscription = meter.$image.combineLatest(Updates.shared.$available, warning)
            .sink { [weak status] image, version, alert in
                guard let button = status?.button else { return }
                let update = version.map { L("MenuGrove 新版 ") + $0 + L("，在管理窗口查看更新") }
                let notes = [alert, update].compactMap { $0 }
                button.title = (alert == nil ? "" : "⚠︎") + (version == nil ? "" : "•")
                button.imagePosition = notes.isEmpty ? .imageOnly : .imageLeft
                button.toolTip = notes.isEmpty ? nil : notes.joined(separator: " · ")
                button.image = image
                button.setAccessibilityLabel(([image.accessibilityDescription].compactMap { $0 } + notes).joined(separator: "，"))
            }
        NotificationCenter.default.addObserver(self, selector: #selector(dismiss),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc func toggle() {
        if let panel {
            if closing {
                animatePanel(panel, opening: true)
                panel.makeKeyAndOrderFront(nil)
            } else { dismiss() }
            return
        }
        guard let screen = NSScreen.screens.first(where: { $0.auxiliaryTopLeftArea != nil && $0.safeAreaInsets.top > 0 })
                ?? item?.button?.window?.screen ?? NSScreen.main else { return }
        let left = screen.auxiliaryTopLeftArea?.maxX ?? screen.frame.midX - 82
        let right = screen.auxiliaryTopRightArea?.minX ?? screen.frame.midX + 82
        let overlap = screen.safeAreaInsets.top
        let top = screen.frame.maxY
        let center = (left + right) / 2
        // Keep the meter clickable even when the menu bar is crowded.
        var width: CGFloat = 404
        if let button = item?.button, let statusWindow = button.window, statusWindow.screen == screen {
            let frame = statusWindow.convertToScreen(button.convert(button.bounds, to: nil))
            if frame.minX > center {
                width = min(width, max(300, 2 * floor(frame.minX - center - NotchViewport.shoulder - 6)))
            }
        }
        let window = NotchWindow(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel = window
        window.cancel = { [weak self] in self?.dismiss() }
        window.isReleasedWhenClosed = false
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.animationBehavior = .none
        window.hidesOnDeactivate = false
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.appearance = NSAppearance(named: .darkAqua)
        let resize: (CGSize) -> Void = { [weak window] size in
            guard size.height > 0 else { return }
            let frame = NSRect(x: center - size.width / 2, y: top - size.height, width: size.width, height: size.height)
            if window?.frame != frame {
                window?.setFrame(frame, display: true)
            }
        }
        let navigation = PanelNavigation()
        let detailed = launcher.options.detailed
        let room = screen.visibleFrame.height - (detailed ? 312 : 204)
        let limit = max(1, min(7, Int(room / (detailed ? 58 : 42))))
        let content = NotchContent(width: width, overlap: overlap, launch: { [weak self, weak window] entry in
            guard let self, let window, self.panel === window, !self.closing else { return }
            let session = self.transition
            self.launcher.launch(entry) { [weak self] in
                guard let self, self.transition == session else { return }
                self.dismiss()
            }
        }, manage: { [weak self] in self?.showManager() }, navigation: navigation, rowLimit: limit, resize: resize)
        let host = NSHostingView(rootView: content.environmentObject(launcher).environment(\.locale, AppLanguage.locale))
        let size = host.fittingSize
        host.sizingOptions = []
        resize(size)
        host.frame = NSRect(origin: .zero, size: size)
        // Keep SwiftUI's scroll viewport at its final size throughout the reveal.
        let container = NotchViewport(frame: host.frame, collapsed: CGSize(width: min(width, right - left), height: overlap))
        host.autoresizingMask = [.width, .height]
        host.wantsLayer = true
        container.addSubview(host)
        // Keep labels outside the physical camera even while the content scales.
        let side = (width - (right - left)) / 2
        if overlap >= 20, side >= 54 {
            let indicators = NSHostingView(rootView: NotchIndicators(launcher: launcher, side: side))
            indicators.sizingOptions = []
            indicators.wantsLayer = true
            indicators.layer?.opacity = 0
            indicators.frame = NSRect(x: NotchViewport.shoulder, y: size.height - overlap,
                                      width: width, height: overlap)
            indicators.autoresizingMask = [.minYMargin, .width]
            container.addSubview(indicators)
        }
        window.contentView = container
        container.layoutSubtreeIfNeeded()
        animatePanel(window, opening: true)
        window.makeKeyAndOrderFront(nil)
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            // macOS also reports the status item's click through the global monitor.
            // Let the button action handle it once, including mid-animation reversals.
            if event.type == .leftMouseDown, let bar = self?.item?.button?.window,
               bar.frame.contains(event.cgEvent?.unflippedLocation ?? NSEvent.mouseLocation) { return }
            self?.dismiss()
        }
        local = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown {
                guard let panel = self.panel, event.window === panel else { return event }
                if self.closing { return nil }
                if let editor = panel.firstResponder as? NSTextView, editor.hasMarkedText() { return event }
                if event.keyCode == 53 { self.dismiss(); return nil }
                if navigation.handle(event, model: self.launcher) { return nil }
            } else if event.window !== self.panel && event.window !== self.item?.button?.window {
                self.dismiss()
            }
            return event
        }
    }

    private func setSelected(_ selected: Bool) {
        guard let button = item?.button else { return }
        button.state = selected ? .on : .off
        button.wantsLayer = true
        button.layer?.cornerRadius = button.bounds.height / 2
        button.effectiveAppearance.performAsCurrentDrawingAppearance {
            button.layer?.backgroundColor = selected ? NSColor.labelColor.withAlphaComponent(0.14).cgColor : nil
        }
    }

    private func animatePanel(_ window: NotchWindow, opening: Bool) {
        closing = !opening
        setSelected(opening)
        transition += 1
        let current = transition
        window.moving = true
        window.ignoresMouseEvents = closing
        guard let container = window.contentView as? NotchViewport else {
            removePanel()
            return
        }
        container.animate(opening: opening) { [weak self, weak window] in
            guard let self, self.transition == current else { return }
            if self.closing { self.removePanel() }
            else { window?.moving = false }
        }
    }

    @objc private func dismiss() {
        guard let panel, !closing else { return }
        animatePanel(panel, opening: false)
    }

    private func removePanel() {
        closing = false
        setSelected(false)
        if let outside { NSEvent.removeMonitor(outside) }
        if let local { NSEvent.removeMonitor(local) }
        outside = nil
        local = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
    }

    private func showManager() {
        dismiss()
        if manager == nil {
            let host = NSHostingController(rootView: Manager().environmentObject(launcher).environment(\.locale, AppLanguage.locale))
            let window = NSWindow(contentViewController: host)
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.title = L("MenuGrove · 管理应用")
            window.isReleasedWhenClosed = false
            window.delegate = self
            let size = host.view.fittingSize
            window.setContentSize(size)
            if let area = NSScreen.main?.visibleFrame {
                window.setFrameOrigin(NSPoint(x: area.midX - window.frame.width / 2,
                                              y: area.midY - window.frame.height / 2))
            }
            manager = window
        }
        NSApp.activate(ignoringOtherApps: true)
        manager?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { launcher.inspector = nil; manager = nil }
}


// Keep explicitly enabled reminders visible while the manager is frontmost.
private final class HealthNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }
}
