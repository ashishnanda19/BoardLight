import SwiftUI

/// Placeholder board frames drawn in code (no images). Each kind sketches a typical lecture board.
public enum BoardSketch: String, CaseIterable, Sendable, Codable {
    case recursionTree, forceDiagram, sqlJoin, triangle, graphCurve, chemistry, blank
}

/// A whiteboard frame: paper, marker strokes and a few handwritten labels.
/// The board itself always looks like a light whiteboard (it is the user's screen, not app chrome).
/// The board as it appears inside a vertical reel: the board fits the reel's width with a mild zoom
/// that follows the pen (`focus` 0 = left edge, 1 = right edge), and sits above the caption area.
public struct ReelBoard: View {
    let sketch: BoardSketch
    let focus: Double
    let zoom: CGFloat

    public init(_ sketch: BoardSketch, focus: Double = 0.5, zoom: CGFloat = 1.3) {
        self.sketch = sketch
        self.focus = focus
        self.zoom = zoom
    }

    public var body: some View {
        GeometryReader { geo in
            let boardWidth = geo.size.width * zoom
            BoardThumbnail(sketch, anchorY: 0.4)
                .frame(width: boardWidth, height: geo.size.height)
                .offset(x: -(boardWidth - geo.size.width) * min(max(focus, 0), 1))
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

public struct BoardThumbnail: View {
    let sketch: BoardSketch
    let showsPen: Bool
    /// Where the drawing sits vertically when the frame is taller than the board (0 = top, 1 = bottom).
    let anchorY: CGFloat

    public init(_ sketch: BoardSketch, showsPen: Bool = false, anchorY: CGFloat = 0.5) {
        self.sketch = sketch
        self.showsPen = showsPen
        self.anchorY = anchorY
    }

    public var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(BoardColors.paper))
            drawGrid(&context, size)
            let s = min(size.width / 320, size.height / 200)
            context.translateBy(x: (size.width - 320 * s) / 2, y: (size.height - 200 * s) * anchorY)
            context.scaleBy(x: s, y: s)
            switch sketch {
            case .recursionTree: drawRecursion(&context)
            case .forceDiagram: drawForces(&context)
            case .sqlJoin: drawJoin(&context)
            case .triangle: drawTriangle(&context)
            case .graphCurve: drawGraph(&context)
            case .chemistry: drawChemistry(&context)
            case .blank: break
            }
            if showsPen { drawPen(&context) }
        }
        .accessibilityHidden(true)
    }

    // MARK: Drawing helpers

    private func drawGrid(_ context: inout GraphicsContext, _ size: CGSize) {
        var dots = Path()
        let step: CGFloat = max(size.width / 28, 8)
        var y = step / 2
        while y < size.height {
            var x = step / 2
            while x < size.width {
                dots.addEllipse(in: CGRect(x: x - 0.6, y: y - 0.6, width: 1.2, height: 1.2))
                x += step
            }
            y += step
        }
        context.fill(dots, with: .color(BoardColors.grid))
    }

    private func stroke(_ context: inout GraphicsContext, _ path: Path, _ color: Color = BoardColors.marker, width: CGFloat = 3) {
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }

    private func label(_ context: inout GraphicsContext, _ text: String, at point: CGPoint, size: CGFloat = 15, color: Color = BoardColors.marker) {
        context.draw(Text(text).font(.custom("Bradley Hand", size: size).bold()).foregroundColor(color), at: point)
    }

