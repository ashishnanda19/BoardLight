import Foundation
import Library

/// Something the user asked to delete and hasn't confirmed yet.
public enum DeleteRequest: Equatable, Sendable {
    case lecture(UUID)
    case notes(UUID)
    case section(UUID, lecture: UUID)
    case reel(UUID, lecture: UUID)
}

/// What the confirmation says.
struct DeletePrompt: Equatable {
    var title: String
    var message: String
    var button: String
}

/// Files go to the Trash, never straight away for good.
extension AppModel {
    func prompt(for request: DeleteRequest) -> DeletePrompt {
        func name(_ id: UUID) -> String { store.lecture(id)?.title ?? "this class" }
        switch request {
        case .lecture(let id):
            return DeletePrompt(title: "Delete “\(name(id))”?",
                                message: store.lecture(id)?.folder == nil
                                    ? "This removes the sample class."
                                    : "The recording, notes and reels of this class move to the Trash. You can put them back from there.",
                                button: "Delete class")
        case .notes(let id):
            return DeletePrompt(title: "Delete the notes of “\(name(id))”?",
                                message: "The notes, notes.pdf and board pictures move to the Trash. The recording stays, so you can make notes again.",
                                button: "Delete notes")
        case .section(let section, let id):
            let lecture = store.lecture(id)
            let heading = lecture?.sections.first { $0.id == section }?.heading ?? "this section"
            return DeletePrompt(title: "Delete “\(heading)” from the notes?",
                                message: lecture?.sections.count == 1
                                    ? "It is the only section, so the notes are deleted with it."
                                    : "The section leaves the notes and notes.pdf.",
                                button: "Delete section")
        case .reel(let reel, let id):
            let title = store.lecture(id)?.reels.first { $0.id == reel }?.title ?? ""
            return DeletePrompt(title: title.isEmpty ? "Delete this reel?" : "Delete the reel “\(title)”?",
                                message: "The recording stays, and so do videos you have already exported.",
                                button: "Delete reel")
        }
    }

    public func delete(_ request: DeleteRequest) async {
        switch request {
        case .lecture(let id): await deleteLecture(id)
        case .notes(let id): await deleteNotes(id)
        case .section(let section, let id): await deleteSection(section, in: id)
        case .reel(let reel, let id): deleteReel(reel, in: id)
        }
    }

    public func deleteLecture(_ id: UUID) async {
        guard let lecture = store.lecture(id) else { return }
        if openLectureID == id { openLectureID = nil }
        // Off the screen at once; stopping its work can take a moment.
        store.remove(id)
        await stopWork(on: id)
        if let folder = lecture.folder {
            do {
                try moveToTrash(folder)
            } catch {
                reloadLibrary()
                show("That class couldn't be moved to the Trash: \(error.localizedDescription)", kind: .error)
                return
            }
        }
        // A reload while the work was stopping can have listed it again.
        store.remove(id)
        show("Deleted “\(lecture.title)”.")
    }

    public func deleteNotes(_ id: UUID) async {
        guard let lecture = store.lecture(id) else { return }
        if jobs[id]?.kind == .notes { await stopWork(on: id) }
        if let folder = lecture.folder {
            do {
                for name in [NotesDocument.fileName, NotesDocument.pdfName, NotesDocument.snapshotFolder] {
                    let item = folder.appending(path: name)
                    if FileManager.default.fileExists(atPath: item.path) { try moveToTrash(item) }
                }
            } catch {
                reloadLibrary()
                show("The notes couldn't be moved to the Trash: \(error.localizedDescription)", kind: .error)
                return
            }
            reloadLibrary()
        } else {
            store.update(id) {
                $0.sections = []
                $0.notesPageCount = 0
            }
        }
        show("Notes deleted.")
    }

    public func deleteSection(_ section: UUID, in id: UUID) async {
        guard let lecture = store.lecture(id), lecture.sections.contains(where: { $0.id == section }) else { return }
        if lecture.sections.count == 1 {
            await deleteNotes(id)
        } else {
            store.update(id) { $0.sections.removeAll { $0.id == section } }
        }
    }

    /// One line of the notes. No confirmation: it is as small as clearing the text.
    public func deleteKeyPoint(_ index: Int, section: UUID, in id: UUID) {
        store.update(id) { lecture in
            guard let i = lecture.sections.firstIndex(where: { $0.id == section }),
                  lecture.sections[i].keyPoints.indices.contains(index) else { return }
            lecture.sections[i].keyPoints.remove(at: index)
        }
    }

    public func deleteReel(_ reel: UUID, in id: UUID) {
        guard let lecture = store.lecture(id) else { return }
        // Cutting writes the whole list when it finishes, which would bring the reel back.
        if jobs[id]?.isActive == true && jobs[id]?.kind == .reels {
            show("Wait until Boardlight has finished cutting reels.", kind: .info)
            return
        }
        if let folder = lecture.folder, var document = ReelsDocument.read(from: folder) {
            let picture = document.clips.first { $0.id == reel }?.picture
            document.clips.removeAll { $0.id == reel }
            do {
                try document.write(to: folder)
            } catch {
                show("The reel couldn't be deleted: \(error.localizedDescription)", kind: .error)
                return
            }
            // The card picture is nothing without its reel.
            if let picture { try? moveToTrash(folder.appending(path: picture)) }
        }
        store.update(id) { $0.reels.removeAll { $0.id == reel } }
        show("Reel deleted.")
    }

    /// Ends the class's job and export and waits, so that nothing writes into the folder afterwards.
    private func stopWork(on id: UUID) async {
        let job = runningJob?.id == id ? runningJob?.task : nil
        cancelTranscription(id)
        await job?.value
        if export?.lectureID == id {
            let task = exportTask
            cancelExport()
            await task?.value
        }
    }
}
