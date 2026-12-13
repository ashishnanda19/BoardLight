import AppKit
import DesignSystem
import Library

/// Draws notes.pdf: A4, a title page, then a page or more for each section (SPEC 4.3).
/// Text is drawn as text, so it can be selected and searched.
public enum NotesPDF {
    public static let page = CGSize(width: 595, height: 842)
    static let margin: CGFloat = 56

    public static func write(_ notes: NotesDocument, meta: LectureMeta, folder: URL, to url: URL) throws -> Int {
        FontRegistry.registerAll()
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: page)
        let info = [kCGPDFContextTitle: meta.title, kCGPDFContextCreator: "Boardlight"] as CFDictionary
        guard let consumer = CGDataConsumer(data: data),
              let context = CGContext(consumer: consumer, mediaBox: &box, info) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let canvas = Canvas(context: context, running: meta.title)
        drawTitlePage(notes, meta: meta, on: canvas)
        for (index, section) in notes.sections.enumerated() {
            draw(section, number: index + 1, folder: folder, on: canvas)
        }
        canvas.close()
        context.closePDF()
        try (data as Data).write(to: url, options: .atomic)
        return canvas.pages
    }

    // MARK: Title page

    private static func drawTitlePage(_ notes: NotesDocument, meta: LectureMeta, on canvas: Canvas) {
        canvas.newPage(footer: false)
        canvas.fill(CGRect(x: 0, y: 0, width: page.width, height: 14), ColorToken.accent)
        canvas.y = 86
        canvas.text("STUDY NOTES", .interSemiBold, 12, .muted, tracking: 2, after: 14)
        canvas.text(meta.title, .bricolageExtraBold, 40, .ink, tracking: -1.2, after: 14)
        let count = notes.sections.count
        canvas.text("\(Format.longDate(meta.recordedAt))  ·  \(Format.duration(meta.duration))  ·  \(count) section\(count == 1 ? "" : "s")",
                    .interMedium, 13, .muted, after: 20)
        // The name only: these notes are handed to students, so no email address.
        if let name = meta.creator?.name, !name.isEmpty {
            canvas.y -= 12
            canvas.text("By \(name)", .interSemiBold, 14, .ink, after: 20)
        }
        canvas.fill(CGRect(x: margin, y: canvas.y, width: canvas.width, height: 2), .ink)
        canvas.y += 24
        canvas.text("IN THIS CLASS", .interSemiBold, 11, .muted, tracking: 1.6, after: 14)
        for (index, section) in notes.sections.enumerated() {
            let heading = canvas.string(section.heading, .interSemiBold, 14, .ink)
            let height = canvas.height(of: heading, width: canvas.width - 92)
            if canvas.y + height > canvas.bottom { canvas.newPage() }
            canvas.draw(canvas.string(String(format: "%02d", index + 1), .bricolageExtraBold, 15, .accent),
                        in: CGRect(x: margin, y: canvas.y - 1, width: 30, height: height + 4))
            canvas.draw(heading, in: CGRect(x: margin + 32, y: canvas.y, width: canvas.width - 92, height: height))
            canvas.draw(canvas.string(Format.duration(section.start), .interRegular, 12, .muted, alignment: .right),
                        in: CGRect(x: page.width - margin - 56, y: canvas.y + 1, width: 56, height: 18))
            canvas.y += height + 10
        }
        canvas.wordmark(at: CGPoint(x: margin, y: page.height - 50), size: 12)
    }

    // MARK: Section pages

    private static func draw(_ section: NotesSection, number: Int, folder: URL, on canvas: Canvas) {
        canvas.newPage()
        canvas.text(String(format: "SECTION %02d", number), .interSemiBold, 11, .muted, tracking: 1.6, after: 8)
        canvas.text(section.heading, .bricolageExtraBold, 24, .ink, tracking: -0.5, after: 12)

        let watch = canvas.string("Watch this part: \(Format.duration(section.start)) – \(Format.duration(section.end))",
                                  .interSemiBold, 11, .onHighlight)
        let chip = CGRect(x: margin, y: canvas.y, width: ceil(watch.size().width) + 20, height: 24)
        canvas.fill(chip, .highlight, radius: 12)
        canvas.draw(watch, in: chip.insetBy(dx: 10, dy: 5))
        canvas.y += 24 + 22

        let points = section.keyPoints.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if !points.isEmpty {
            canvas.text("KEY POINTS", .interSemiBold, 11, .muted, tracking: 1.6, after: 12)
            for point in points {
                let text = canvas.string(point, .interRegular, 12.5, .ink, lineSpacing: 3)
                let height = canvas.height(of: text, width: canvas.width - 20)
                if canvas.y + height > canvas.bottom { canvas.newPage() }
                canvas.fill(CGRect(x: margin + 2, y: canvas.y + 5, width: 6, height: 6), .accent, radius: 3)
                canvas.draw(text, in: CGRect(x: margin + 20, y: canvas.y, width: canvas.width - 20, height: height))
                canvas.y += height + 9
            }
            canvas.y += 12
        }

        for file in section.snapshots {
            guard let provider = CGDataProvider(url: folder.appending(path: file) as CFURL),
                  let image = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
            else { continue }
            let scale = min(canvas.width / CGFloat(image.width), 300 / CGFloat(image.height))
            let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            if canvas.y + size.height > canvas.bottom { canvas.newPage() }
            let frame = CGRect(x: margin + (canvas.width - size.width) / 2, y: canvas.y, width: size.width, height: size.height)
            canvas.draw(image, in: frame)
            canvas.stroke(frame, .ink, width: 1.2)
            canvas.y += size.height + 16
        }
    }
}

