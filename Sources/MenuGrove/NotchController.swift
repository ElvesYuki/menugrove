import SwiftUI
import Combine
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
                 .otherMouseDown, .otherMouseUp, .scrollWheel, .keyDown:
                return
            default: break
            }
        }
        super.sendEvent(event)
    }
}

// The neck stays at the hardware width. Its edges turn gradually into the panel shoulders.
private struct NotchShape: Shape {
    let neck: CGFloat
    let overlap: CGFloat
    let retracted: Bool

    func path(in rect: CGRect) -> Path {
        let left = rect.midX - neck / 2
        let right = rect.midX + neck / 2
        let y = overlap + 10
        let top = retracted ? y : 0
        let start = retracted ? y : max(0, overlap - 8)
        let bend = retracted ? y : y - 2
        let flare: CGFloat = 34
        let r: CGFloat = 28
        var p = Path()
        p.move(to: CGPoint(x: left, y: top))
        p.addLine(to: CGPoint(x: right, y: top))
        p.addLine(to: CGPoint(x: right, y: start))
        p.addCurve(to: CGPoint(x: right + flare, y: y),
                   control1: CGPoint(x: right, y: bend), control2: CGPoint(x: right + 10, y: y))
        p.addLine(to: CGPoint(x: rect.width - r, y: y))
        p.addQuadCurve(to: CGPoint(x: rect.width, y: y + r), control: CGPoint(x: rect.width, y: y))
        p.addLine(to: CGPoint(x: rect.width, y: rect.height - r))
        p.addQuadCurve(to: CGPoint(x: rect.width - r, y: rect.height), control: CGPoint(x: rect.width, y: rect.height))
        p.addLine(to: CGPoint(x: r, y: rect.height))
        p.addQuadCurve(to: CGPoint(x: 0, y: rect.height - r), control: CGPoint(x: 0, y: rect.height))
        p.addLine(to: CGPoint(x: 0, y: y + r))
        p.addQuadCurve(to: CGPoint(x: r, y: y), control: CGPoint(x: 0, y: y))
        p.addLine(to: CGPoint(x: left - flare, y: y))
        p.addCurve(to: CGPoint(x: left, y: start),
                   control1: CGPoint(x: left - 10, y: y), control2: CGPoint(x: left, y: bend))
        p.closeSubpath()
        return p
    }
}

// Only the black connector enters the camera area. Keep moving content below it.
private final class SlideViewport: NSView {
    let neck: CGFloat
    let overlap: CGFloat
    private let silhouette = CAShapeLayer()
    private var retracted = false

    private let connector = CALayer()

    init(frame: CGRect, neck: CGFloat, overlap: CGFloat) {
        self.overlap = overlap
        self.neck = neck
        super.init(frame: frame)
        wantsLayer = true
        layer?.mask = silhouette
        connector.backgroundColor = NSColor.black.cgColor
        connector.zPosition = 1
        layer?.addSublayer(connector)
    }

    required init?(coder: NSCoder) { nil }

    private var outline: CGPath {
        let shape = NotchShape(neck: neck, overlap: overlap, retracted: retracted).path(in: bounds)
        let flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: bounds.height)
        return layer?.isGeometryFlipped == true ? shape.cgPath : shape.applying(flip).cgPath
    }

    // Collapse the neck as the panel moves, including the content underneath it.
    func setRetracted(_ value: Bool, slideDuration: TimeInterval) {
        guard retracted != value else { return }
        let animation = CABasicAnimation(keyPath: "path")
        animation.fromValue = silhouette.presentation()?.path ?? silhouette.path
        retracted = value
        silhouette.path = outline
        animation.toValue = silhouette.path
        animation.duration = slideDuration * (value ? 0.80 : 0.45)
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        silhouette.add(animation, forKey: "neck")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        connector.frame = CGRect(x: 0, y: layer?.isGeometryFlipped == true ? 0 : bounds.height - overlap,
                                 width: bounds.width, height: overlap)
        silhouette.frame = bounds
        silhouette.path = outline
        CATransaction.commit()
    }
}

private struct NotchContent: View {
    let overlap: CGFloat
    let launch: (Entry) -> Void
    let manage: () -> Void
    let resize: (CGSize) -> Void
    var body: some View {
        Panel(manage: manage, launch: launch)
            .padding(.top, overlap + 10)
            .padding(.bottom, 4)
            .background(Color.black)
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { resize($0) }
            .environment(\.colorScheme, .dark)
    }
}

