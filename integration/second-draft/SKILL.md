---
name: second-draft
description: Open, narrate, and review local Markdown YouTube scripts in a temporary Second Draft session. Use for read-outs, documentary narration, dictating feedback, playback controls, and ending a script review.
---

# Second Draft review sessions

Second Draft is a native macOS app. Its narration, production-note filtering, comment anchors, and review storage are local to the app. The parent chat should receive only a script path and a completion status, never the script or review transcript unless the user explicitly asks to revise the script.

## Start a temporary review

1. Resolve the requested Markdown path using the user's context or a filename listing. Do not read the contents just to listen.
2. For a review inside the assistant, use a separate temporary host chat when supported. In Codex, start a temporary side chat (`/side`) or a separate voice-capable task, giving it only the file path and the following instructions. If a voice task can transfer control, move to that task. In Claude, use a new independent local chat or Claude Code session with the same instructions. Do not fork the parent transcript unless the user needs it. If the host cannot switch chats programmatically, tell the user to use its new/side chat control; the app session itself is already isolated. Never promise that an MCP server can delete the host's transcripts.
3. In the temporary review chat, call `start_review` with the absolute path, `provider: "assistant"`, and `autoplay: false` for ChatGPT Voice or another assistant's own spoken output. Keep the session ID in the review chat only. If the host is in text mode, ask the user to enable its voice mode before reading aloud. Choose `macos` only for requested offline app playback, or `openai` only for explicitly requested app-generated OpenAI narration using the separate API key.
4. If the MCP tools are unavailable, use the bundled `scripts/launch` with `read` or `review` and the quoted absolute script path. The user can then control review locally with the app, but MCP voice commands need the server registered in the host.

## During the review

- With `provider: "assistant"`, call `read_passage(session, action: "current")` for the first passage. Read only `spokenText` aloud, verbatim in an engaging documentary delivery. Do not narrate the JSON, headings or messages. Call `read_passage` with `next` when the user says to continue or the voice host supports continuing in the same turn without batching the whole script; `previous` repeats an earlier passage. Stop fetching when `finished` is true. Fetch only one passage at a time; never read the entire script into the chat. Keep the current passage active until the user finishes or leaves feedback. If interrupted, do not advance until the user asks to continue. Use `add_comment` with the user's words and optional exact `quote` from the active passage to anchor the feedback, then resume on request. The host's own Voice handles listening and speaking; do not trigger the app's microphone in this mode.

- `review_control(session, action: "pause" | "resume" | "next" | "previous" | "seek" | "status")` controls narration. `seek` takes a one-based `position`.
- If the user says to pause and supplies feedback, call `add_comment(session, text)` promptly, which pauses and attaches their words to the current sentence. If they only ask to pause, call `review_control` with `pause` and await their feedback.
- If the user wants to dictate directly in the native app, call `review_control` with `dictate`. Once they finish, call `save_comment` or let them save in the app. `cancel_comment` discards only the current draft.
- If the user explicitly selects app-powered OpenAI narration, the app generates audio. Ordinary Apple voices remain available offline.
- Never request the script body or saved comments merely to read aloud. Report only the review status or comment count. Mention API setup only if the user asks about it or it blocks their selected playback mode.

## End and return

When the user says the review is over, call `end_review(session)`. It stops narration, saves any pending nonempty comment, clears the app's temporary session and audio, and leaves saved notes available through Export Review Notes. If saving fails, keep the session open until the user resolves the issue.

Return to the parent conversation using the host's return/close side chat or task-switching feature, when supported. Close/discard the temporary host chat using its own controls where the user wants that. For a host without automatic task return, tell the user the session ended and return to their original chat using its UI. Return only a concise completion message and comment count; never forward the temporary review transcript.
