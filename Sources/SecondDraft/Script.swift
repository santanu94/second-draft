import Foundation
import CryptoKit

struct ScriptBlock: Identifiable, Equatable {
    enum Kind: Equatable { case heading(Int), narration, metadata }
    let id: Int
    let kind: Kind
    let text: String
    let section: String
}

struct ScriptDocument: Equatable {
    let url: URL
    let title: String
    let fingerprint: String
    let blocks: [ScriptBlock]
    var narration: [ScriptBlock] { blocks.filter { $0.kind == .narration } }
    var wordCount: Int { narration.reduce(0) { $0 + $1.text.split(whereSeparator: \.isWhitespace).count } }
}

struct Anchor: Codable, Hashable {
    let line: Int
    let start: Int
    let length: Int
    let quote: String
}

struct ReviewNote: Codable, Identifiable, Equatable {
    let id: UUID
    var anchors: [Anchor]
    var text: String
    var created: Date
    var resolved: Bool
    var quote: String { anchors.map(\.quote).joined(separator: "\n\n") }
}

struct ScriptParser {
    private static let appendix = #"(?i)^(?:script metadata|pattern interrupt log|retention risk map|editor(?:'s)? notes|fact[- ]check(?:ing)?(?: notes)?|sources|references|research notes|production notes|verification|appendix)\b"#
    private static let production = #"(?i)\[(?:[AB][ -]ROLL|ARCHIVE|GRAPHICS?|HEADLINE|TITLE CARD|CHANNEL INTRO|PACING|SOUND|CAMERA|UNEXPECTED STAT|VISUAL|ON.SCREEN|MUSIC|TRANSITION|VERIFY|CUT|EDITOR|SCREEN RECORDING)\b[^\]]*\]"#

    static func clean(_ value: String) -> String {
        value.replacingOccurrences(of: production, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"!\[[^\]]*\]\([^)]*\)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"\[\^[^\]]+\]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(\*\*|__|~~|`)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?<!\w)[*_](?=\S)|(?<=\S)[*_](?!\w)"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func parse(_ markdown: String, url: URL) -> ScriptDocument {
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        let hasQuotes = lines.contains { $0.range(of: #"^\s*>\s*\S"#, options: .regularExpression) != nil }
        var title = url.deletingPathExtension().lastPathComponent
        var foundTitle = false
        var section = ""
        var excludedLevel: Int?
        var fenced = false
        var blocks: [ScriptBlock] = []
        var pending: [String] = []
        var pendingLine = 0
        func flush() {
            let text = clean(pending.joined(separator: " "))
            if !text.isEmpty { blocks.append(.init(id: pendingLine, kind: .narration, text: text, section: section)) }
            pending.removeAll()
        }
        func appendMetadata(_ line: String, number: Int) {
            if !line.isEmpty { blocks.append(.init(id: number, kind: .metadata, text: line, section: section)) }
        }
        for (offset, raw) in lines.enumerated() {
            let number = offset + 1
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                flush(); fenced.toggle(); appendMetadata(line, number: number); continue
            }
            if fenced { appendMetadata(line, number: number); continue }
            let level = line.prefix(while: { $0 == "#" }).count
            if (1...6).contains(level), line.dropFirst(level).first == " " {
                flush()
                let heading = clean(String(line.dropFirst(level + 1)))
                if level == 1 && !foundTitle { title = heading; foundTitle = true; continue }
                if let excluded = excludedLevel, level <= excluded { excludedLevel = nil }
                if heading.range(of: appendix, options: .regularExpression) != nil { excludedLevel = level }
                if excludedLevel != nil { appendMetadata(line, number: number) }
                else { section = heading; blocks.append(.init(id: number, kind: .heading(level), text: heading, section: section)) }
                continue
            }
            if excludedLevel != nil { flush(); appendMetadata(line, number: number); continue }
            let isQuote = line.hasPrefix(">")
            let content = isQuote ? String(line.dropFirst()).trimmingCharacters(in: .whitespaces) : line
            if content.isEmpty { flush(); continue }
            let isMetadata = content.range(of: #"^(?:\[|\*\*[^*]+:\*\*|[-*+]\s|\d+\.\s|\||---|✂|🎬|<!--)"#, options: .regularExpression) != nil
            let isQuotedCue = isQuote && (content.unicodeScalars.first.map { [0x2702, 0x1F3AC].contains($0.value) } == true || content.range(of: production, options: .regularExpression).map { $0.lowerBound == content.startIndex && $0.upperBound == content.endIndex } == true)
            if (isQuote && !isQuotedCue) || (!hasQuotes && !isMetadata) {
                if pending.isEmpty { pendingLine = number }
                pending.append(content)
            } else { flush(); appendMetadata(line, number: number) }
        }
        flush()
        let fingerprint = SHA256.hash(data: Data(markdown.utf8)).map { String(format: "%02x", $0) }.joined()
        return ScriptDocument(url: url, title: title, fingerprint: fingerprint, blocks: blocks)
    }
}

struct ReviewStore {
    let directory: URL
    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Second Draft/Reviews", isDirectory: true)
    }
    func path(for document: ScriptDocument) -> URL {
        let identity = document.url.standardizedFileURL.path + "\n" + document.fingerprint
        let key = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(key + ".json")
    }
    func load(_ document: ScriptDocument) throws -> [ReviewNote] {
        let file = path(for: document)
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        return try JSONDecoder().decode([ReviewNote].self, from: Data(contentsOf: file))
    }
    func save(_ notes: [ReviewNote], for document: ScriptDocument) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(notes).write(to: path(for: document), options: .atomic)
    }
    func markdown(_ notes: [ReviewNote], for document: ScriptDocument) -> String {
        var result = "# Review notes — \(document.title)\n\nScript: \(document.url.path)\n\n\(notes.filter { !$0.resolved }.count) open comments\n"
        for (index, note) in notes.enumerated() {
            let lines = note.anchors.map { String($0.line) }.joined(separator: ", ")
            result += "\n## \(index + 1). Line \(lines) — \(note.resolved ? "Resolved" : "Open")\n\n"
            result += note.quote.components(separatedBy: "\n").map { "> " + $0 }.joined(separator: "\n")
            result += "\n\n\(note.text)\n"
        }
        return result
    }
}
