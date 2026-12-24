import Foundation

public enum NarrationProvider: String, Codable, CaseIterable, Identifiable {
    case macOS = "macos"
    case openAI = "openai"
    case assistant = "assistant"
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .openAI: return "OpenAI · Documentary"
        case .macOS: return "macOS · Offline"
        case .assistant: return "Chat assistant · Voice"
        }
    }
}

public struct ReviewRequest: Codable {
    public let id: UUID
    public let command: String
    public let session: UUID?
    public let path: String?
    public let provider: NarrationProvider?
    public let autoplay: Bool?
    public let text: String?
    public let position: Int?
    public let quote: String?
    public let deadline: Date

    public init(command: String, session: UUID? = nil, path: String? = nil, provider: NarrationProvider? = nil,
                autoplay: Bool? = nil, text: String? = nil, position: Int? = nil, quote: String? = nil) {
        self.id = UUID(); self.command = command; self.session = session; self.path = path
        self.provider = provider; self.autoplay = autoplay; self.text = text; self.position = position
        self.quote = quote
        self.deadline = Date().addingTimeInterval(45)
    }
}

public struct ReviewResponse: Codable {
    public let ok: Bool
    public let message: String
    public let session: UUID?
    public let provider: NarrationProvider?
    public let narration: String?
    public let position: Int?
    public let passages: Int?
    public let savedComments: Int?
    public let draftOpen: Bool?
    public let spokenText: String?
    public let finished: Bool?

    public init(ok: Bool, message: String, session: UUID? = nil, provider: NarrationProvider? = nil,
                narration: String? = nil, position: Int? = nil, passages: Int? = nil, savedComments: Int? = nil, draftOpen: Bool? = nil, spokenText: String? = nil, finished: Bool? = nil) {
        self.ok = ok; self.message = message; self.session = session; self.provider = provider
        self.narration = narration; self.position = position; self.passages = passages
        self.savedComments = savedComments; self.draftOpen = draftOpen; self.spokenText = spokenText; self.finished = finished
    }
}

public struct ControlDirectory {
    public let root: URL
    public init(root: URL? = nil) {
        self.root = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Second Draft/Control", isDirectory: true)
    }
    public func prepare() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let values = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else { throw CocoaError(.fileWriteInvalidFileName) }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
    }
    public func request(_ id: UUID) -> URL { root.appendingPathComponent("\(id.uuidString).request.json") }
    public func response(_ id: UUID) -> URL { root.appendingPathComponent("\(id.uuidString).response.json") }
    public var lock: URL { root.appendingPathComponent("owner.lock") }
}
