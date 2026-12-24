import SwiftUI
import AppKit
import SecondDraftControl

@main
struct SecondDraftApp: App {
    @StateObject private var model = ReviewModel()
    var body: some Scene {
        WindowGroup("Second Draft", id: "review") {
            ReviewWindow(model: model, narrator: model.narrator, dictation: model.dictation)
                .frame(minWidth: 880, minHeight: 600)
                .onOpenURL { model.openLink($0) }
                .task {
                    model.bridge.start(model: model)
                    let args = CommandLine.arguments.dropFirst()
                    if let path = args.first(where: { !$0.hasPrefix("-") && $0.hasSuffix(".md") }) {
                        model.open(URL(fileURLWithPath: path), readAloud: args.contains("--read"))
                    }
                }
        }
        .defaultSize(width: 1330, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Markdown…") { model.chooseFile() }.keyboardShortcut("o", modifiers: .command)
            }
            CommandMenu("Review") {
                Button("Add Comment") { model.commentOnSelection() }.keyboardShortcut("m", modifiers: [.command, .shift]).disabled(model.selection.isEmpty)
                Button("Pause & Dictate Comment") { model.commentWhileListening() }.keyboardShortcut("d", modifiers: [.command, .shift]).disabled(model.document == nil)
                Button("Export Review Notes…") { model.exportNotes() }.keyboardShortcut("e", modifiers: [.command, .shift]).disabled(model.document == nil)
                Button("End Temporary Review") { model.endSession() }.keyboardShortcut("w", modifiers: [.command, .shift]).disabled(model.reviewSession == nil)
            }
            CommandMenu("Narration") {
                Button("Play / Pause") { model.narrator.toggle() }.keyboardShortcut(.space, modifiers: [])
                    .disabled(model.document == nil || model.draft != nil)
                Button("Previous Passage") { model.narrator.seek(model.narrator.index - 1) }.keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                Button("Next Passage") { model.narrator.seek(model.narrator.index + 1) }.keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            }
        }
        Settings { NarrationSettings(narrator: model.narrator) }
    }
}

struct ReviewWindow: View {
    @ObservedObject var model: ReviewModel
    @ObservedObject var narrator: Narrator
    @ObservedObject var dictation: Dictation
    @State private var showOutline = true
    @State private var showComments = true
    @State private var targeted = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(ReviewPalette.border).frame(height: 1)
            HSplitView {
                if showOutline {
                    OutlinePane(model: model, narrator: narrator)
                        .frame(minWidth: 155, idealWidth: 205, maxWidth: 245)
                }
                if let document = model.document {
                    Reader(document: document, notes: model.notes, showMetadata: model.showMetadata,
                           activeLine: narrator.current?.id, spokenRange: narrator.spokenRange, scrollRequest: model.scrollRequest,
                           onSelection: { model.selection = $0 },
                           onComment: { model.begin(anchors: $0); showComments = true },
                           onPlay: { narrator.seek(line: $0); narrator.play() },
                           onNote: { model.focus($0); showComments = true })
                        .frame(minWidth: 400)
                        .background(ReviewPalette.page)
                } else {
                    WelcomePane(open: model.chooseFile).frame(minWidth: 400)
                }
                if showComments {
                    CommentsPane(model: model, dictation: dictation)
                        .frame(minWidth: 255, idealWidth: 305, maxWidth: 350)
                }
            }
            Rectangle().fill(ReviewPalette.border).frame(height: 1)
            PlayerBar(model: model, narrator: narrator) { showComments = true }
        }
        .background(ReviewPalette.chrome)
        .tint(ReviewPalette.tint)
        .overlay {
            if targeted { RoundedRectangle(cornerRadius: 12).strokeBorder(ReviewPalette.tint, style: StrokeStyle(lineWidth: 2, dash: [7, 5])).padding(5).allowsHitTesting(false) }
        }
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url { DispatchQueue.main.async { model.open(url) } }
            }
            return true
        }
        .onChange(of: model.draft?.id) { _, id in if id != nil { showComments = true } }
        .alert("Second Draft", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button { showOutline.toggle() } label: { Image(systemName: "sidebar.left").font(.system(size: 15)) }
                .buttonStyle(ReviewButtonStyle(kind: showOutline ? .selected : .quiet, horizontal: 9))
                .help("Toggle outline").accessibilityLabel("Toggle outline")
            DraftMark(size: 27)
            Text("Second Draft").font(.system(size: 14, weight: .semibold)).foregroundStyle(ReviewPalette.text)
                .fixedSize()
            Rectangle().fill(ReviewPalette.border).frame(width: 1, height: 23).padding(.horizontal, 3)
            if let document = model.document {
                HStack(spacing: 6) {
                    Image(systemName: "doc.text").font(.system(size: 12)).foregroundStyle(ReviewPalette.quiet)
                    Text(document.url.lastPathComponent).font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ReviewPalette.subtle).lineLimit(1).truncationMode(.middle)
                }.help(document.url.path)
            }
            Spacer(minLength: 6)
            if model.reviewSession != nil {
                Button { model.endSession() } label: { Label("End review", systemImage: "stop.circle") }
                    .buttonStyle(ReviewButtonStyle(kind: .secondary)).help("End the temporary review and save comments")
            }
            if model.document != nil {
                Button { model.commentOnSelection(); showComments = true } label: { Label("Comment", systemImage: "bubble.left") }
                    .buttonStyle(ReviewButtonStyle(kind: .secondary))
                    .disabled(model.selection.isEmpty || model.draft != nil)
                    .help("Add comment to selection (⇧⌘M)")
                Button { model.showMetadata.toggle() } label: {
                    Label("Production", systemImage: model.showMetadata ? "eye" : "eye.slash")
                }
                .buttonStyle(ReviewButtonStyle(kind: model.showMetadata ? .selected : .quiet))
                .accessibilityLabel("Production notes")
                .accessibilityValue(model.showMetadata ? "Visible" : "Hidden")
                .help("Show or hide production notes")
            }
            Button { model.chooseFile() } label: { Label("Open", systemImage: "folder") }
                .buttonStyle(ReviewButtonStyle(kind: .primary, horizontal: 14))
                .help("Open Markdown (⌘O)")
            Button { showComments.toggle() } label: { Image(systemName: "sidebar.right").font(.system(size: 15)) }
                .buttonStyle(ReviewButtonStyle(kind: showComments ? .selected : .quiet, horizontal: 9))
                .help("Toggle comments").accessibilityLabel("Toggle comments")
        }
        .padding(.horizontal, 15).padding(.vertical, 12)
        .background(ReviewPalette.card)
    }
}

