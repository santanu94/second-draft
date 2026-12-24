import AppKit
import SwiftUI
import UniformTypeIdentifiers
import SecondDraftControl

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
    @Published private(set) var reviewSession: UUID?
    let bridge = ReviewBridge()
    let narrator = Narrator()
    let dictation = Dictation()
    let store = ReviewStore()

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: "md") ?? .plainText, .init(filenameExtension: "markdown") ?? .plainText]
        panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }
    @discardableResult
    func open(_ url: URL, readAloud: Bool = false) -> Bool {
        guard url.isFileURL, ["md", "markdown"].contains(url.pathExtension.lowercased()) else {
            error = "Choose a Markdown file (.md or .markdown)."; return false
        }
        if let draft, !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let alert = NSAlert(); alert.messageText = "Discard your unsaved comment?"
            alert.informativeText = "Save the current comment before opening another script."
            alert.addButton(withTitle: "Keep Reviewing"); alert.addButton(withTitle: "Discard Comment")
            guard alert.runModal() == .alertSecondButtonReturn else { return false }
        }
        do {
            let markdown = try String(contentsOf: url, encoding: .utf8)
            let next = ScriptParser.parse(markdown, url: url)
            let saved = try store.load(next)
            cancelDraft(); narrator.endReview(); reviewSession = nil; narrator.load(next.narration); document = next; notes = saved; selection = []; focusedNote = nil
            scrollRequest = next.blocks.first.map { ScrollRequest(line: $0.id) }
            status = next.narration.isEmpty ? "No spoken passages found." : ""
            if readAloud { narrator.play() }
            return true
        } catch { self.error = "Could not open the script. \(error.localizedDescription)"; return false }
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
    private func reply(_ message: String, ok: Bool = true, session: UUID? = nil) -> ReviewResponse {
        ReviewResponse(ok: ok, message: message, session: session ?? reviewSession, provider: narrator.provider,
                       narration: narrator.preparing ? "preparing" : narrator.playing ? "playing" : narrator.error != nil ? "error" : "paused",
                       position: narrator.current == nil ? nil : narrator.index + 1, passages: narrator.passages.count,
                       savedComments: notes.count, draftOpen: draft != nil)
    }
    func handleReviewRequest(_ request: ReviewRequest) -> ReviewResponse {
        if request.command == "start" {
            guard reviewSession == nil else { return ReviewResponse(ok: false, message: "A review is already active. End it in Second Draft before starting another.") }
            guard draft == nil else { return ReviewResponse(ok: false, message: "Save or cancel the current comment in Second Draft first.") }
            guard let path = request.path, path.hasPrefix("/"), open(URL(fileURLWithPath: path)) else { return ReviewResponse(ok: false, message: "The Markdown script could not be opened.") }
            guard !narrator.passages.isEmpty else { return ReviewResponse(ok: false, message: "No narrated passages were found in this Markdown script.") }
            let id = UUID(); reviewSession = id
            if let provider = request.provider { narrator.changeProvider(provider, persist: provider != .assistant) }
            if request.autoplay != false { narrator.play() }
            status = narrator.provider == .assistant ? "Read by your chat assistant" : "Temporary review active"
            return reply(narrator.error ?? "Review session started")
        }
        guard let session = reviewSession, request.session == session else { return ReviewResponse(ok: false, message: "This review session is no longer active. Start a new review or use the current session ID.") }
        switch request.command {
        case "read_current", "read_next", "read_previous":
            guard narrator.provider == .assistant else { return reply("Passage text is available only in assistant voice mode", ok: false) }
            guard draft == nil else { return reply("Save or cancel the comment first", ok: false) }
            if request.command == "read_next" && narrator.index + 1 >= narrator.passages.count {
                return ReviewResponse(ok: true, message: "End of script", session: session, provider: .assistant, position: narrator.index + 1, passages: narrator.passages.count, finished: true)
            }
            if request.command == "read_next" { narrator.seek(narrator.index + 1) }
            if request.command == "read_previous" { narrator.seek(narrator.index - 1) }
            guard let passage = narrator.current else { return reply("No spoken passages", ok: false) }
            return ReviewResponse(ok: true, message: "Read this passage verbatim in voice", session: session, provider: .assistant, narration: "host", position: narrator.index + 1, passages: narrator.passages.count, spokenText: passage.text, finished: false)
        case "status": return reply(narrator.error ?? (draft != nil ? "A comment draft is open" : "Review session active"))
        case "pause": narrator.pause(); return reply("Narration paused")
        case "resume":
            guard draft == nil else { return reply("Save or cancel the comment first", ok: false) }
            narrator.play(); return reply(narrator.error ?? "Narration resumed", ok: narrator.error == nil)
        case "next", "previous", "seek":
            guard draft == nil else { return reply("Save or cancel the comment first", ok: false) }
            if request.command == "seek" {
                guard let position = request.position, (1...max(1, narrator.passages.count)).contains(position) else { return reply("Passage position is outside the script", ok: false) }
                narrator.seek(position - 1)
            } else { narrator.seek(narrator.index + (request.command == "next" ? 1 : -1)) }
            return reply("Passage selected")
        case "dictate":
            guard draft == nil, narrator.current != nil else { return reply("A comment is already open or no spoken passage is available", ok: false) }
            commentWhileListening(); return reply("Dictation opened in Second Draft")
        case "save_comment":
            guard draft != nil else { return reply("No comment draft is open", ok: false) }
            dictation.stop(); saveDraft(); return reply(draft == nil ? "Comment saved" : "Enter comment text or retry saving", ok: draft == nil)
        case "cancel_comment": cancelDraft(); return reply("Comment canceled")
        case "comment":
            guard draft == nil, let passage = narrator.current, let text = request.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return reply("Finish the existing draft or select a spoken passage", ok: false) }
            let anchor: Anchor
            if let quote = request.quote, !quote.isEmpty {
                let range = (passage.text as NSString).range(of: quote)
                guard range.location != NSNotFound else { return reply("Quoted phrase was not found in the current passage", ok: false) }
                anchor = Anchor(line: passage.id, start: range.location, length: range.length, quote: quote)
            } else if narrator.provider == .assistant {
                anchor = Anchor(line: passage.id, start: 0, length: (passage.text as NSString).length, quote: passage.text)
            } else if let current = narrator.currentAnchor() { anchor = current }
            else { return reply("No spoken passage is available", ok: false) }
            narrator.pause(); begin(anchors: [anchor]); draft?.text = text; saveDraft()
            return reply(draft == nil ? "Comment saved" : "Comment could not be saved", ok: draft == nil)
        case "end": return endSession()
        default: return reply("Unknown review command", ok: false)
        }
    }
    @discardableResult
    func endSession() -> ReviewResponse {
        guard let id = reviewSession else { return ReviewResponse(ok: false, message: "There is no active review session.") }
        narrator.pause(); dictation.stop()
        if let draft, !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            saveDraft()
            guard self.draft == nil else { return reply("The comment could not be saved; the review remains open", ok: false) }
        } else { cancelDraft() }
        let count = notes.count
        narrator.endReview(); narrator.load([])
        if narrator.provider == .assistant { narrator.changeProvider(NarrationProvider(rawValue: UserDefaults.standard.string(forKey: "narrationProvider") ?? "") ?? .macOS, persist: false) }
        document = nil; notes = []; selection = []; focusedNote = nil; scrollRequest = nil
        reviewSession = nil; status = "Review ended · \(count) saved comments"
        return ReviewResponse(ok: true, message: "Review ended; saved comments remain in Second Draft.", session: id, savedComments: count)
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
