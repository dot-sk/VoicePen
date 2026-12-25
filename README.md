<img src="VoicePenIcon.png" alt="" width="96" align="right">

# VoicePen

**Free, offline dictation and meeting transcription for Apple Silicon Macs.**

Hold **⌥ Option**, talk, let go. Your words land where your cursor is.
That’s the whole workflow, whether you’re replying to a message or dictating
a ridiculously long prompt.

I built VoicePen for myself because I wanted to dictate in Russian and English
without sending my voice to the cloud or paying another subscription.

And if I’ve just spent 20 minutes explaining a bug on a call,
**why the hell am I typing it all over again for my coding agent?**

Now I can [ask it to find the call and write a regression test](#agent-friendly).

<p align="center">
  <img src="Docs/screenshots/streaming-dictation.png" width="424" alt="VoicePen’s live dictation preview reads “Find yesterday’s call about the checkout bug and write a regression test”">
</p>

[Download VoicePen](https://github.com/dot-sk/VoicePen/releases/latest) ·
[Build from source](#build-locally) · [Connect an agent](Docs/agents.md)

> [What's new in v1.15.0](https://github.com/dot-sk/VoicePen/releases/tag/v1.15.0)
> — a redesigned workspace, Quick History, live previews with Nemotron,
> background meeting transcription and optional local agent access.

## Streaming dictation

You’re halfway through a sentence and you can already see what VoicePen heard.
The draft stays in a small overlay. Your editor gets the final text once,
when you release the key.

The part I care about is how long I have to wait **after I let go**. Streaming
lets the model do most of the work while I’m talking. In two runs on an M1 Max
with GigaAM already loaded, it took **60 ms and 94 ms** from release to
insertion. Both runs replayed the same 4.5-second Russian clip into a test
field. Cold starts take longer.
[Measurements and test setup](Docs/gigaam-native-streaming.md)

Pick a model in **Models**. Once it’s downloaded, you can go offline.

| Model | What I’d use it for | Live dictation preview |
| --- | --- | --- |
| GigaAM v4 | Russian and English, especially when I switch between them | Yes |
| Nemotron English 0.6B | English dictation | Yes |
| Whisper large-v3 turbo | Multilingual dictation and meetings, with a choice of two model sizes | No |

Streaming kicks in automatically when a supported model is warm. If the stream
falls behind, VoicePen can still transcribe the whole recording when you stop.

## Meetings without a bot

Record your mic and the other side of the call. You can capture all system
audio, include just your meeting app, or exclude specific apps.

With GigaAM v4 ready, VoicePen starts transcribing **during the meeting**.
It works in the background. Hit Stop and it finishes the remaining audio and
saves one searchable transcript. You can still use push-to-talk during the call.

Turn on timestamps and experimental speaker labels with a compatible model
to follow who said what. If processing fails, you can retry while the recovery
audio is available.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Docs/screenshots/meetings-dark.png">
    <img src="Docs/screenshots/meetings-light.png" width="982" alt="A timestamped transcript of two speakers discussing why tapping Pay twice creates duplicate orders">
  </picture>
</p>

## Agent-friendly

Here’s the kind of prompt I built this for.

> Find yesterday’s call about the checkout bug. Compare what we agreed on with
> the code on this branch. Write a failing test for the case we missed and link
> me back to the meeting.

The agent can search meetings and dictations, skim matching excerpts and fetch
just the transcript it needs. Each result links back to the original in VoicePen.

I say “джоба” (a CI job). Speech recognition hears “Джаба”. Before my agent
starts debugging Java, I’d like it to check the pipeline. VoicePen flags
automatic transcripts and asks the agent to use the context and double-check
anything that could change the answer.

Open **Settings → Permissions → Agent Access** and click **Install in PATH**.
Run `voicepen --help` in your terminal. If your agent reads `~/.agents/skills`,
click **Install Skill**. For an MCP client, `voicepen mcp` serves 12 tools
over stdio.

To try these commands, keep VoicePen running and turn on **Allow local CLI
and MCP access**.

```sh
voicepen meetings list --since 2d --limit 5
voicepen search "checkout" --since 7d
voicepen meetings get "$meeting_id" --format markdown
voicepen transcribe demo.mp4
voicepen events --jsonl
```

Use a meeting ID from the list or search results for `$meeting_id`. JSON is
the default. Markdown includes the transcript and a link back to the meeting.

`voicepen events --jsonl` prints one line of metadata when a meeting transcript
is ready. Hook it up to your agent and have a draft of the decisions and
action items waiting for you when you get back from coffee.

**Agent access is off by default.** Turning it on lets any process running
under your Mac account read your history and dictionary. An agent may send
that data to its provider. Dictionary imports and meeting controls have
their own switches. VoicePen asks before every import, start and stop.

[Set up the CLI, shared skill or MCP server](Docs/agents.md)

## A few small things I care about

**Quick History.** Lost a paragraph you just dictated? Press **⌃⇧H**, type
a few words, then hit **Return** to insert it again or **⌘C** to copy it.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Docs/screenshots/quick-history-dark.png">
    <img src="Docs/screenshots/quick-history-light.png" width="530" alt="Quick History with the request to write a regression test selected and shortcuts to copy or insert it">
  </picture>
</p>

- **Custom dictionary.** I’d like my own dictation app to get its name right.
  Select `Voice Pan` in a dictation and teach it to write `VoicePen` next time.
  You can also preview a whole CSV of names and project terms before importing it.
- **Audio controls.** Pick your mic, reduce background noise and even out quiet
  and loud voices in meetings. Keep original recordings if you want them and
  set a disk space limit.
- **Activity.** Calibrate your typing speed and see how much time dictation
  actually saves you. The estimate includes the time you spent waiting, too.

## Install

You’ll need **macOS 15 or newer** and **Apple Silicon**.

1. Download `VoicePen-macOS-unsigned.zip` from [GitHub Releases](https://github.com/dot-sk/VoicePen/releases/latest),
   unzip it and move `VoicePen.app` to `/Applications`.
2. Open VoicePen and download a model in **Models**. Try **GigaAM v4** if
   you want to see streaming in action.
3. Allow **Microphone** access for dictation and **Accessibility** for text
   insertion. Meetings also need **System Audio Recording**.
4. Click into a text field, hold **Option**, say something and let go.
   You can change the shortcut in **Settings**.

If macOS asks you to confirm the first launch, right-click `VoicePen.app`
in Finder and choose **Open**.

## Build Locally

With Xcode installed, run these commands from the repository root.

```bash
make resolve-packages
make run
```

To try the CLI against the app you just built, run
`VOICEPEN_APP="$(make app-path)" scripts/voicepen --help`.

Local Debug builds use the project's Xcode DerivedData and signing settings.
Run `make app-path` to print the bundle path. Release, packaging, CI and hosted
integration tests use `/private/tmp/VoicePenDerivedData` by default. Set
`DERIVED_DATA` to select a separate unsigned build directory.
`make clean-derived` only removes the default isolated directory.

Run the tests with `make test`.

Development tooling lives in [`Docs/development.md`](Docs/development.md), and
test guidance lives in [`Docs/testing.md`](Docs/testing.md).

## Development Workflow

VoicePen uses a spec-driven workflow for product behavior. Before changing how
the app behaves, create or update an OpenSpec change under
[`openspec/changes/`](openspec/changes/).

1. Find the relevant capability in [`openspec/specs/`](openspec/specs/).
2. Create or resume a change and update its delta requirements and scenarios.
3. Add or update focused tests for the changed behavior.
4. Implement the smallest useful change.
5. Run `make test` before handoff for production behavior changes.
6. Sync the delta specs and archive the change after verification.

Presentation-only and README changes do not need a spec.

## Local Data

Transcription runs on your Mac. VoicePen has no analytics.

| What | Where the release build keeps it |
| --- | --- |
| Downloaded models | `~/Library/Application Support/VoicePen/Models/` |
| Settings, history, dictionary and transcripts | `~/Library/Application Support/VoicePen/VoicePen.sqlite` |
| Optional proxy settings for model downloads | `~/.voicepen/config.toml` |

## Support

VoicePen started as a little app for me, my friends and my family. It’s still
early. If it gets a word hilariously wrong, I’d love a reproducible example.
[Open an issue](https://github.com/dot-sk/VoicePen/issues) with the model,
language and what you expected to see. Please leave private recordings out of it.

Pull requests are welcome.

## Maintainers

- Release and signing notes: [`Docs/releasing.md`](Docs/releasing.md)
- Audio capture and transcription architecture: [`Docs/audio-transcription-architecture.md`](Docs/audio-transcription-architecture.md)
- Architecture decisions: [`Docs/adr/`](Docs/adr/)
- Product specs: [`openspec/specs/`](openspec/specs/)
