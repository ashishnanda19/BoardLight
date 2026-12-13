import AppKit
import CoreImage
import CoreText
import DesignSystem
import Library

/// Text and shapes drawn over the video. Each picture is made once and reused.
final class Overlays: @unchecked Sendable {
    private var cache: [String: CIImage] = [:]
    private let lock = NSLock()

    init() { FontRegistry.registerAll() }

    private func cached(_ key: String, _ make: () -> CIImage) -> CIImage {
        lock.lock(); defer { lock.unlock() }
        if let image = cache[key] { return image }
        // Captions come and go, so old ones needn't be kept for a whole class.
        if cache.count > 200 { cache = [:] }
        let image = make()
        cache[key] = image
        return image
    }

    private static func draw(width: CGFloat, height: CGFloat, _ body: (CGContext) -> Void) -> CIImage {
        let w = max(1, Int(width.rounded(.up))), h = max(1, Int(height.rounded(.up)))
        let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        body(context)
        return CIImage(cgImage: context.makeImage()!)
    }

    private static func line(_ text: String, _ face: FontFace, _ size: CGFloat, _ color: ColorToken,
                             stroke: CGFloat = 0, strokeColor: ColorToken = .captionOutline) -> CTLine {
        var attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont(name: face.rawValue, size: size) ?? .boldSystemFont(ofSize: size),
            .foregroundColor: color.nsColor,
        ]
        if stroke > 0 {
            attributes[.strokeColor] = strokeColor.nsColor
            attributes[.strokeWidth] = stroke // positive: outline only
        }
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    }

    private static func width(_ line: CTLine) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    /// Words wrapped into rows no wider than `limit`, as word indices.
    private static func rows(_ widths: [CGFloat], space: CGFloat, limit: CGFloat) -> [[Int]] {
        var rows: [[Int]] = [[]]
        var used: CGFloat = 0
        for (i, width) in widths.enumerated() {
            if !rows[rows.count - 1].isEmpty, used + space + width > limit {
                rows.append([])
                used = 0
            }
            used += (rows[rows.count - 1].isEmpty ? 0 : space) + width
            rows[rows.count - 1].append(i)
        }
        return rows
    }

    /// White words with a dark outline; the word being said sits on yellow.
    func caption(_ words: [String], current: Int, size: CGFloat, maximumWidth: CGFloat) -> CIImage {
        cached("caption \(size) \(current) \(words.joined(separator: " "))") {
            let filled = words.map { Self.line($0, .bricolageExtraBold, size, .captionText) }
            let outlined = words.map { Self.line($0, .bricolageExtraBold, size, .captionText, stroke: 16) }
            let widths = filled.map(Self.width)
            let space = size * 0.3, pad = size * 0.3, rowHeight = size * 1.45
            let rows = Self.rows(widths, space: space, limit: maximumWidth - 2 * pad)
            let rowWidths = rows.map { row in row.map { widths[$0] }.reduce(0, +) + space * CGFloat(row.count - 1) }
            let width = (rowWidths.max() ?? 0) + 2 * pad
            let height = rowHeight * CGFloat(rows.count) + pad

            return Self.draw(width: width, height: height) { context in
                for (r, row) in rows.enumerated() {
                    var x = (width - rowWidths[r]) / 2
                    let baseline = height - pad / 2 - rowHeight * CGFloat(r) - size * 1.02
                    for i in row {
                        if i == current {
                            let box = CGRect(x: x - size * 0.14, y: baseline - size * 0.3, width: widths[i] + size * 0.28, height: size * 1.32)
                            context.setFillColor(ColorToken.highlight.nsColor.cgColor)
                            context.addPath(CGPath(roundedRect: box, cornerWidth: size * 0.2, cornerHeight: size * 0.2, transform: nil))
                            context.fillPath()
                        }
                        for text in [outlined[i], filled[i]] {
                            context.textPosition = CGPoint(x: x, y: baseline)
                            CTLineDraw(text, context)
                        }
                        x += widths[i] + space
                    }
                }
            }
        }
    }

    /// A small card with a border: the title card, the speed chip and the watermark.
    func card(_ text: String, size: CGFloat, fill: ColorToken, maximumWidth: CGFloat) -> CIImage {
        cached("card \(size) \(fill.rawValue) \(text)") {
            let words = text.split(separator: " ").map(String.init)
            let lines = words.map { Self.line($0, .bricolageExtraBold, size, .ink) }
            let widths = lines.map(Self.width)
            let space = size * 0.28, pad = size * 0.55, rowHeight = size * 1.25, border = max(2, size * 0.09)
            let rows = Self.rows(widths, space: space, limit: maximumWidth - 2 * pad)
            let rowWidths = rows.map { row in row.map { widths[$0] }.reduce(0, +) + space * CGFloat(max(0, row.count - 1)) }
            let width = (rowWidths.max() ?? 0) + 2 * pad
            let height = rowHeight * CGFloat(rows.count) + pad
            return Self.draw(width: width, height: height) { context in
                let box = CGRect(x: 0, y: 0, width: width, height: height).insetBy(dx: border / 2, dy: border / 2)
                let path = CGPath(roundedRect: box, cornerWidth: size * 0.45, cornerHeight: size * 0.45, transform: nil)
                context.addPath(path)
                context.setFillColor(fill.nsColor.cgColor)
                context.fillPath()
                context.addPath(path)
                context.setStrokeColor(ColorToken.ink.nsColor.cgColor)
                context.setLineWidth(border)
                context.strokePath()
                for (r, row) in rows.enumerated() {
                    var x = pad
                    for i in row {
                        context.textPosition = CGPoint(x: x, y: height - pad / 2 - rowHeight * CGFloat(r) - size * 0.98)
                        CTLineDraw(lines[i], context)
                        x += widths[i] + space
                    }
                }
            }
        }
    }

    /// An arrow pointer `size` pixels tall; its tip is at the top left.
    func pointer(size: CGFloat, down: Bool) -> CIImage {
        cached("pointer \(size) \(down)") {
            Self.draw(width: size * 0.75, height: size) { context in
                let points: [(CGFloat, CGFloat)] = [(0.04, 0.96), (0.04, 0.12), (0.24, 0.31), (0.39, 0.02), (0.52, 0.09), (0.38, 0.37), (0.66, 0.37)]
                context.beginPath()
                context.move(to: CGPoint(x: points[0].0 * size, y: points[0].1 * size))
                for point in points.dropFirst() { context.addLine(to: CGPoint(x: point.0 * size, y: point.1 * size)) }
                context.closePath()
                context.setFillColor((down ? ColorToken.accent : ColorToken.ink).nsColor.cgColor)
                context.setStrokeColor(ColorToken.captionText.nsColor.cgColor)
                context.setLineWidth(size * 0.07)
                context.setLineJoin(.round)
                context.drawPath(using: .fillStroke)
            }
        }
    }
}