    /// A slightly wobbly circle, like one drawn with a pen.
    private func handCircle(center: CGPoint, radius: CGFloat) -> Path {
        var p = Path()
        let steps = 28
        for i in 0...steps {
            let a = Double(i) / Double(steps) * 2 * .pi
            let r = radius + CGFloat(sin(a * 3) * 1.2)
            let pt = CGPoint(x: center.x + r * CGFloat(cos(a)), y: center.y + r * CGFloat(sin(a)))
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        return p
    }

    private func line(_ a: CGPoint, _ b: CGPoint) -> Path {
        var p = Path()
        p.move(to: a)
        p.addQuadCurve(to: b, control: CGPoint(x: (a.x + b.x) / 2 + 2, y: (a.y + b.y) / 2 - 2))
        return p
    }

    private func arrow(_ context: inout GraphicsContext, from a: CGPoint, to b: CGPoint, color: Color = BoardColors.marker) {
        stroke(&context, line(a, b), color)
        let angle = atan2(b.y - a.y, b.x - a.x)
        var head = Path()
        head.move(to: CGPoint(x: b.x - 10 * cos(angle - 0.45), y: b.y - 10 * sin(angle - 0.45)))
        head.addLine(to: b)
        head.addLine(to: CGPoint(x: b.x - 10 * cos(angle + 0.45), y: b.y - 10 * sin(angle + 0.45)))
        stroke(&context, head, color)
    }

    // MARK: Sketches

    private func drawRecursion(_ c: inout GraphicsContext) {
        label(&c, "fact(4)", at: CGPoint(x: 160, y: 26), size: 17)
        let nodes: [(String, CGPoint)] = [("fact(3)", CGPoint(x: 160, y: 74)), ("fact(2)", CGPoint(x: 160, y: 118)), ("fact(1)", CGPoint(x: 160, y: 162))]
        var prev = CGPoint(x: 160, y: 38)
        for (text, pt) in nodes {
            arrow(&c, from: CGPoint(x: prev.x, y: prev.y + 4), to: CGPoint(x: pt.x, y: pt.y - 14))
            label(&c, text, at: pt, size: 16)
            prev = pt
        }
        label(&c, "base case!", at: CGPoint(x: 252, y: 162), size: 15, color: BoardColors.markerRed)
        stroke(&c, handCircle(center: CGPoint(x: 160, y: 162), radius: 30), BoardColors.markerRed, width: 2.5)
        label(&c, "4 × 3 × 2 × 1", at: CGPoint(x: 62, y: 96), size: 14, color: BoardColors.markerBlue)
        label(&c, "= 24", at: CGPoint(x: 62, y: 118), size: 16, color: BoardColors.markerBlue)
    }

    private func drawForces(_ c: inout GraphicsContext) {
        var block = Path(roundedRect: CGRect(x: 125, y: 80, width: 70, height: 50), cornerRadius: 3)
        block.move(to: CGPoint(x: 40, y: 130))
        block.addLine(to: CGPoint(x: 280, y: 130))
        stroke(&c, block)
        label(&c, "m", at: CGPoint(x: 160, y: 105), size: 20)
        arrow(&c, from: CGPoint(x: 195, y: 105), to: CGPoint(x: 270, y: 105), color: BoardColors.markerRed)
        label(&c, "F", at: CGPoint(x: 262, y: 88), size: 17, color: BoardColors.markerRed)
        arrow(&c, from: CGPoint(x: 160, y: 130), to: CGPoint(x: 160, y: 182), color: BoardColors.markerBlue)
        label(&c, "mg", at: CGPoint(x: 182, y: 176), size: 15, color: BoardColors.markerBlue)
        arrow(&c, from: CGPoint(x: 125, y: 105), to: CGPoint(x: 62, y: 105))
        label(&c, "f", at: CGPoint(x: 70, y: 88), size: 17)
        label(&c, "F = ma", at: CGPoint(x: 160, y: 34), size: 22)
    }

    private func drawJoin(_ c: inout GraphicsContext) {
        stroke(&c, handCircle(center: CGPoint(x: 130, y: 100), radius: 52), BoardColors.markerBlue)
        stroke(&c, handCircle(center: CGPoint(x: 192, y: 100), radius: 52), BoardColors.markerRed)
        var lens = Path()
        lens.addEllipse(in: CGRect(x: 145, y: 58, width: 32, height: 84))
        c.fill(lens, with: .color(BoardColors.highlight.opacity(0.55)))
        label(&c, "users", at: CGPoint(x: 104, y: 100), size: 15, color: BoardColors.markerBlue)
        label(&c, "orders", at: CGPoint(x: 222, y: 100), size: 15, color: BoardColors.markerRed)
        label(&c, "INNER JOIN", at: CGPoint(x: 161, y: 178), size: 17)
        label(&c, "ON u.id = o.user_id", at: CGPoint(x: 161, y: 24), size: 13)
    }

    private func drawTriangle(_ c: inout GraphicsContext) {
        var t = Path()
        t.move(to: CGPoint(x: 70, y: 160))
        t.addLine(to: CGPoint(x: 230, y: 160))
        t.addLine(to: CGPoint(x: 230, y: 50))
        t.closeSubpath()
        stroke(&c, t)
        stroke(&c, Path(CGRect(x: 216, y: 146, width: 14, height: 14)), width: 2)
        var arc = Path()
        arc.addArc(center: CGPoint(x: 70, y: 160), radius: 30, startAngle: .degrees(-34), endAngle: .degrees(0), clockwise: false)
        stroke(&c, arc, BoardColors.markerRed)
        label(&c, "θ", at: CGPoint(x: 112, y: 150), size: 16, color: BoardColors.markerRed)
        label(&c, "base", at: CGPoint(x: 150, y: 178), size: 14)
        label(&c, "perp", at: CGPoint(x: 258, y: 106), size: 14)
        label(&c, "hyp", at: CGPoint(x: 134, y: 92), size: 14)
        label(&c, "sin θ = P / H", at: CGPoint(x: 76, y: 32), size: 15, color: BoardColors.markerBlue)
    }

    private func drawGraph(_ c: inout GraphicsContext) {
        var axes = Path()
        axes.move(to: CGPoint(x: 40, y: 170))
        axes.addLine(to: CGPoint(x: 290, y: 170))
        axes.move(to: CGPoint(x: 50, y: 180))
        axes.addLine(to: CGPoint(x: 50, y: 24))
        stroke(&c, axes, width: 2.5)
        var curve = Path()
        curve.move(to: CGPoint(x: 52, y: 166))
        curve.addCurve(to: CGPoint(x: 280, y: 36), control1: CGPoint(x: 170, y: 166), control2: CGPoint(x: 220, y: 120))
        stroke(&c, curve, BoardColors.markerBlue)
        label(&c, "O(2ⁿ)", at: CGPoint(x: 254, y: 58), size: 15, color: BoardColors.markerRed)
        label(&c, "n", at: CGPoint(x: 284, y: 186), size: 14)
        label(&c, "time", at: CGPoint(x: 30, y: 30), size: 13)
    }

    private func drawChemistry(_ c: inout GraphicsContext) {
        label(&c, "2H₂ + O₂ → 2H₂O", at: CGPoint(x: 160, y: 40), size: 20)
        stroke(&c, handCircle(center: CGPoint(x: 110, y: 120), radius: 22), BoardColors.markerRed)
        stroke(&c, handCircle(center: CGPoint(x: 160, y: 120), radius: 30), BoardColors.markerBlue)
        stroke(&c, handCircle(center: CGPoint(x: 210, y: 120), radius: 22), BoardColors.markerRed)
        label(&c, "H", at: CGPoint(x: 110, y: 120), size: 16, color: BoardColors.markerRed)
        label(&c, "O", at: CGPoint(x: 160, y: 120), size: 18, color: BoardColors.markerBlue)
        label(&c, "H", at: CGPoint(x: 210, y: 120), size: 16, color: BoardColors.markerRed)
        label(&c, "104.5°", at: CGPoint(x: 160, y: 176), size: 14)
    }

    private func drawPen(_ c: inout GraphicsContext) {
        var pen = Path()
        pen.move(to: CGPoint(x: 268, y: 150))
        pen.addLine(to: CGPoint(x: 300, y: 118))
        pen.addLine(to: CGPoint(x: 308, y: 126))
        pen.addLine(to: CGPoint(x: 276, y: 158))
        pen.closeSubpath()
        c.fill(pen, with: .color(BoardColors.marker))
        var tip = Path()
        tip.move(to: CGPoint(x: 268, y: 150))
        tip.addLine(to: CGPoint(x: 262, y: 164))
        tip.addLine(to: CGPoint(x: 276, y: 158))
        tip.closeSubpath()
        c.fill(tip, with: .color(BoardColors.markerRed))
    }
}

/// Colours of the user's whiteboard content (fixed: they stand for screen content, not app chrome).
public enum BoardColors {
    public static let paper = Color(nsColor: RGBHex(0xFDFCF8).nsColor)
    public static let grid = Color(nsColor: RGBHex(0xD9D3C7).nsColor)
    public static let marker = Color(nsColor: RGBHex(0x1E2433).nsColor)
    public static let markerBlue = Color(nsColor: RGBHex(0x1F5FBF).nsColor)
    public static let markerRed = Color(nsColor: RGBHex(0xD7263D).nsColor)
    public static let highlight = ColorToken.highlight.color
}

// MARK: - Brand

/// The app mark: a rounded board with a spark of light at one corner.
public struct BrandMark: View {
    let size: CGFloat
    public init(size: CGFloat = 28) { self.size = size }

