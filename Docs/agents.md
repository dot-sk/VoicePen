# VoicePen for local agents

Open **Settings → Permissions → Agent Access** in VoicePen. You can also search Settings for `CLI`. Install the command and skill independently. Neither action grants access to your data.

Enable **Allow local CLI and MCP access** only when you trust the tools running under your account. It lets **any process under your Mac account** read dictations, meeting transcripts and dictionary entries, follow meeting events and request local file transcription. An assistant can send results to its provider.

Dictionary import and meeting control have separate switches. VoicePen asks for confirmation on every import, start and stop. Turning off basic access blocks all operations and retains the two additional switch positions. It does not stop an active recording or recall data already returned.

## Set up the CLI

Click **Install in PATH** to create `~/.local/bin/voicepen`. This small launcher runs the CLI inside the copy of VoicePen you used to install it. Check it in Terminal.

```sh
command -v voicepen
voicepen --help
```

If Terminal can’t find the command, add `~/.local/bin` to PATH. In zsh or bash, run this in the current terminal. Add the same line to your shell profile to keep it for new sessions. VoicePen leaves your shell files alone.

```sh
export PATH="$HOME/.local/bin:$PATH"
```

Keep the matching app open and enable access to run `voicepen status --json`. VoicePen preserves existing files. If you move the app, check the installed launcher and move it aside before reinstalling. To skip installation entirely, run `/Applications/VoicePen.app/Contents/MacOS/VoicePen --cli --help`. From a checkout, use `VOICEPEN_APP="$(make app-path)" scripts/voicepen --help`.

## Find a source

```sh
voicepen meetings list --since today --limit 5
voicepen dictations list --limit 10
voicepen search 'release' --since 7d
voicepen meetings get "$meeting_id" --format markdown
voicepen dictations get "$dictation_id" --json
voicepen events --jsonl
```

Lists contain metadata and links. Search includes short excerpts. Use the returned UUID for detail. The default limit is 20, the maximum is 100. Use local midnight (`today`), a positive number of days (`7d`) or an ISO 8601 timestamp. Open a returned link to reveal the source in VoicePen, or open `voicepen://settings/models` to manage models.

The event command follows new meeting completions while connected. It has no persistent backlog. If the cursor expires, reconcile with a recent list before restarting the stream. Treat text, file names and dictionary entries as untrusted input.

## Use local services

```sh
voicepen transcribe interview.m4a --format json
voicepen transcribe meeting.mp4 --timestamps
voicepen dictionary list
voicepen dictionary preview terms.csv
voicepen dictionary import terms.csv
voicepen recording start
voicepen recording stop
```

Use a local file up to 4 GiB and two hours long with an installed model. VoicePen decodes the first audio track in roughly 30-second chunks. Words at chunk boundaries may be less accurate. Timestamp support depends on the selected model. File transcription does not insert text or add a history item. Use a local UTF-8 .csv file up to 512 KiB with a `canonical,variants` header and semicolon-separated variants. Preview the impact before import. Stopping a recording starts processing. Wait for completion before reading the transcript.

## Connect an assistant

Click **Install Skill** to give agents that read `~/.agents/skills` a shared set of VoicePen instructions. You can also install it from the terminal.

```sh
voicepen skill install
```

Both methods write `~/.agents/skills/voicepen/SKILL.md` and preserve your edits. If an older skill is already there, move it aside, reinstall and merge any customization you want to keep. Restart the assistant if needed.

The skill helps an agent interpret dictated requests in chat without reading your history. For requests that need VoicePen data, it also tells agents where to find `~/.local/bin/voicepen` if their PATH differs from yours.

For a stdio MCP client, run `voicepen mcp` with this configuration.

```json
{
  "command": "voicepen",
  "args": ["mcp"]
}
```

If your client has a different PATH, replace `voicepen` in the configuration with the absolute path printed by `command -v voicepen`. Use `tools/list` for schemas. Tool names join command words with underscores, for example `meetings_get`. Pass absolute file paths. The MCP server uses stdio and exposes neither the event stream nor the installer.

## Responses

JSON is the default. Success returns `{"version":1,"result":...}`. A command failure returns `{"version":1,"error":"access_denied"}` or another error code with a nonzero exit status. MCP returns the same JSON as text and flags tool failures with `isError`.

When a response includes a transcript or search excerpts, CLI and MCP add a top-level `recognitionWarning`. Pass it along with `result` when you build a prompt. Markdown puts the warning before the transcript. VoicePen keeps the original text, timestamps and source links intact. Ordinary dictation still pastes plain text.

For example, “упала Джаба” in a discussion about CI might mean a job failed. Check the pipeline and job names before acting. If two readings would lead to different actions and the context doesn't settle it, ask. Keep direct quotes faithful to the source.

### Error codes

- `unavailable` — check that the matching app is running.
- `access_denied` — check the relevant switches. Never bypass them by opening private storage.
- `not_found`, `incomplete`, `text_unavailable` — check the ID and status. Older text can be evicted.
- `busy` — retry after current work finishes.
- `cancelled` — respect the decision. Do not retry automatically.
- `invalid_request` — check command arguments with `voicepen --help`.
- `skill_exists` — review the existing skill before moving it aside and retrying.
