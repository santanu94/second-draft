import Foundation
import SecondDraftControl
import Darwin

private let version = "0.2.0"
private let supported = ["2026-07-28", "2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
private let serverInfo = ["name": "second-draft", "version": version]
private let direction = "Second Draft controls a local macOS review session. Review tools return session metadata; read_passage exposes one spoken passage only in assistant voice mode. Use a separate review chat and never request passages in the parent chat."
private let sessionProperty: [String: Any] = ["type": "string", "description": "Session UUID returned by start_review"]
private func schema(_ properties: [String: Any], required: [String]) -> [String: Any] {
    ["type": "object", "properties": properties, "required": required, "additionalProperties": false]
}
private let tools: [[String: Any]] = [
    ["name": "start_review", "description": "Open an existing Markdown script in Second Draft and start a new isolated review. Returns only a session ID and status. OpenAI narration requires the user's configured API key and may incur API usage charges.", "inputSchema": schema([
        "path": ["type": "string", "description": "Absolute path of the Markdown script"],
        "provider": ["type": "string", "enum": ["assistant", "openai", "macos"], "description": "assistant uses the host chat’s existing Voice, openai uses the app API, macos uses system speech; defaults to the app preference"],
        "autoplay": ["type": "boolean", "default": true]
    ], required: ["path"])],
    ["name": "review_control", "description": "Pause, resume, seek, start/finish native dictation, or get minimal status for the current review session.", "inputSchema": schema([
        "session": sessionProperty,
        "action": ["type": "string", "enum": ["pause", "resume", "next", "previous", "seek", "dictate", "save_comment", "cancel_comment", "status"]],
        "position": ["type": "integer", "minimum": 1, "description": "One-based narration passage, required when action is seek"]
    ], required: ["session", "action"])],
    ["name": "read_passage", "description": "In assistant voice mode only, retrieve one spoken passage for the host to narrate verbatim. Call exclusively in the temporary review chat. Production metadata is excluded. Use current for the first or repeated passage and next to advance after reading.", "inputSchema": schema([
        "session": sessionProperty, "action": ["type": "string", "enum": ["current", "next", "previous"]]
    ], required: ["session", "action"])],
    ["name": "add_comment", "description": "Save the user's feedback against the current sentence or passage. In assistant voice mode, attach to the current passage or an exact quoted substring of that passage.", "inputSchema": schema([
        "session": sessionProperty, "text": ["type": "string", "minLength": 1], "quote": ["type": "string", "description": "Optional exact phrase from the current spoken passage, for a narrower comment anchor"]
    ], required: ["session", "text"])],
    ["name": "end_review", "description": "End the temporary review, stop audio and release its session ID. Saved comments remain on disk. Returns a comment count, never the script or comment contents.", "inputSchema": schema(["session": sessionProperty], required: ["session"])]
]

struct MCPFailure: Error, LocalizedError { let message: String; var errorDescription: String? { message } }

private func openApp() throws {
    let app = ProcessInfo.processInfo.environment["SECOND_DRAFT_APP"] ?? "/Applications/Second Draft.app"
    guard FileManager.default.fileExists(atPath: app) else { throw MCPFailure(message: "Install Second Draft 0.2 or set SECOND_DRAFT_APP to its app bundle.") }
    let process = Process(); process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    process.arguments = ["-a", app]; process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
    try process.run(); process.waitUntilExit()
    if process.terminationStatus != 0 { throw MCPFailure(message: "Could not open Second Draft.") }
}

private func execute(_ request: ReviewRequest) throws -> ReviewResponse {
    let directory = ControlDirectory(); try directory.prepare()
    if request.command == "start" { try openApp() }
    let requestURL = directory.request(request.id), responseURL = directory.response(request.id)
    defer { try? FileManager.default.removeItem(at: requestURL); try? FileManager.default.removeItem(at: responseURL) }
    try JSONEncoder().encode(request).write(to: requestURL, options: .atomic)
    while Date() < request.deadline {
        if let data = try? Data(contentsOf: responseURL) { return try JSONDecoder().decode(ReviewResponse.self, from: data) }
        Thread.sleep(forTimeInterval: 0.12)
    }
    throw MCPFailure(message: "Second Draft did not respond. Open the v0.2 app, close any old development instances, and retry.")
}

private func call(_ name: String, args: [String: Any]) throws -> ReviewResponse {
    if name == "start_review" {
        guard let path = args["path"] as? String, path.hasPrefix("/"), ["md", "markdown"].contains(URL(fileURLWithPath: path).pathExtension.lowercased()), FileManager.default.fileExists(atPath: path) else { throw MCPFailure(message: "Provide an existing absolute Markdown file path.") }
        let provider = (args["provider"] as? String).flatMap(NarrationProvider.init(rawValue:))
        if args["provider"] != nil, provider == nil { throw MCPFailure(message: "Unknown narration provider.") }
        return try execute(.init(command: "start", path: path, provider: provider, autoplay: args["autoplay"] as? Bool ?? true))
    }
    guard let raw = args["session"] as? String, let session = UUID(uuidString: raw) else { throw MCPFailure(message: "A valid review session ID is required.") }
    switch name {
    case "review_control":
        guard let action = args["action"] as? String, ["pause", "resume", "next", "previous", "seek", "dictate", "save_comment", "cancel_comment", "status"].contains(action) else { throw MCPFailure(message: "Unknown review action.") }
        let position = args["position"] as? Int
        if action == "seek", (position ?? 0) < 1 { throw MCPFailure(message: "Seek requires a positive passage position.") }
        return try execute(.init(command: action, session: session, position: position))
    case "read_passage":
        guard let action = args["action"] as? String, ["current", "next", "previous"].contains(action) else { throw MCPFailure(message: "Choose current, next, or previous.") }
        return try execute(.init(command: "read_" + action, session: session))
    case "add_comment":
        guard let text = args["text"] as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw MCPFailure(message: "Comment text is required.") }
        return try execute(.init(command: "comment", session: session, text: text, quote: args["quote"] as? String))
    case "end_review": return try execute(.init(command: "end", session: session))
    default: throw MCPFailure(message: "Unknown tool.")
    }
}