@MainActor
final class NotchController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let launcher = Launcher()
    private let meter = SystemMeter()
    private var subscription: AnyCancellable?
    private var item: NSStatusItem?
    private var panel: NotchWindow?
    private var closing = false
    private var transition = 0
    private var outside: Any?
    private var local: Any?
    private var manager: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item = status
        status.button?.target = self
        status.button?.action = #selector(toggle)
        status.button?.sendAction(on: .leftMouseDown)
        subscription = meter.$image.sink { [weak status] image in
            status?.button?.image = image
            status?.button?.setAccessibilityLabel(image.accessibilityDescription)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(dismiss),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc func toggle() {
        if let panel {
            if closing {
                slide(panel, opening: true)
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
        let content = NotchContent(overlap: overlap, launch: { [weak self, weak window] entry in
            guard let self, let window, self.panel === window, !window.moving else { return }
            let session = self.transition
            self.launcher.launch(entry) { [weak self] in
                guard let self, self.transition == session else { return }
                self.dismiss()
            }
        }, manage: { [weak self] in self?.showManager() }, resize: resize)
        let host = NSHostingView(rootView: content.environmentObject(launcher))
        host.sizingOptions = []
        let size = host.fittingSize
        resize(size)
        host.frame = NSRect(origin: .zero, size: size)
        // Keep SwiftUI's scroll viewport at its final size throughout the reveal.
        let container = SlideViewport(frame: host.frame, neck: right - left, overlap: overlap)
        host.autoresizingMask = [.width, .height]
        host.wantsLayer = true
        container.addSubview(host)
        window.contentView = container
        container.layoutSubtreeIfNeeded()
        slide(window, opening: true)
        window.makeKeyAndOrderFront(nil)
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            self?.dismiss()
        }
        local = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown {
                if event.window === self.panel, event.keyCode == 53 {
                    self.dismiss()
                    return nil
                }
            } else if event.window !== self.panel && event.window !== self.item?.button?.window {
                self.dismiss()
            }
            return event
        }
    }

    private func slide(_ window: NotchWindow, opening: Bool) {
        closing = !opening
        transition += 1
        let current = transition
        window.moving = true
        window.ignoresMouseEvents = closing
        guard let container = window.contentView as? SlideViewport, let viewport = container.layer,
              let body = window.contentView?.subviews.first?.layer,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            window.moving = false
            if closing { removePanel() }
            return
        }

        let hidden = (viewport.bounds.height - container.overlap) * (viewport.isGeometryFlipped ? -1 : 1)
        let key = "notchSlide"
        let from = body.animation(forKey: key) == nil ? (opening ? hidden : 0)
            : body.presentation()?.transform.m42 ?? body.transform.m42
        let to: CGFloat = opening ? 0 : hidden
        let motion = CAKeyframeAnimation(keyPath: "transform.translation.y")
        let distance = min(1, abs(to - from) / max(1, abs(hidden)))
        if opening {
            let recoil = min(4, abs(from) * 0.04) * (hidden < 0 ? -1 : 1)
            motion.values = [from, 0, recoil, 0]
            motion.keyTimes = [0, 0.66, 0.83, 1]
            motion.timingFunctions = [
                CAMediaTimingFunction(controlPoints: 0.22, 0.61, 0.36, 1),
                CAMediaTimingFunction(name: .easeInEaseOut),
                CAMediaTimingFunction(name: .easeInEaseOut)
            ]
            motion.duration = 0.40 * distance
        } else {
            motion.values = [from, to]
            motion.timingFunctions = [CAMediaTimingFunction(controlPoints: 0.4, 0, 0.8, 0.45)]
            motion.duration = 0.21 * distance
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self, weak window] in
            guard let self, self.transition == current else { return }
            if self.closing { self.removePanel() }
            else { window?.moving = false }
        }
        container.setRetracted(closing, slideDuration: motion.duration)
        body.transform = CATransform3DMakeTranslation(0, to, 0)
        body.add(motion, forKey: key)
        CATransaction.commit()
    }

    @objc private func dismiss() {
        guard let panel, !closing else { return }
        slide(panel, opening: false)
    }

    private func removePanel() {
        closing = false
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
            let host = NSHostingController(rootView: Manager().environmentObject(launcher))
            let window = NSWindow(contentViewController: host)
            window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.title = "MenuGrove · 管理应用"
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

    func windowWillClose(_ notification: Notification) { manager = nil }
}