struct WelcomePane: View {
    let open: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Image(systemName: "doc.text")
                .font(.system(size: 33, weight: .light)).foregroundStyle(ReviewPalette.tint)
                .frame(width: 69, height: 78)
                .background(ReviewPalette.selected, in: RoundedRectangle(cornerRadius: 19))
            VStack(alignment: .leading, spacing: 11) {
                Text("Open your next draft.")
                    .font(.system(size: 39, weight: .regular, design: .serif)).tracking(-1.4)
                    .foregroundStyle(ReviewPalette.text)
                Text("Read, listen and add comments to your Markdown script.")
                    .font(.system(size: 15)).foregroundStyle(ReviewPalette.subtle).lineSpacing(4)
                    .frame(maxWidth: 320, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 9) {
                Button(action: open) { Label("Open Markdown", systemImage: "folder") }
                    .buttonStyle(ReviewButtonStyle(kind: .primary, horizontal: 18, vertical: 12))
                Text("or drop a .md file here").font(.system(size: 12)).foregroundStyle(ReviewPalette.quiet)
            }
        }
        .padding(39).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .background(ReviewPalette.page)
    }
}

struct OutlinePane: View {
    @ObservedObject var model: ReviewModel
    @ObservedObject var narrator: Narrator
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Outline").font(.system(size: 14, weight: .semibold)).foregroundStyle(ReviewPalette.text)
                Spacer()
                if let document = model.document {
                    Image(systemName: "list.bullet.indent").font(.system(size: 13)).foregroundStyle(ReviewPalette.quiet)
                    .help("\(document.narration.count) narration passages")
                }
            }.padding(.horizontal, 17).padding(.top, 19).padding(.bottom, 14)
            if let document = model.document {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(document.blocks) { block in
                            if case .heading(let level) = block.kind {
                                let active = narrator.current?.section == block.text
                                Button { model.scroll(to: block.id) } label: {
                                    HStack(alignment: .top, spacing: 7) {
                                        if level > 2 {
                                            Circle().fill(active ? ReviewPalette.tint : ReviewPalette.quiet.opacity(0.55))
                                                .frame(width: 4, height: 4).padding(.top, 5)
                                        }
                                        Text(block.text)
                                            .font(.system(size: level <= 2 ? 12 : 11.5, weight: active || level <= 2 ? .semibold : .regular))
                                            .foregroundStyle(active ? ReviewPalette.tint : level <= 2 ? ReviewPalette.text : ReviewPalette.subtle)
                                            .multilineTextAlignment(.leading).lineSpacing(2)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        if active { Image(systemName: "waveform").font(.system(size: 10, weight: .semibold)).foregroundStyle(ReviewPalette.tint) }
                                    }
                                    .padding(.leading, level > 2 ? 12 : 0).padding(.horizontal, 9).padding(.vertical, 8)
                                    .background(active ? ReviewPalette.selected : .clear, in: RoundedRectangle(cornerRadius: 7))
                                    .contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        }
                    }.padding(.horizontal, 9).padding(.bottom, 16)
                }
            } else {
                PanelEmptyState(icon: "list.bullet", title: "No script open", detail: "Chapters will appear here.")
            }
            Spacer(minLength: 0)
        }.background(ReviewPalette.chrome)
    }
}