private func send(_ value: [String: Any]) {
    guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]), let line = String(data: data, encoding: .utf8) else { return }
    print(line); fflush(stdout)
}
private func respond(_ id: Any, result: [String: Any], modern: Bool = false) {
    var result = result
    if modern {
        result["resultType"] = "complete"
        result["_meta"] = ["io.modelcontextprotocol/serverInfo": serverInfo, "io.modelcontextprotocol/protocolVersion": supported[0]]
    }
    send(["jsonrpc": "2.0", "id": id, "result": result])
}
private func rpcError(_ id: Any, code: Int, message: String, data: [String: Any]? = nil) {
    var error: [String: Any] = ["code": code, "message": message]; if let data { error["data"] = data }
    send(["jsonrpc": "2.0", "id": id, "error": error])
}

var modernDiscovered = false
while let line = readLine() {
    guard let data = line.data(using: .utf8), let rpc = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let method = rpc["method"] as? String else { rpcError(NSNull(), code: -32700, message: "Invalid JSON-RPC request"); continue }
    guard let id = rpc["id"] else { continue }
    let params = rpc["params"] as? [String: Any] ?? [:]
    let meta = params["_meta"] as? [String: Any] ?? [:]
    let requested = meta["io.modelcontextprotocol/protocolVersion"] as? String
    if method == "server/discover" { modernDiscovered = true }
    if method == "initialize" { modernDiscovered = false }
    let modern = requested == supported[0] || (requested == nil && modernDiscovered)
    if let requested, !supported.contains(requested) { rpcError(id, code: -32022, message: "Unsupported protocol version", data: ["supported": supported, "requested": requested]); continue }
    switch method {
    case "server/discover": respond(id, result: ["supportedVersions": supported, "capabilities": ["tools": [String: Any]()], "instructions": direction, "ttlMs": 0, "cacheScope": "private"], modern: true)
    case "initialize":
        let offered = params["protocolVersion"] as? String ?? supported[1]
        let selected = supported.dropFirst().contains(offered) ? offered : supported[1]
        respond(id, result: ["protocolVersion": selected, "capabilities": ["tools": [String: Any]()], "serverInfo": serverInfo, "instructions": direction])
    case "ping": respond(id, result: [:], modern: modern)
    case "tools/list":
        var result: [String: Any] = ["tools": tools]
        if modern { result["ttlMs"] = 0; result["cacheScope"] = "private" }
        respond(id, result: result, modern: modern)
    case "tools/call":
        do {
            guard let name = params["name"] as? String else { throw MCPFailure(message: "Tool name is required.") }
            let response = try call(name, args: params["arguments"] as? [String: Any] ?? [:])
            let json = String(data: try JSONEncoder().encode(response), encoding: .utf8) ?? response.message
            respond(id, result: ["content": [["type": "text", "text": json]], "isError": !response.ok], modern: modern)
        } catch { respond(id, result: ["content": [["type": "text", "text": error.localizedDescription]], "isError": true], modern: modern) }
    default: rpcError(id, code: -32601, message: "Method not found")
    }
}
