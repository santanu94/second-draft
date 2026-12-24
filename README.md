# Second Draft

A native macOS script review app for Markdown YouTube and documentary scripts. Built with SwiftUI, AppKit, AVFoundation and Speech. Runs on macOS 14 or newer.

## Download and launch

Download the app ZIP from [GitHub Releases](https://github.com/santanu94/second-draft/releases), extract it, move **Second Draft.app** to Applications, and open it once. The current macOS builds support Apple Silicon Macs running macOS 14 or newer. It is ad-hoc signed and has no Developer ID notarization; on first launch macOS may require approval in System Settings → Privacy & Security.

## Build from source

Requires Apple's Command Line Tools (`xcode-select --install` if needed).

```sh
./bin/build-app
./bin/second-draft
```

The build creates a signed local application at `build/Second Draft.app`. Double-click it in Finder whenever you want to review a script. The first use of dictation requests microphone and speech recognition permissions.

## Review a script

1. Open a `.md` or `.markdown` file with the toolbar, Command-O, Finder's Open With menu, or drag a file into the window.
2. Select a passage (including multiple paragraphs) and choose **Comment** in the toolbar, right-click **Add Comment**, or press Command-Shift-M.
3. Press Play to listen. Right-click a passage and choose **Read from Here** to start at that paragraph. Chapter navigation, a passage slider, previous/next controls and narrator voice/speed settings are available.
4. Choose **Pause & Comment** or Command-Shift-D while listening. Second Draft pauses playback and opens a comment attached to the current sentence. Dictate, review and edit the transcript, and click Save. Press Play to resume from the most recent spoken word.
5. Resolve, reopen, edit, or delete comments in the review pane. Use the export button or Command-Shift-E to download a Markdown review that includes the selected quotes and source line numbers for the next revision.

Second Draft recognizes the Claude YouTube script convention of spoken paragraphs marked with `>` and skips section headings, pacing instructions, cut markers, archive, B-roll, graphics and source/retention appendices. Ordinary Markdown without blockquotes is also supported. Show Production Notes displays the material for reference while narration continues to use only the spoken passages.

Second Draft offers macOS voices and an OpenAI documentary narration engine. To add higher-quality voices, use System Settings → Accessibility → Spoken Content → System Voice. The offline engine prefers a premium US English voice when one is installed and offers all available English voices. Dictation uses Apple's speech recognition, preferring on-device transcription when available. You can also use the macOS Dictation keyboard shortcut inside the comment editor.

Comments are saved automatically when you press Save, in `~/Library/Application Support/Second Draft/Reviews`. They are tied to the absolute script path and exact Markdown version. The source script is never modified. Export the review before revising the document; edited source versions start with a fresh review. The exported Markdown is suitable for supplying to your next writing session.

## Narration through your assistant's voice

The Second Draft MCP skill uses `provider: "assistant"` for an assistant-hosted review. Open a temporary voice-enabled Codex chat, start a review, and have ChatGPT narrate the spoken passage returned by `read_passage`. Ask it to continue, repeat, or add a comment. The app exposes a single narration passage on demand; generated comments are saved with an anchor to that passage or quoted text. The review uses the host's existing voice. Host voice capabilities and turn-taking are controlled by ChatGPT or Claude. Only the temporary chat should request passage text.

## Optional app-powered OpenAI documentary narration (v0.2)

Open **Second Draft → Settings** (Command-,), paste your OpenAI API key into the secure field, and save it. The key is stored in macOS Keychain; an `OPENAI_API_KEY` environment variable is also supported for developer runs. The selected voice engine is available in the player. Choose **OpenAI** for documentary narration with Cedar, Marin, or another supported voice, and **macOS** for offline narration.

The app generates AI narration per sentence using OpenAI's Realtime API (`gpt-realtime-2.1-mini`), with instructions for measured documentary pacing, natural emphasis and accurate reading. It prepares the next sentence during playback, and retains only a bounded audio cache in memory. Pausing retains the position within the current sentence. Comments use the actual sentence anchor. Ending the review clears the audio and review session. Only spoken script passages are sent to OpenAI, and audio requests are outside the default conversation history. The API has separate usage-based billing and needs an API key and internet connection. The app does not access ChatGPT's consumer Voice stream or Claude's subscription voice directly. Generative voice models may occasionally vary the exact delivery of text; use the offline narrator when strict spoken punctuation or pronunciation is essential.

## ChatGPT / Codex and Claude integration

Install the app, then download and extract the skills ZIP from the same release. Run the included installer from Terminal:

```sh
./install-integrations
```

If building v0.2 from source, use these commands in the repository instead:

```sh
./bin/install-integrations --replace
./bin/install-mcp
```

The installer copies the shared skill and its launcher into `~/.codex/skills/second-draft` and `~/.claude/skills/second-draft`. Use `--replace` to update a previously installed version. Restart or open a new session in the assistants so they discover the skill. In a tool-enabled session, ask “Read out my latest script” or invoke the skill directly. With v0.2, `install-mcp` registers the local MCP server for Codex, Claude Code and Claude Desktop. The server runs inside the installed app bundle with no Node or Python runtime dependency. Start a new local session (restart Claude Desktop if necessary). The assistant resolves the file path and invokes `start_review`; the skill launcher remains an alternative when MCP is unavailable. From the source repository, the development CLI is also available:

```sh
./bin/second-draft read '/absolute/path/to/script.md'
./bin/second-draft review '/absolute/path/to/script.md'
```

The CLI opens the native app independently and returns immediately. The local MCP server exposes five tools (`start_review`, `review_control`, `read_passage`, `add_comment`, `end_review`). The parent does not need the script or comments. Control calls return only session metadata; assistant voice mode also returns one spoken passage at a time on an explicit `read_passage` call. The local app uses its private per-user control directory and saves comments separately from session state.

For ChatGPT/Codex, open a temporary side chat or a separate voice-capable task and ask it to start a Second Draft review. ChatGPT Voice can transfer to another supported task and return to the original task. For Claude Desktop or Claude Code, use a fresh local chat/session for the review. Both clients can pause, continue, navigate, dictate, save comments and end a review through MCP. The app's temporary session expires on `end_review`, which stops audio, saves an existing comment draft, clears the loaded script, and retains saved comments. The host itself owns its conversation history; closing a side chat, returning to a parent task, or deleting a chat requires the host's own supported controls. The server never imports the review transcript to the parent. The skill describes the return workflow and reports only a minimal result. Normal browser conversations without a local execution host cannot access this local MCP server.

To use these comments for a rewrite, first export the review Markdown, then provide it and the script to your chosen writing session.

## Verification

```sh
./bin/verify
```

The tests cover spoken-only parsing, metadata exclusions, plain Markdown fallback, durable annotations, sentence anchors and the generated audio container. Test the bundled MCP protocol after building with `python3 Tests/verify_mcp.py`. To exercise a fresh review inside the local app without API calls, use `python3 Tests/verify_mcp.py --session` (close any other v0.2 instance first; a synthetic sample script will be opened and annotated).
