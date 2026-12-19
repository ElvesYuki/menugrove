import SwiftUI

/// The app bundle and both in-app marks use the same 400-unit drawing.
struct GroveMark: View {
    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            context.scaleBy(x: side / 400, y: side / 400)

            let tile = Path(roundedRect: CGRect(x: 1, y: 1, width: 398, height: 398),
                            cornerRadius: 92, style: .continuous)
            context.fill(tile, with: .linearGradient(Gradient(colors: [
                Color(red: 0.24, green: 0.29, blue: 0.33),
                Color(red: 0.115, green: 0.15, blue: 0.18),
                Color(red: 0.065, green: 0.09, blue: 0.12)
            ]), startPoint: .zero, endPoint: CGPoint(x: 100, y: 360)))
            context.fill(tile, with: .radialGradient(Gradient(colors: [.white.opacity(0.32), .clear]),
                                                     center: CGPoint(x: 45, y: 0), startRadius: 0, endRadius: 230))
            context.stroke(tile, with: .linearGradient(Gradient(colors: [.white.opacity(0.65), .white.opacity(0.10),
                                                                         .black.opacity(0.5), .white.opacity(0.25)]),
                                                       startPoint: .zero, endPoint: CGPoint(x: 90, y: 400)), lineWidth: 4)

            let mint = Color(red: 0.29, green: 1, blue: 0.71)
            let cyan = Color(red: 0.22, green: 0.91, blue: 1)
            let green = Color(red: 0.01, green: 0.85, blue: 0.56)
            let blue = Color(red: 0, green: 0.67, blue: 1)

            // Recess the two upright ends under the diagonal folds.
            for right in [false, true] {
                let x: CGFloat = right ? 274 : 51
                let stem = Path(roundedRect: CGRect(x: x, y: 110, width: 75, height: 221),
                                cornerRadius: 17, style: .continuous)
                let colors = right ? [Color(red: 0, green: 0.29, blue: 0.75), blue, cyan] :
                                     [Color(red: 0, green: 0.50, blue: 0.34), green, mint]
                context.fill(stem, with: .linearGradient(Gradient(colors: colors),
                    startPoint: CGPoint(x: x, y: 170), endPoint: CGPoint(x: x + 105, y: 365)))
                context.stroke(stem, with: .color(.white.opacity(0.15)), lineWidth: 1.5)
            }

            var left = Path()
            left.move(to: CGPoint(x: 51, y: 174))
            left.addLine(to: CGPoint(x: 51, y: 111))
            left.addCurve(to: CGPoint(x: 117, y: 86), control1: CGPoint(x: 51, y: 75), control2: CGPoint(x: 94, y: 59))
            left.addLine(to: CGPoint(x: 211, y: 192))
            left.addLine(to: CGPoint(x: 174, y: 246))
            left.addLine(to: CGPoint(x: 126, y: 199))
            left.addLine(to: CGPoint(x: 87, y: 159))
            left.addCurve(to: CGPoint(x: 51, y: 174), control1: CGPoint(x: 74, y: 145), control2: CGPoint(x: 51, y: 151))
            left.closeSubpath()
            context.fill(left, with: .linearGradient(Gradient(colors: [.white, mint, green, Color(red: 0.02, green: 0.66, blue: 0.65)]),
                startPoint: CGPoint(x: 24, y: 45), endPoint: CGPoint(x: 213, y: 234)))

            context.stroke(left, with: .color(.white.opacity(0.23)), lineWidth: 1.5)

            var front = Path()
            front.move(to: CGPoint(x: 126, y: 199))
            front.addQuadCurve(to: CGPoint(x: 169, y: 198), control: CGPoint(x: 147, y: 220))
            front.addLine(to: CGPoint(x: 283, y: 86))
            front.addCurve(to: CGPoint(x: 349, y: 111), control1: CGPoint(x: 308, y: 59), control2: CGPoint(x: 349, y: 75))
            front.addQuadCurve(to: CGPoint(x: 337, y: 139), control: CGPoint(x: 349, y: 127))
            front.addLine(to: CGPoint(x: 228, y: 249))
            front.addQuadCurve(to: CGPoint(x: 172, y: 249), control: CGPoint(x: 200, y: 277))
            front.closeSubpath()
            context.fill(front, with: .linearGradient(Gradient(colors: [mint, cyan, blue]),
                startPoint: CGPoint(x: 132, y: 178), endPoint: CGPoint(x: 341, y: 185)))
            context.fill(front, with: .linearGradient(Gradient(colors: [.white.opacity(0.48), .clear,
                                                                        .black.opacity(0.10), .white.opacity(0.22)]),
                startPoint: CGPoint(x: 214, y: 150), endPoint: CGPoint(x: 266, y: 202)))
            context.stroke(front, with: .color(.white.opacity(0.23)), lineWidth: 1.5)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
