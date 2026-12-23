import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct CommentDraft: Identifiable {
    let id: UUID
    let anchors: [Anchor]
    var text: String
    let existing: Bool
    var quote: String { anchors.map(\.quote).joined(separator: "\n\n") }
}

struct ScrollRequest: Equatable {
    let id = UUID()
    let line: Int
}

@MainActor
final class ReviewModel: ObservableObject {
    @Published var document: ScriptDocument?
    @Published private(set) var notes: [ReviewNote] = []
    @Published var selection: [Anchor] = []
    @Published var draft: CommentDraft?
    @Published var showMetadata = false
    @Published var showResolved = false
    @Published var scrollRequest: ScrollRequest?
    @Published var error: String?
    @Published var status = ""
    @Published var focusedNote: UUID?
    let narrator = Narrator()
    let dictation = Dictation()
    let store = ReviewStore()

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: "md") ?? .plainText, .init(filenameExtension: "markdown") ?? .plainText]
        panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }
    func open(_ url: URL, readAloud: Bool = false) {
        guard url.isFileURL, ["md", "markdown"].contains(url.pathExtension.lowercased()) else {
            error = "Choose a Markdown file (.md or .markdown)."; return
        }
        if let draft, !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let alert = NSAlert(); alert.messageText = "Discard your unsaved comment?"
            alert.informativeText = "Save the current comment before opening another script."
            alert.addButton(withTitle: "Keep Reviewing"); alert.addButton(withTitle: "Discard Comment")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        do {
            let markdown = try String(contentsOf: url, encoding: .utf8)
            let next = ScriptParser.parse(markdown, url: url)
            let saved = try store.load(next)
            cancelDraft(); narrator.load(next.narration); document = next; notes = saved; selection = []; focusedNote = nil
            scrollRequest = next.blocks.first.map { ScrollRequest(line: $0.id) }
            status = next.narration.isEmpty ? "No spoken passages found." : ""
            if readAloud { narrator.play() }
        } catch { self.error = "Could not open the script. \(error.localizedDescription)" }
    }
    func openLink(_ url: URL) {
        if url.isFileURL { open(url); return }
        guard url.scheme == "seconddraft", url.host == "review", let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let path = components.queryItems?.first(where: { $0.name == "path" })?.value, path.hasPrefix("/") else { return }
        let read = components.queryItems?.first(where: { $0.name == "read" })?.value == "1"
        open(URL(fileURLWithPath: path), readAloud: read)
    }
    func scroll(to line: Int) { scrollRequest = ScrollRequest(line: line) }
    func commentOnSelection() {
        guard !selection.isEmpty else { return }
        begin(anchors: selection)
    }
    func commentWhileListening() {
        guard let anchor = narrator.currentAnchor() else { return }
        begin(anchors: [anchor], dictating: true)
    }
    func begin(anchors: [Anchor], dictating: Bool = false) {
        guard !anchors.isEmpty else { return }
        if draft != nil { status = "Save or cancel the current comment first."; return }
        narrator.pause(); dictation.stop()
        draft = CommentDraft(id: UUID(), anchors: anchors, text: "", existing: false)
        if dictating { Task { await dictation.start() } }
    }
    func edit(_ note: ReviewNote) {
        guard draft == nil else { status = "Save or cancel the current comment first."; return }
        narrator.pause(); dictation.stop()
        draft = CommentDraft(id: note.id, anchors: note.anchors, text: note.text, existing: true)
    }
    func cancelDraft() { dictation.stop(); draft = nil; dictation.status = "" }
    func saveDraft() {
        guard let draft, !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        var updated = notes
        if let index = updated.firstIndex(where: { $0.id == draft.id }) { updated[index].text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines) }
        else { updated.append(.init(id: draft.id, anchors: draft.anchors, text: draft.text.trimmingCharacters(in: .whitespacesAndNewlines), created: Date(), resolved: false)) }
        if persist(updated) { cancelDraft(); focusedNote = draft.id; status = "Comment saved" }
    }
    @discardableResult
    private func persist(_ updated: [ReviewNote]) -> Bool {
        guard let document else { return false }
        do { try store.save(updated, for: document); notes = updated; return true }
        catch { self.error = "Could not save review notes. \(error.localizedDescription)"; return false }
    }
    func toggleResolved(_ note: ReviewNote) {
        var updated = notes
        guard let index = updated.firstIndex(where: { $0.id == note.id }) else { return }
        updated[index].resolved.toggle(); persist(updated)
    }
    func delete(_ note: ReviewNote) {
        let alert = NSAlert(); alert.messageText = "Delete this comment?"; alert.addButton(withTitle: "Cancel"); alert.addButton(withTitle: "Delete")
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        persist(notes.filter { $0.id != note.id })
    }
    func focus(_ note: ReviewNote) {
        focusedNote = note.id
        if let line = note.anchors.first?.line { scroll(to: line) }
    }
    func exportNotes() {
        guard let document else { return }
        let panel = NSSavePanel(); panel.nameFieldStringValue = document.url.deletingPathExtension().lastPathComponent + ".review.md"
        panel.allowedContentTypes = [.init(filenameExtension: "md") ?? .plainText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try store.markdown(notes, for: document).write(to: url, atomically: true, encoding: .utf8); status = "Review exported" }
        catch { self.error = "Could not export the review. \(error.localizedDescription)" }
    }
}
