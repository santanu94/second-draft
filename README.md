# Second Draft

A native macOS script review app for Markdown YouTube and documentary scripts. Built with SwiftUI, AppKit, AVFoundation and Speech. Runs on macOS 14 or newer.

## Download and launch

Download the app ZIP from [GitHub Releases](https://github.com/santanu94/second-draft/releases), extract it, move **Second Draft.app** to Applications, and open it once. The current macOS builds support Apple Silicon Macs running macOS 14 or newer. It is ad-hoc signed and has no Developer ID notarization; on first launch macOS may require approval in System Settings → Privacy & Security.

## Connect ChatGPT / Codex and Claude

1. Install and open **Second Draft.app** from [GitHub Releases](https://github.com/santanu94/second-draft/releases/latest).
2. From that same release, download and extract the **skills ZIP**. In Terminal, `cd` into the extracted `Second-Draft-Skills-v0.2.0` folder. Run both included installers:

   ```sh
   ./install-mcp
   ./install-integrations --replace
   ```

   `install-mcp` uses `python3` to update the Claude configuration files. It registers the local `second-draft` MCP server with Codex, Claude Code, and Claude Desktop. `install-integrations` installs the `second-draft` skill in Codex and Claude Code. If you installed the app in a custom location, pass its path to `install-mcp`, for example `./install-mcp "$HOME/Applications/Second Draft.app"`.
3. Start a fresh local Codex or Claude Code chat. For Claude Desktop, quit and reopen Claude so it loads its MCP configuration.

| Client | How to use Second Draft |
| --- | --- |
| **ChatGPT desktop / Codex** | Open a local Codex chat. In a temporary side chat or separate local task with Voice available, start Voice and say “Use the Second Draft skill to read my script.” In text you can invoke `$second-draft` and provide the Markdown path. |
| **Claude Code** | Open a fresh local session and run `/second-draft` with the script path, or ask Claude to use the Second Draft skill. Run `/mcp` to verify that `second-draft` is connected. |
| **Claude Desktop** | In a fresh chat, look for `second-draft` in the available tools. Ask “Use the Second Draft MCP tools to open `/absolute/path/to/script.md`.” Claude Desktop uses the MCP connection directly. |

Second Draft serves local files through the installed app. For ChatGPT, use a local Codex task in the desktop app. Host voice and tool availability depend on the client. In a text-only review, ask the assistant to use the app's macOS narration.

### Review by voice

Ask ChatGPT to **start a Second Draft review in assistant voice mode**. It can retrieve and narrate one passage at a time, skipping production cues. Say “Continue,” “Repeat that,” or “Add a comment: tighten the opening.” Say “End review” to close the temporary app session and retain your saved comments. Return to your main chat using the host's side chat or task controls. Keep passage requests in the temporary chat.

### Manual setup

For Codex, register the server with the installed CLI:

```sh
codex mcp add second-draft -- '/Applications/Second Draft.app/Contents/MacOS/SecondDraftMCP'
codex mcp get second-draft
```

For Claude Code or Claude Desktop, merge the `second-draft` entry from the skill archive's `second-draft/mcp.json` into the `mcpServers` object in `~/.claude.json` or `~/Library/Application Support/Claude/claude_desktop_config.json`, respectively. Keep any other server entries in the file. For custom app locations, update both `command` and `SECOND_DRAFT_APP`.

## Build from source

Requires Apple's Command Line Tools (`xcode-select --install` if needed).

```sh
./bin/build-app
./bin/second-draft
```

The build creates an ad-hoc signed application at `build/Second Draft.app`. To connect this development build to your installed assistants, run:

```sh
./bin/install-mcp "$PWD/build/Second Draft.app"
./bin/install-integrations --replace
```

The first use of native dictation requests microphone and speech recognition permissions.

## Review a script

1. Open a `.md` or `.markdown` file with the toolbar, Command-O, Finder's Open With menu, or drag a file into the window.
2. Select a passage (including multiple paragraphs) and choose **Comment** in the toolbar, right-click **Add Comment**, or press Command-Shift-M.
3. Press Play to listen. Right-click a passage and choose **Read from Here** to start at that paragraph. Chapter navigation, a passage slider, previous/next controls and narrator voice/speed settings are available.
4. Choose **Pause & Comment** or Command-Shift-D while listening. Second Draft pauses playback and opens a comment attached to the current sentence. Dictate, review and edit the transcript, and click Save. Press Play to resume from the most recent spoken word.
5. Resolve, reopen, edit, or delete comments in the review pane. Use the export button or Command-Shift-E to download a Markdown review that includes the selected quotes and source line numbers for the next revision.

Second Draft recognizes the Claude YouTube script convention of spoken paragraphs marked with `>` and skips section headings, pacing instructions, cut markers, archive, B-roll, graphics and source/retention appendices. Ordinary Markdown without blockquotes is also supported. Show Production Notes displays the material for reference while narration continues to use only the spoken passages.

Second Draft offers macOS voices and an OpenAI documentary narration engine. To add higher-quality voices, use System Settings → Accessibility → Spoken Content → System Voice. The offline engine prefers a premium US English voice when one is installed and offers all available English voices. Dictation uses Apple's speech recognition, preferring on-device transcription when available. You can also use the macOS Dictation keyboard shortcut inside the comment editor.

Comments are saved automatically when you press Save, in `~/Library/Application Support/Second Draft/Reviews`. They are tied to the absolute script path and exact Markdown version. The source script is never modified. Export the review before revising the document; edited source versions start with a fresh review. The exported Markdown is suitable for supplying to your next writing session.

## Optional app-powered OpenAI documentary narration (v0.2)

Open **Second Draft → Settings** (Command-,), paste your OpenAI API key into the secure field, and save it. The key is stored in macOS Keychain; an `OPENAI_API_KEY` environment variable is also supported for developer runs. The selected voice engine is available in the player. Choose **OpenAI** for documentary narration with Cedar, Marin, or another supported voice, and **macOS** for offline narration.

The app generates AI narration per sentence using OpenAI's Realtime API (`gpt-realtime-2.1-mini`), with instructions for measured documentary pacing, natural emphasis and accurate reading. It prepares the next sentence during playback, and retains only a bounded audio cache in memory. Pausing retains the position within the current sentence. Comments use the actual sentence anchor. Ending the review clears the audio and review session. Only spoken script passages are sent to OpenAI, and audio requests are outside the default conversation history. The API has separate usage-based billing and needs an API key and internet connection. The app does not access ChatGPT's consumer Voice stream or Claude's subscription voice directly. Generative voice models may occasionally vary the exact delivery of text; use the offline narrator when strict spoken punctuation or pronunciation is essential.

## Verification

```sh
./bin/verify
```

The tests cover spoken-only parsing, metadata exclusions, plain Markdown fallback, durable annotations, sentence anchors and the generated audio container. Test the bundled MCP protocol after building with `python3 Tests/verify_mcp.py`. To exercise a fresh review inside the local app without API calls, use `python3 Tests/verify_mcp.py --session` (close any other v0.2 instance first; a synthetic sample script will be opened and annotated).
