import Foundation

@main
struct ScriptTests {
    static func main() throws {
        let url = URL(fileURLWithPath: "/tmp/script.md")
        let example = """
        # Video title
        ## Script Metadata
        - Target length: 12 minutes
        ## Hook (0:00–0:30)
        [B-ROLL CUE: Street scene]
        > This is **spoken**. [VERIFY: fact]
        >
        > So is this [link](https://example.com).
        > ✂️ **BREAK → CHUNK 9** · cut hidden by graphic
        [ARCHIVE: interview]
        ## Fact-check Notes
        > This is a sourced quotation, not narration.
        ### Sources
        > Also excluded.
        """
        let parsed = ScriptParser.parse(example, url: url)
        precondition(parsed.title == "Video title")
        precondition(parsed.narration.map(\.text) == ["This is spoken.", "So is this link."])
        precondition(parsed.narration.map(\.id) == [6, 8])
        precondition(parsed.blocks.contains { $0.kind == .metadata && $0.text.contains("ARCHIVE") })
        let plain = ScriptParser.parse("# Title\n\nThis is ordinary Markdown.\nContinues here.\n\n[GRAPHIC: show chart]\n\n## Sources\nResearch notes", url: url)
        precondition(plain.narration.map(\.text) == ["This is ordinary Markdown. Continues here."])
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ReviewStore(directory: directory)
        let note = ReviewNote(id: UUID(), anchors: [.init(line: 6, start: 0, length: 4, quote: "This")], text: "Rewrite the opening", created: Date(), resolved: false)
        try store.save([note], for: parsed)
        let loaded = try store.load(parsed)
        precondition(loaded == [note])
        precondition(store.markdown([note], for: parsed).contains("Rewrite the opening"))
        let revised = ScriptParser.parse("> This is a new sentence.", url: url)
        let newReview = try store.load(revised)
        precondition(newReview.isEmpty)
        let narration = "This is the first sentence. Here is another."
        let clips = DocumentaryClip.sentences(in: narration)
        precondition(clips.count == 2)
        precondition(clips.map { (narration as NSString).substring(with: $0.range) } == clips.map(\.text))
        let wave = DocumentaryClient.waveFile(pcm: Data([1, 0, 2, 0]))
        precondition(wave.count == 48)
        precondition(String(decoding: wave.prefix(4), as: UTF8.self) == "RIFF")
        precondition(String(decoding: wave[8..<12], as: UTF8.self) == "WAVE")
        precondition(wave.suffix(4) == Data([1, 0, 2, 0]))
        print("All parser, review storage, sentence anchor and audio container checks passed.")
        for path in CommandLine.arguments.dropFirst() {
            let file = URL(fileURLWithPath: path)
            let script = ScriptParser.parse(try String(contentsOf: file, encoding: .utf8), url: file)
            precondition(!script.narration.isEmpty)
            precondition(!script.narration.contains { $0.text.hasPrefix("[B-ROLL") || $0.text.hasPrefix("[GRAPHIC") || $0.text.hasPrefix("[ARCHIVE") || $0.text.hasPrefix("✂") || $0.text.hasPrefix("🎬") })
            print("\(file.deletingLastPathComponent().lastPathComponent)/\(file.lastPathComponent): \(script.narration.count) spoken passages, \(script.wordCount) words")
        }
    }
}