/// A PDF page with its origin at the top left, and a cursor moving down it.
private final class Canvas {
    let context: CGContext
    let running: String
    var y: CGFloat = 0
    private(set) var pages = 0
    let width = NotesPDF.page.width - 2 * NotesPDF.margin
    let bottom = NotesPDF.page.height - 76

    init(context: CGContext, running: String) {
        self.context = context
        self.running = running
    }

    func newPage(footer: Bool = true) {
        close()
        context.beginPDFPage(nil)
        pages += 1
        context.translateBy(x: 0, y: NotesPDF.page.height)
        context.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        fill(CGRect(origin: .zero, size: NotesPDF.page), color: .white)
        y = NotesPDF.margin
        guard footer else { return }
        let line = NotesPDF.page.height - 50
        wordmark(at: CGPoint(x: NotesPDF.margin, y: line), size: 10)
        draw(string("\(running)   \(pages)", .interRegular, 9, .muted, alignment: .right, truncates: true),
             in: CGRect(x: NotesPDF.margin + 110, y: line + 2, width: width - 110, height: 14))
    }

    func close() {
        guard pages > 0, NSGraphicsContext.current?.cgContext === context else { return }
        NSGraphicsContext.restoreGraphicsState()
        context.endPDFPage()
    }

    // MARK: Text

    func string(_ text: String, _ face: FontFace, _ size: CGFloat, _ color: ColorToken, tracking: CGFloat = 0,
                lineSpacing: CGFloat = 0, alignment: NSTextAlignment = .left, truncates: Bool = false) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing
        style.alignment = alignment
        style.lineBreakMode = truncates ? .byTruncatingTail : .byWordWrapping
        return NSAttributedString(string: text, attributes: [
            .font: NSFont(name: face.rawValue, size: size) ?? .systemFont(ofSize: size),
            .foregroundColor: color.nsColor, .kern: tracking, .paragraphStyle: style,
        ])
    }

    func height(of text: NSAttributedString, width: CGFloat) -> CGFloat {
        ceil(text.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                               options: [.usesLineFragmentOrigin, .usesFontLeading]).height) + 1
    }

    func draw(_ text: NSAttributedString, in rect: CGRect) {
        text.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
    }

    /// Full-width text at the cursor, which moves below it.
    func text(_ value: String, _ face: FontFace, _ size: CGFloat, _ color: ColorToken, tracking: CGFloat = 0, after: CGFloat) {
        let attributed = string(value, face, size, color, tracking: tracking)
        let height = height(of: attributed, width: width)
        if y + height > bottom { newPage() }
        draw(attributed, in: CGRect(x: NotesPDF.margin, y: y, width: width, height: height))
        y += height + after
    }

    // MARK: Shapes

    func fill(_ rect: CGRect, _ token: ColorToken, radius: CGFloat = 0) {
        fill(rect, color: token.nsColor, radius: radius)
    }

    private func fill(_ rect: CGRect, color: NSColor, radius: CGFloat = 0) {
        context.setFillColor(color.cgColor)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.fillPath()
    }

    func stroke(_ rect: CGRect, _ token: ColorToken, width: CGFloat) {
        context.setStrokeColor(token.nsColor.cgColor)
        context.setLineWidth(width)
        context.stroke(rect)
    }

    func draw(_ image: CGImage, in rect: CGRect) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1) // images are drawn the right way up
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    /// The board with a spark at its corner, and the name.
    func wordmark(at point: CGPoint, size: CGFloat) {
        let board = CGRect(x: point.x, y: point.y + size * 0.15, width: size * 1.3, height: size)
        context.setStrokeColor(ColorToken.ink.nsColor.cgColor)
        context.setLineWidth(1.4)
        context.addPath(CGPath(roundedRect: board, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil))
        context.strokePath()
        fill(CGRect(x: board.maxX - size * 0.2, y: board.minY - size * 0.2, width: size * 0.4, height: size * 0.4), .accent, radius: size * 0.2)
        draw(string("Boardlight", .bricolageExtraBold, size, .ink, tracking: -size * 0.03),
             in: CGRect(x: board.maxX + size * 0.45, y: point.y, width: size * 10, height: size * 1.6))
    }
}