    public var body: some View {
        Canvas { c, s in
            let unit = s.width / 100
            let board = CGRect(x: 10 * unit, y: 22 * unit, width: 72 * unit, height: 62 * unit)
            let rr = Path(roundedRect: board, cornerRadius: 14 * unit, style: .continuous)
            c.fill(rr.offsetBy(dx: 4 * unit, dy: 4 * unit), with: .color(Palette.ink))
            c.fill(rr, with: .color(Palette.accent))
            c.stroke(rr, with: .color(Palette.ink), lineWidth: 5 * unit)
            // a written line on the board
            var stroke = Path()
            stroke.move(to: CGPoint(x: 24 * unit, y: 62 * unit))
            stroke.addCurve(to: CGPoint(x: 62 * unit, y: 50 * unit), control1: CGPoint(x: 36 * unit, y: 48 * unit), control2: CGPoint(x: 46 * unit, y: 70 * unit))
            c.stroke(stroke, with: .color(Palette.onAccent), style: StrokeStyle(lineWidth: 6 * unit, lineCap: .round))
            // the spark
            let center = CGPoint(x: 80 * unit, y: 22 * unit)
            c.fill(sparkPath(center: center, radius: 18 * unit), with: .color(Palette.highlight))
            c.stroke(sparkPath(center: center, radius: 18 * unit), with: .color(Palette.ink), lineWidth: 4 * unit)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    public func sparkPath(center: CGPoint, radius: CGFloat) -> Path {
        var p = Path()
        let inner = radius * 0.32
        for i in 0..<8 {
            let a = Double(i) * .pi / 4 - .pi / 2
            let r = i.isMultiple(of: 2) ? radius : inner
            let pt = CGPoint(x: center.x + r * CGFloat(cos(a)), y: center.y + r * CGFloat(sin(a)))
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath()
        return p
    }
}

/// "Boardlight" wordmark: mark + name in Bricolage ExtraBold.
public struct Wordmark: View {
    let size: CGFloat
    public init(size: CGFloat = 20) { self.size = size }
    public var body: some View {
        HStack(spacing: size * 0.35) {
            BrandMark(size: size * 1.4)
            Text("Boardlight")
                .font(.bl(.bricolageExtraBold, size: size))
                .tracking(-size * 0.03)
                .foregroundStyle(Palette.ink)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Boardlight")
    }
}

#Preview("Board art") {
    ThemePreview {
        VStack(alignment: .leading, spacing: Space.md) {
            Wordmark(size: 24)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160))], spacing: Space.sm) {
                ForEach(BoardSketch.allCases, id: \.self) { sketch in
                    BoardThumbnail(sketch, showsPen: sketch == .recursionTree)
                        .aspectRatio(16 / 10, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.inner))
                }
            }
        }
        .frame(width: 520)
    }
}
