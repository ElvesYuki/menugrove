import SwiftUI
import GroveCore

extension Color {
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
    static let grove = adaptive(0x006c58, 0x80dfc4)
    static let paper = adaptive(0xf1f5f4, 0x111817)
    static let surface = adaptive(0xffffff, 0x1c2624)
    static let mintWash = adaptive(0xd4f3e9, 0x15493e)
}

extension Policy {
    var tone: Color {
        switch self {
        case .automatic: .grove
        case .required: .adaptive(0x5e4ea2, 0xc5baff)
        case .standard: .adaptive(0x476075, 0xb6cbe0)
        }
    }
}

extension View {
    func groveSurface() -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return background(Color.surface, in: shape)
            .overlay { shape.strokeBorder(Color.primary.opacity(0.055)).allowsHitTesting(false) }
    }
}

struct GroveAction: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold))
            .lineLimit(1).minimumScaleFactor(0.84)
            .padding(.horizontal, 13).frame(height: 33)
            .foregroundStyle(primary ? Color.paper : .grove)
            .background(primary ? Color.grove : .mintWash, in: Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.78 : 1) : 0.48)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// Draw at the view's native resolution so both widths share the same landscape.
private struct Ridge: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let sun = CGRect(x: w * (w < 340 ? 0.745 : 0.71) - h * 0.16, y: h * 0.18, width: h * 0.32, height: h * 0.32)
            context.fill(Path(ellipseIn: sun), with: .color(.adaptive(0xfff4cc, 0xd7f8ee)))
            for layer in 0..<3 {
                let depth = CGFloat(layer)
                func ridge(_ x: CGFloat) -> CGFloat {
                    let t = x / w
                    return h * (1.31 - t * 0.94 + depth * 0.16 + 0.088 * sin(14 * t + depth * 2) + 0.028 * cos(34 * t))
                }
                let ink = [Color.adaptive(0x91cfc1,0x306964), .adaptive(0x55a89c,0x21514c), .adaptive(0x176e62,0x103631)][layer]
                var path = Path()
                path.move(to: CGPoint(x: 0, y: h))
                for x in stride(from: CGFloat.zero, through: w + 1, by: 1) {
                    path.addLine(to: CGPoint(x: x, y: ridge(x)))
                }
                path.addLine(to: CGPoint(x: w, y: h))
                path.closeSubpath()
                context.fill(path, with: .color(ink))
                guard layer > 0 else { continue }
                for i in 0...Int(w / 5) {
                    let x = w - CGFloat(i) * 5
                    let y = ridge(x) + 3
                    let height = (0.06 + 0.12 * abs(sin(CGFloat(i) * 17))) * h * depth * pow(x / w, 3)
                    var pine = Path()
                    for j in 0..<3 {
                        let top = y - height + CGFloat(j) * height * 0.24
                        let radius = height * (0.12 + 0.035 * CGFloat(j))
                        pine.move(to: CGPoint(x: x, y: top))
                        pine.addLine(to: CGPoint(x: x - radius, y: top + height * 0.54))
                        pine.addLine(to: CGPoint(x: x + radius, y: top + height * 0.54))
                        pine.closeSubpath()
                    }
                    context.fill(pine, with: .color(ink))
                }
            }
        }.accessibilityHidden(true)
    }
}

struct StatusBanner: View {
    @EnvironmentObject var model: Launcher
    var compact = false
    var narrow = false
    private var status: String {
        if model.needsRecovery { return L("等待恢复") }
        if model.offline { return L("网络不可用") }
        if model.reachable == nil { return L("正在检测") }
        if model.reachable != true { return L("代理不可用") }
        return model.confirmed ? L("协议已确认") : L("端口可达")
    }
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Circle().fill(model.offline ? .orange : model.reachable == nil ? Color.secondary : model.reachable == true ? .grove : .orange)
                        .frame(width: 9, height: 9).padding(4).background(Color.grove.opacity(0.1), in: Circle())
                    Text((model.prefs.apps.contains { $0.proxy != nil } ? L("全局 · ") : "") + status)
                        .lineLimit(1).minimumScaleFactor(0.8).layoutPriority(1)
                        .font(.system(size: compact ? 17 : 21, weight: .bold))
                    if model.resolved != nil && !narrow {
                        Text(model.detail).font(compact ? .caption : .callout).lineLimit(1).help(model.detail)
                    }
                }
                if !compact && model.reachable == true && !model.confirmed {
                    Text(L("仅 TCP 可达，代理协议未确认")).font(.caption)
                }
                Text(model.resolved.map { $0.kind.rawValue + "  " + $0.address } ?? model.detail)
                    .font(.system(size: compact ? 12 : 13, weight: .medium, design: .monospaced))
                    .lineLimit(1).truncationMode(.middle)
                    .help(model.resolved?.address ?? model.detail)
                if compact {
                    Button { model.diagnose() } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "gauge.with.dots.needle.50percent")
                            Text("chatgpt.com")
                            if let result = model.measurement {
                                Text(verbatim: "\(result.milliseconds) ms · HTTP \(result.status)").monospacedDigit()
                            } else {
                                Text(model.diagnosing ? L("测速中…") : model.diagnostic.isEmpty ? L("测速") : L("失败 · 重试"))
                            }
                        }.font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.85)
                    }
                    .buttonStyle(.plain)
                    .disabled(model.reachable != true || model.diagnosing)
                    .help(L("通过当前代理向 https://chatgpt.com/ 发送一次 HTTPS HEAD 请求，显示完整请求耗时"))
                }
            }.frame(maxWidth: compact ? (narrow ? 164 : 216) : 340, alignment: .leading)
            Spacer()
            Button { Task { await model.refresh() } } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 15, weight: .semibold))
                    .frame(width: 34, height: 34).background(Color.surface.opacity(0.94), in: Circle())
            }.buttonStyle(.plain).help(L("重新检测端口")).accessibilityLabel(L("重新检测端口"))
        }
        .foregroundStyle(Color.adaptive(0x063f37, 0xd6fff1))
        .padding(.horizontal, compact ? 16 : 22).frame(height: compact ? 86 : 106)
        .background {
            ZStack {
                LinearGradient(colors: [.adaptive(0xd5f4e8, 0x1a403b), .adaptive(0xb4e7df, 0x31615d)], startPoint: .leading, endPoint: .trailing)
                Ridge().mask(LinearGradient(stops: [.init(color: .clear, location: 0.39), .init(color: .black, location: 0.66)], startPoint: .leading, endPoint: .trailing))
            }
        }.clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
    }
}