struct CommentsPane: View {
    @ObservedObject var model: ReviewModel
    @ObservedObject var dictation: Dictation
    @FocusState private var editorFocused: Bool
    @State private var dictationPrefix = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 7) {
                Text("Comments").font(.system(size: 14, weight: .semibold)).foregroundStyle(ReviewPalette.text)
                Text("\(model.notes.filter { !$0.resolved }.count)")
                    .font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(ReviewPalette.tint)
                    .padding(.horizontal, 7).padding(.vertical, 3).background(ReviewPalette.selected, in: Capsule())
                Spacer()
                Button { model.exportNotes() } label: { Image(systemName: "square.and.arrow.up").font(.system(size: 14)) }
                    .buttonStyle(ReviewButtonStyle(kind: .quiet, horizontal: 7, vertical: 6))
                    .help("Export review notes as Markdown (⇧⌘E)").disabled(model.document == nil)
            }
            .padding(.bottom, 2)
            Picker("Comment filter", selection: $model.showResolved) {
                Text("Open").tag(false)
                Text("All comments").tag(true)
            }.pickerStyle(.segmented).labelsHidden().controlSize(.regular)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if model.draft != nil { draftEditor.id("active-draft") }
                        let visible = model.notes.filter { model.showResolved || !$0.resolved }
                        if visible.isEmpty && model.draft == nil {
                            PanelEmptyState(icon: "bubble.left.and.bubble.right", title: model.notes.isEmpty ? "No comments yet" : "All caught up", detail: model.notes.isEmpty ? "Select a passage or pause narration to leave a comment." : "Your comments have been resolved.")
                        }
                        ForEach(visible) { note in noteCard(note).id(note.id) }
                    }.padding(.vertical, 2)
                }
                .onChange(of: model.focusedNote) { _, id in if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } } }
                .onChange(of: model.draft?.id) { _, id in if id != nil { withAnimation { proxy.scrollTo("active-draft", anchor: .top) } } }
            }
        }
        .padding(.horizontal, 15).padding(.top, 15).padding(.bottom, 12)
        .background(ReviewPalette.chrome)
        .onChange(of: dictation.transcript) { _, value in
            if model.draft != nil, !value.isEmpty { model.draft?.text = [dictationPrefix, value].filter { !$0.isEmpty }.joined(separator: " ") }
        }
    }

    private func quotation(_ text: String, limit: Int) -> some View {
        HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(ReviewPalette.noteEdge).frame(width: 3)
            Text(text).font(.system(size: 12, design: .serif)).foregroundStyle(ReviewPalette.subtle)
                .lineLimit(limit).multilineTextAlignment(.leading).lineSpacing(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }.fixedSize(horizontal: false, vertical: true)
    }

    private var draftEditor: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(model.draft?.existing == true ? "Edit comment" : "New comment", systemImage: "bubble.left")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(ReviewPalette.tint)
                Spacer(minLength: 0)
                Button { model.cancelDraft() } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
                    .buttonStyle(ReviewButtonStyle(horizontal: 6, vertical: 5)).help("Cancel comment")
            }
            quotation(model.draft?.quote ?? "", limit: 5)
            TextEditor(text: Binding(get: { model.draft?.text ?? "" }, set: { model.draft?.text = $0 }))
                .font(.system(size: 13)).frame(minHeight: 108, maxHeight: 160).focused($editorFocused)
                .scrollContentBackground(.hidden).padding(6)
                .background(ReviewPalette.page, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(editorFocused ? ReviewPalette.tint.opacity(0.65) : ReviewPalette.border))
                .overlay(alignment: .topLeading) {
                    if model.draft?.text.isEmpty == true {
                        Text("Write or dictate a comment…").font(.system(size: 13)).foregroundStyle(ReviewPalette.quiet)
                            .padding(.horizontal, 11).padding(.top, 10).allowsHitTesting(false)
                    }
                }
                .accessibilityLabel("Comment text")
            if !dictation.status.isEmpty {
                HStack(alignment: .top, spacing: 5) {
                    if dictation.recording { Circle().fill(.red).frame(width: 7, height: 7).padding(.top, 3) }
                    Text(dictation.status).font(.system(size: 11)).foregroundStyle(dictation.recording ? Color.red : ReviewPalette.subtle)
                }
            }
            HStack(spacing: 7) {
                Button {
                    if dictation.recording { dictation.stop() }
                    else { dictationPrefix = model.draft?.text ?? ""; Task { await dictation.start() } }
                } label: { Label(dictation.recording ? "Stop" : "Dictate", systemImage: dictation.recording ? "stop.circle.fill" : "mic") }
                    .buttonStyle(ReviewButtonStyle(kind: .secondary, horizontal: 9))
                Spacer(minLength: 0)
                Button("Save comment") { model.saveDraft() }
                    .buttonStyle(ReviewButtonStyle(kind: .primary))
                    .disabled(model.draft?.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            }
        }.padding(12)
            .background(ReviewPalette.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ReviewPalette.tint.opacity(0.45)))
            .onAppear { dictationPrefix = model.draft?.text ?? ""; editorFocused = true }
    }

    private func noteCard(_ note: ReviewNote) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 6) {
                Image(systemName: note.resolved ? "checkmark.circle.fill" : "bubble.left.fill")
                    .font(.system(size: 11)).foregroundStyle(note.resolved ? ReviewPalette.quiet : ReviewPalette.tint)
                Text(note.resolved ? "Resolved" : "Line \(note.anchors.first?.line ?? 0)")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(ReviewPalette.quiet)
                Spacer()
                Button { model.toggleResolved(note) } label: { Image(systemName: note.resolved ? "arrow.uturn.backward.circle" : "checkmark.circle") }
                    .buttonStyle(ReviewButtonStyle(horizontal: 4, vertical: 4))
                    .help(note.resolved ? "Reopen comment" : "Resolve comment")
                Menu {
                    Button("Edit") { model.edit(note) }
                    Button("Delete", role: .destructive) { model.delete(note) }
                } label: { Image(systemName: "ellipsis").font(.system(size: 14)) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
            Button { model.focus(note) } label: { quotation(note.quote, limit: 4) }.buttonStyle(.plain).help("Go to passage")
            Text(note.text).font(.system(size: 13)).foregroundStyle(ReviewPalette.text).lineSpacing(3)
                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(12)
            .background(ReviewPalette.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(model.focusedNote == note.id ? ReviewPalette.tint.opacity(0.7) : ReviewPalette.border))
            .opacity(note.resolved ? 0.72 : 1)
    }
}

