import DesignSystem
import Library
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// The notes of a recorded class: notes.pdf on the left, its editable sections on the right.
struct RecordedNotesTab: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore
    let lecture: Lecture
    let watch: (TimeInterval) -> Void

    @State private var revision = 0
    @State private var zoom = PDFZoom()
    @State private var confirmingRegenerate = false

    // Reels being cut is no reason to hide the notes.
    private var job: TranscriptionJob? { model.jobs[lecture.id].flatMap { $0.kind == .reels ? nil : $0 } }

    var body: some View {
        if let job, job.isActive {
            progress(job)
        } else if lecture.sections.isEmpty {
            empty
        } else {
            HStack(spacing: 0) {
                preview
                Rectangle().fill(Palette.line).frame(width: 1)
                sections.frame(width: 420)
            }
            // Redraws the PDF a second after the last edit.
            .task(id: PDFInput(title: lecture.title, sections: lecture.sections)) {
                try? await Task.sleep(for: .seconds(revision == 0 ? 0 : 1))
                guard !Task.isCancelled else { return }
                model.redrawNotesPDF(lecture.id)
                revision += 1
            }
        }
    }

    private struct PDFInput: Equatable {
        var title: String
        var sections: [NotesSection]
    }

    // MARK: Before there are notes

    private var empty: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            if case .failed(let message) = job?.state {
                Text("That didn't finish").textStyle(.h3).foregroundStyle(Palette.ink)
                Text(message).textStyle(.body).foregroundStyle(Palette.muted)
                PrimaryButton("Try again") {
                    model.cancelTranscription(lecture.id)
                    model.askForNotes(lecture.id)
                }
            } else {
                Text("No notes yet").textStyle(.h3).foregroundStyle(Palette.ink)
                Text(lecture.isTranscribed
                     ? "Boardlight picks the board pictures and writes sections from your class, on this Mac."
                     : "Boardlight first writes down what was said, then makes the notes. Both happen on this Mac.")
                    .textStyle(.body).foregroundStyle(Palette.muted)
                PrimaryButton("Make notes", systemImage: "doc.text") { model.askForNotes(lecture.id) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 420, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func progress(_ job: TranscriptionJob) -> some View {
        let (text, value): (String, Double?) = switch job.state {
        case .running(.downloading(let part)): ("Downloading the speech model", part)
        case .running(.loadingModel): ("Preparing the speech model. The first time can take a couple of minutes.", nil)
        case .running(.transcribing(let part)): ("Listening to your class", part)
        case .running(.findingBoard(let part)): ("Finding the board moments", part)
        case .running(.writingNotes): ("Writing your notes", nil)
        default: (model.phase == .idle ? "Waiting for another class to finish" : "Waiting until you stop recording", nil)
        }
        return VStack(alignment: .leading, spacing: Space.sm) {
            Text(text).textStyle(.bodySemibold).foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let value {
                ProgressView(value: value).tint(Palette.accent)
            } else {
                ProgressView().controlSize(.small)
            }
            SecondaryButton("Cancel", size: .small) { model.cancelTranscription(lecture.id) }
        }
        .frame(width: 320, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: PDF

    private var pdf: URL? { lecture.folder?.appending(path: NotesDocument.pdfName) }

    private var preview: some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.sm) {
                Image(systemName: "doc.richtext").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink)
                Text("notes.pdf").textStyle(.smallSemibold).foregroundStyle(Palette.ink)
                Text("· \(lecture.notesPageCount) pages · A4").textStyle(.small).foregroundStyle(Palette.muted)
                Spacer()
                IconButton("minus.magnifyingglass", label: "Zoom out", size: 28) { zoom.view?.zoomOut(nil) }
                IconButton("plus.magnifyingglass", label: "Zoom in", size: 28) { zoom.view?.zoomIn(nil) }
            }
            .padding(.horizontal, Space.lg)
            .padding(.vertical, Space.sm)
            if let pdf {
                PDFPreview(url: pdf, revision: revision, zoom: zoom)
            }
        }
    }

    // MARK: Sections

    private var sections: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.md) {
                    if lecture.notesMode == .basic { basicBanner }
                    if lecture.noWritingDetected { NoWritingBanner() }
                    HStack(alignment: .center) {
                        SectionHeader("Sections", subtitle: "\(lecture.sections.count) · click any text to edit")
                        Spacer(minLength: 0)
                        SecondaryButton("Delete notes", systemImage: "trash", size: .small, tone: .danger) {
                            model.pendingDelete = .notes(lecture.id)
                        }
                    }
                    ForEach(lecture.sections) { section in
                        NotesSectionEditor(store: store, lecture: lecture, section: section, showsSnapshot: true) {
                            watch(section.start)
                        }
                    }
                }
                .padding(Space.lg)
            }
            Rectangle().fill(Palette.line).frame(height: 1)
            HStack(spacing: Space.xs) {
                SecondaryButton("Regenerate", systemImage: "arrow.clockwise", size: .small) { confirmingRegenerate = true }
                SecondaryButton("Copy text", systemImage: "doc.on.doc", size: .small, action: copyText)
                Spacer(minLength: 0)
                PrimaryButton("Export PDF", systemImage: "arrow.down.doc", size: .small, action: export)
            }
            .padding(Space.md)
        }
        .confirmationDialog("Make these notes again?", isPresented: $confirmingRegenerate) {
            Button("Make them again") { model.askForNotes(lecture.id) }
        } message: {
            Text("Any headings and key points you edited will be replaced.")
        }
    }

    private var basicBanner: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("These are basic notes").textStyle(.bodySemibold).foregroundStyle(Palette.ink)
            Text("The key points are sentences picked from your class, made on this Mac. AI headings and summaries aren't available in this preview.")
                .textStyle(.small).foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .inkBordered(fill: Palette.highlight.opacity(0.18), cornerRadius: Radius.card)
    }

    private func copyText() {
        let text = ([lecture.title, ""] + lecture.sections.flatMap { section in
            ["\(section.heading) (\(Format.duration(section.start))–\(Format.duration(section.end)))"]
                + section.keyPoints.map { "• \($0)" } + [""]
        }).joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        model.show("Notes copied as text")
    }

    private func export() {
        guard model.redrawNotesPDF(lecture.id), let pdf else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        let name = lecture.title.components(separatedBy: CharacterSet(charactersIn: "/:")).joined(separator: "-")
        panel.nameFieldStringValue = "\(name) notes.pdf"
        guard panel.runModal() == .OK, let target = panel.url else { return }
        do {
            if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
            try FileManager.default.copyItem(at: pdf, to: target)
            model.show("Saved \(target.lastPathComponent)")
        } catch {
            model.show("The PDF couldn't be saved there.", kind: .error)
        }
    }
}

/// Lets the zoom buttons reach the PDF view.
final class PDFZoom {
    weak var view: PDFView?
}

private struct PDFPreview: NSViewRepresentable {
    let url: URL
    let revision: Int
    let zoom: PDFZoom

    final class Coordinator { var shown = -1 }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.backgroundColor = NSColor(Palette.line.opacity(0.5))
        view.setAccessibilityLabel("Notes PDF")
        zoom.view = view
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        guard context.coordinator.shown != revision else { return }
        context.coordinator.shown = revision
        // Stay on the page being read while the PDF is redrawn under it.
        let page = view.currentPage.flatMap { view.document?.index(for: $0) }
        view.document = PDFDocument(url: url)
        if let page, let target = view.document?.page(at: page) { view.go(to: target) }
    }
}
