import AppKit
import DesignSystem
import SwiftUI

/// The app icon: a rounded board in accent with a spark of light at one corner, on the cream
/// background. Drawn as vector shapes and rendered into the asset catalog sizes.
public struct AppIconArtwork: View {
    public init() {}
    public var body: some View {
        Canvas { c, size in
            let u = size.width / 1024
            // macOS icon grid: 824 pt rounded square centred in 1024.
            let tile = CGRect(x: 100 * u, y: 100 * u, width: 824 * u, height: 824 * u)
            let tilePath = Path(roundedRect: tile, cornerRadius: 185 * u, style: .continuous)
            c.fill(tilePath, with: .color(ColorToken.background.light.swiftUI))
            c.stroke(tilePath, with: .color(ColorToken.ink.light.swiftUI), lineWidth: 18 * u)
            // board
            let board = CGRect(x: 230 * u, y: 330 * u, width: 520 * u, height: 420 * u)
            let boardPath = Path(roundedRect: board, cornerRadius: 70 * u, style: .continuous)
            c.fill(boardPath.offsetBy(dx: 26 * u, dy: 26 * u), with: .color(ColorToken.ink.light.swiftUI))
            c.fill(boardPath, with: .color(ColorToken.accent.light.swiftUI))
            c.stroke(boardPath, with: .color(ColorToken.ink.light.swiftUI), lineWidth: 26 * u)
            // a written stroke
            var stroke = Path()
            stroke.move(to: CGPoint(x: 320 * u, y: 600 * u))
            stroke.addCurve(to: CGPoint(x: 640 * u, y: 520 * u), control1: CGPoint(x: 420 * u, y: 470 * u), control2: CGPoint(x: 500 * u, y: 680 * u))
            c.stroke(stroke, with: .color(ColorToken.ink.light.swiftUI), style: StrokeStyle(lineWidth: 40 * u, lineCap: .round))
            // spark
            let spark = BrandMark().sparkPath(center: CGPoint(x: 735 * u, y: 330 * u), radius: 150 * u)
            c.fill(spark, with: .color(ColorToken.highlight.light.swiftUI))
            c.stroke(spark, with: .color(ColorToken.ink.light.swiftUI), style: StrokeStyle(lineWidth: 22 * u, lineJoin: .round))
        }
    }
}

extension RGBHex {
    var swiftUI: Color { Color(red: red, green: green, blue: blue) }
}

@MainActor
public enum AppIconRenderer {
    public static func writeIconSet(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var images: [[String: String]] = []
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let px = points * scale
                let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
                let renderer = ImageRenderer(content: AppIconArtwork().frame(width: CGFloat(px), height: CGFloat(px)))
                renderer.scale = 1
                if let cg = renderer.cgImage {
                    let rep = NSBitmapImageRep(cgImage: cg)
                    try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(name))
                }
                images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
            }
        }
        let contents: [String: Any] = ["images": images, "info": ["version": 1, "author": "xcode"]]
        if let data = try? JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: dir.appendingPathComponent("Contents.json"))
        }
    }
}
