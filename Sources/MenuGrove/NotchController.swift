import SwiftUI
import Combine

private final class NotchWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
}

// The neck stays at the hardware width. Its edges turn gradually into the panel shoulders.
private struct NotchShape: Shape {
    let neck: CGFloat
    let overlap: CGFloat

    func path(in rect: CGRect) -> Path {
        let left = rect.midX - neck / 2
        let right = rect.midX + neck / 2
        let y = overlap + 10
        let start = max(0, overlap - 9)
        let flare: CGFloat = 34
        let r: CGFloat = 28
        var p = Path()
        p.move(to: CGPoint(x: left, y: 0))
        p.addLine(to: CGPoint(x: right, y: 0))
        p.addLine(to: CGPoint(x: right, y: start))
        p.addCurve(to: CGPoint(x: right + flare, y: y),
                   control1: CGPoint(x: right, y: y - 2), control2: CGPoint(x: right + 10, y: y))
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
                   control1: CGPoint(x: left - 10, y: y), control2: CGPoint(x: left, y: y - 2))
        p.closeSubpath()
        return p
    }
}

private struct NotchContent: View {
    let neck: CGFloat
    let overlap: CGFloat
    let manage: () -> Void
    let resize: (CGSize) -> Void
    var body: some View {
        Panel(manage: manage)
            .padding(.top, overlap + 10)
            .padding(.bottom, 4)
            .background(Color.black)
            .clipShape(NotchShape(neck: neck, overlap: overlap))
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
        if panel != nil { dismiss(); return }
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
        let content = NotchContent(neck: right - left, overlap: overlap,
                                   manage: { [weak self] in self?.showManager() }, resize: resize)
        let host = NSHostingView(rootView: content.environmentObject(launcher))
        host.sizingOptions = []
        let size = host.fittingSize
        resize(size)
        host.frame = NSRect(origin: .zero, size: size)
        // Keep SwiftUI's scroll viewport at its final size throughout the reveal.
        let container = NSView(frame: host.frame)
        container.wantsLayer = true
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        window.contentView = container
        container.layoutSubtreeIfNeeded()
        reveal(container, neck: right - left, inset: overlap)
        window.makeKeyAndOrderFront(nil)
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            self?.dismiss()
        }
        local = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown {
                if event.keyCode == 53 { self.dismiss(); return nil }
            } else if event.window !== self.panel && event.window !== self.item?.button?.window {
                self.dismiss()
            }
            return event
        }
    }

    private func reveal(_ view: NSView, neck: CGFloat, inset: CGFloat) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let layer = view.layer else { return }
        let mask = CALayer()
        mask.backgroundColor = NSColor.black.cgColor
        mask.cornerRadius = 24
        mask.cornerCurve = .continuous
        let top: CGFloat = layer.isGeometryFlipped ? 0 : 1
        mask.anchorPoint = CGPoint(x: 0.5, y: top)
        mask.position = CGPoint(x: layer.bounds.midX, y: top * layer.bounds.height)
        mask.bounds = layer.bounds
        // The first beat widens from the camera. The lower edge follows, then settles.
        let size = layer.bounds.size
        let width = min(neck, size.width)
        let travel = size.height - inset
        let pop = CAKeyframeAnimation(keyPath: "bounds.size")
        pop.values = [
            CGSize(width: width, height: inset),
            CGSize(width: width + (size.width - width) * 0.63, height: inset + travel * 0.18),
            CGSize(width: size.width, height: inset + travel * 0.62),
            size,
            CGSize(width: size.width, height: size.height - 5),
            size
        ].map { NSValue(size: $0) }
        pop.keyTimes = [0, 0.16, 0.34, 0.65, 0.83, 1]
        pop.duration = 0.42
        pop.timingFunctions = [
            CAMediaTimingFunction(controlPoints: 0.35, 0, 0.65, 0.51),
            CAMediaTimingFunction(controlPoints: 0.30, 0.20, 0.60, 0.68),
            CAMediaTimingFunction(controlPoints: 0.27, 0.43, 0.50, 1),
            CAMediaTimingFunction(name: .easeInEaseOut),
            CAMediaTimingFunction(name: .easeInEaseOut)
        ]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak layer, weak mask] in
            guard let layer, let mask, layer.mask === mask else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.mask = nil
            CATransaction.commit()
        }
        layer.mask = mask
        mask.add(pop, forKey: "reveal")
        CATransaction.commit()
    }

    @objc private func dismiss() {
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
