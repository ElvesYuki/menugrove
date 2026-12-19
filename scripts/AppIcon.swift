import AppKit
import SwiftUI

@main
struct AppIcon {
    @MainActor static func main() throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let icon = GroveMark()
            .frame(width: 824, height: 824)
            .shadow(color: .black.opacity(0.23), radius: 14, y: 11)
            .frame(width: 1024, height: 1024)
        let renderer = ImageRenderer(content: icon)
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let pixels = size * scale
                renderer.scale = CGFloat(pixels) / 1024
                guard let image = renderer.cgImage, image.width == pixels, image.height == pixels,
                      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
                else { throw CocoaError(.fileWriteUnknown) }
                let suffix = scale == 2 ? "@2x" : ""
                try png.write(to: directory.appending(path: "icon_\(size)x\(size)\(suffix).png"))
            }
        }
    }
}
