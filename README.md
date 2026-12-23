# Second Draft

A native macOS script review app for Markdown YouTube and documentary scripts. Built with SwiftUI, AppKit, AVFoundation and Speech. Runs on macOS 14 or newer.

## Download and launch

Download the app ZIP from [GitHub Releases](https://github.com/santanu94/second-draft/releases), extract it, move **Second Draft.app** to Applications, and open it once. The v0.1.0 build supports Apple Silicon Macs running macOS 14 or newer. It is ad-hoc signed and has no Developer ID notarization; on first launch macOS may require approval in System Settings → Privacy & Security.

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

Narration uses macOS voices. To add higher-quality voices, use System Settings → Accessibility → Spoken Content → System Voice. The app prefers a premium US English voice when one is installed and offers all available English voices. Dictation uses Apple's speech recognition, preferring on-device transcription when available. You can also use the macOS Dictation keyboard shortcut inside the comment editor.

Comments are saved automatically when you press Save, in `~/Library/Application Support/Second Draft/Reviews`. They are tied to the absolute script path and exact Markdown version. The source script is never modified. Export the review before revising the document; edited source versions start with a fresh review. The exported Markdown is suitable for supplying to your next writing session.

## ChatGPT / Codex and Claude integration

Install the app, then download and extract the skills ZIP from the same release. Run the included installer from Terminal:

```sh
./install-integrations
```

If building from source, use this command in the repository instead:

```sh
./bin/install-integrations
```

The installer copies the shared skill and its launcher into `~/.codex/skills/second-draft` and `~/.claude/skills/second-draft`. Use `--replace` to update a previously installed version. Restart or open a new session in the assistants so they discover the skill. In a tool-enabled session, ask “Read out my latest script” or invoke the skill directly. The assistant resolves the file path and invokes the skill launcher. From the source repository, the development CLI is also available:

```sh
./bin/second-draft read '/absolute/path/to/script.md'
./bin/second-draft review '/absolute/path/to/script.md'
```

The CLI opens the native app independently and returns immediately. Narration and comments use the local app process, so the parent chat needs only the file path. There is no model API key, model context, or additional AI conversation required. The skill is for ChatGPT's tool-enabled Codex environment and Claude Code. Ordinary web chat sessions without local command execution cannot launch native apps directly.

To use these comments for a rewrite, first export the review Markdown, then provide it and the script to your chosen writing session.

## Verification

```sh
./bin/verify
```

The tests cover spoken-only parsing, metadata exclusions, plain Markdown fallback, and durable annotations with version isolation.
