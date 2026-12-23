---
name: second-draft
description: Open, narrate, and review local Markdown YouTube scripts in the Second Draft macOS app. Use when the user asks to read a script aloud, listen to a draft, review a script with comments, or dictate feedback on a script.
---

# Second Draft

Second Draft runs as an independent native macOS process. Its narration, production-note filtering, comment capture, and storage happen in the app. The calling chat only needs the file path.

- Resolve the requested Markdown file path from the user's message or existing context. If needed, locate filenames with a file listing. Do not read the script into the calling chat just to listen or review.
- Resolve `scripts/launch` relative to this installed skill directory. To start narration and review, run the launcher with `read` followed by the absolute script path. For silent reviewing, run it with `review` followed by the absolute script path. Quote paths containing spaces.
- The launcher uses the installed Second Draft macOS app. If the app is unavailable, ask the user to install it from the repository's [releases](https://github.com/santanu94/second-draft/releases), open it once, and retry. The optional `SECOND_DRAFT_APP` environment variable can point to a custom app bundle location.
- On success, tell the user the app has opened. The script, recognized speech, and review notes stay in the separate app process. Do not retrieve or summarize the script or comments in the parent chat unless the user requests that in a later editing task.
- The user can highlight a passage and add a comment, or choose Pause & Comment to dictate feedback and resume narration. They can use Export Review Notes to create a Markdown review for a later revision session.