struct PlayerBar: View {
    @ObservedObject var model: ReviewModel
    @ObservedObject var narrator: Narrator
    let showComments: () -> Void
    private var ready: Bool { narrator.current != nil }
    private var position: String { "\(narrator.passages.isEmpty ? 0 : narrator.index + 1) / \(narrator.passages.count)" }

    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 10) {
                Slider(value: Binding(get: { Double(narrator.index) }, set: { narrator.seek(Int($0.rounded())) }), in: 0...Double(max(1, narrator.passages.count - 1)), step: 1)
                    .disabled(narrator.passages.count < 2).accessibilityLabel("Narration position").controlSize(.small)
                Text(position).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(ReviewPalette.subtle)
                    .frame(minWidth: 62, alignment: .trailing)
            }
            HStack(spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: narrator.playing || narrator.preparing ? "waveform" : "headphones")
                        .font(.system(size: 18, weight: .medium)).foregroundStyle(ReviewPalette.tint)
                        .frame(width: 42, height: 42)
                        .background(ReviewPalette.selected, in: RoundedRectangle(cornerRadius: 11))
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            if narrator.playing { Circle().fill(ReviewPalette.tint).frame(width: 6, height: 6) }
                            Text(narrator.preparing ? "Preparing AI narration" : narrator.playing ? "Reading aloud" : ready ? "Narration paused" : "Narration")
                                .font(.system(size: 10, weight: .semibold)).foregroundStyle(ReviewPalette.quiet)
                        }
                        Text(narrator.current?.section.isEmpty == false ? narrator.current?.section ?? "" : model.document == nil ? "Open a script to listen" : "Ready to listen")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(ReviewPalette.text).lineLimit(1)
                        if let error = narrator.error {
                            Text(error).font(.system(size: 10)).foregroundStyle(.red).lineLimit(2).help(error)
                        } else if !model.status.isEmpty { Text(model.status).font(.system(size: 10)).foregroundStyle(ReviewPalette.subtle).lineLimit(1) }
                    }
                }.frame(minWidth: 135, idealWidth: 250, maxWidth: 270, alignment: .leading)
                Spacer(minLength: 7)
                HStack(spacing: 10) {
                    Button { narrator.seek(narrator.index - 1) } label: { Image(systemName: "backward.end.fill").font(.system(size: 15)) }
                        .buttonStyle(ReviewButtonStyle(horizontal: 7, vertical: 8)).help("Previous passage").accessibilityLabel("Previous passage")
                    Button { model.dictation.stop(); narrator.toggle() } label: {
                        Image(systemName: narrator.playing || narrator.preparing ? "pause.fill" : "play.fill").font(.system(size: 18, weight: .semibold))
                            .offset(x: narrator.playing || narrator.preparing ? 0 : 1).frame(width: 46, height: 46)
                            .background(ReviewPalette.action, in: Circle()).foregroundStyle(.white)
                            .shadow(color: ReviewPalette.action.opacity(0.18), radius: 6, y: 2)
                    }.buttonStyle(.plain).help(narrator.playing || narrator.preparing ? "Pause narration" : "Play narration")
                        .accessibilityLabel(narrator.playing || narrator.preparing ? "Pause narration" : "Play narration")
                        .opacity(ready && model.draft == nil ? 1 : 0.43)
                    Button { narrator.seek(narrator.index + 1) } label: { Image(systemName: "forward.end.fill").font(.system(size: 15)) }
                        .buttonStyle(ReviewButtonStyle(horizontal: 7, vertical: 8)).help("Next passage").accessibilityLabel("Next passage")
                }.disabled(!ready || model.draft != nil)
                Button { model.commentWhileListening(); showComments() } label: { Label("Pause & comment", systemImage: "mic") }
                    .buttonStyle(ReviewButtonStyle(kind: .secondary, horizontal: 12, vertical: 10))
                    .disabled(!ready || model.draft != nil).help("Pause playback and dictate a comment (⇧⌘D)")
                Spacer(minLength: 7)
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Engine").font(.system(size: 10, weight: .medium)).foregroundStyle(ReviewPalette.quiet)
                        Picker("Engine", selection: Binding(get: { narrator.provider }, set: { narrator.changeProvider($0) })) {
                            Text("macOS").tag(NarrationProvider.macOS)
                            Text("OpenAI").tag(NarrationProvider.openAI)
                            if narrator.provider == .assistant { Text("Chat voice").tag(NarrationProvider.assistant) }
                        }.frame(width: 93).labelsHidden().controlSize(.small).help("Choose offline or AI-generated documentary narration")
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Voice").font(.system(size: 10, weight: .medium)).foregroundStyle(ReviewPalette.quiet)
                        if narrator.provider == .openAI {
                            Picker("Voice", selection: Binding(get: { narrator.documentaryVoice }, set: { narrator.changeDocumentaryVoice($0) })) {
                                ForEach(DocumentaryClient.voices, id: \.self) { Text($0.capitalized).tag($0) }
                            }.frame(width: 90).labelsHidden().help("AI-generated documentary voice").controlSize(.small)
                        } else {
                            Picker("Voice", selection: Binding(get: { narrator.voiceID }, set: { narrator.changeVoice($0) })) {
                                Text("Automatic").tag("")
                                ForEach(narrator.voices, id: \.identifier) { voice in Text("\(voice.name) (\(voice.language))").tag(voice.identifier) }
                            }.frame(maxWidth: 115).labelsHidden().help("Narrator voice").controlSize(.small)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Speed").font(.system(size: 10, weight: .medium)).foregroundStyle(ReviewPalette.quiet)
                        Picker("Speed", selection: Binding(get: { narrator.speed }, set: { narrator.changeSpeed($0) })) {
                            ForEach([0.75, 0.85, 1.0, 1.15, 1.3, 1.5], id: \.self) { speed in Text("\(speed.formatted())×").tag(speed) }
                        }.frame(width: 66).labelsHidden().help("Narration speed").controlSize(.small)
                    }
                }
            }
        }.padding(.horizontal, 19).padding(.vertical, 11)
            .background(ReviewPalette.card)
    }
}
