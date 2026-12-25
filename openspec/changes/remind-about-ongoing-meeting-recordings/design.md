# Design

## Context

MeetingRecordingStore already samples source health and levels during capture and separately schedules the final warning and hard stop. The menu bar pulses, but the Dock icon can disappear when the window closes. A workshop may include ten minutes of individual reflection.

## Goals / Non-Goals

Give someone working in another app a clear way to finish recording. Allow quiet work and long conversations. Avoid call-app integration, transcription dependencies, new permissions, audio retention or automatic decisions about whether a meeting ended.

## Decisions

### A compact Liquid Glass pill

Start at the bottom center of the active display, above the Dock. Show only a breathing red dot, a medium-weight label and a quieter timer with monospaced digits. Reserve enough space for hours so the pill stays steady. Example at minute 45 in a café, first at rest and then under the pointer:

          ╭───────────────────────────╮
          │ ●  Still recording  45:12 │
          ╰───────────────────────────╯

    ╭───────────────────────────────────────╮
    │ ●  Still recording              45:12 │
    │ System audio quiet for 15 minutes     │
    │                                       │
    │ [ Keep Recording ]           [ Stop ] │
    ╰───────────────────────────────────────╯

Follow VoicePenDictationHUD’s native clear Liquid Glass on macOS 26 and thin material fallback. Use one continuous surface, a fine rim highlight and a restrained shadow. Keep the label legible on bright and busy backgrounds. Reserve red for the dot and Stop accent. Use a solid contrasting surface with Reduce Transparency and a steady dot with instant state changes under Reduce Motion.

Enter with a short fade and slight lift. On hover, widen symmetrically and grow upward from the fixed bottom center with a gentle spring. Keep the original hit area inside the expanded surface. Allow a brief exit grace period before collapsing. Track only the visible surface so transparent margins do not intercept clicks. Require a fresh press on a visible action. Never forward a compact click to Stop or assign Return to Stop.

Show the affected source or both in the expanded detail. For missing readings, explain that activity is unavailable. Keep elapsed time live in both states. Collapse without snoozing when the pointer leaves. Keep Recording suppresses reminders for 30 minutes. Dismiss when the last trigger clears.

Use a separate interactive nonactivating panel following BottomOverlayWindowController’s display anchoring and Spaces handling. Keep the display stable while visible. If the dictation HUD shares that display, place the reminder just above it with a gap. Leave dictation click-through. Expose both actions in the native status menu for keyboard use, with accessible names and no repeated timer announcements. Keep the existing final notification separate.

### Distinguish quiet from missing evidence

Use an in-memory policy in MeetingRecordingStore with monotonic timestamps and the existing status updates. Track freshness from actual meter updates, since repeatedly reading a cached scalar does not prove continued silence. Ignore sources excluded from capture. Give source failures priority. Reset evidence across observation gaps such as sleep.

Calibrate separate thresholds with synthetic fixtures because LiveRecordingMeter uses a smoothed spectrum while the system sink scales mean amplitude. Start with one-second windows and require two active windows in succession to reset quiet, filtering isolated clicks. Treat readings older than two seconds as unknown. Validate these internal parameters before shipping. Keep only timing and activity summaries. No speech model is needed.

Track each captured source independently. Sustained activity resets only that source. Use the existing system sink downstream of the effective app filter, including any fallback to all system audio. Excluded playback can still leak into the microphone. A meeting app’s mute button alone tells us nothing about VoicePen’s own microphone samples.

Each source qualifies after 15 continuous quiet minutes or 30 continuous minutes of missing readings. Switching between quiet, active and unknown resets that source’s previous interval. Evaluate both together and update one panel in place, preferring measured quiet over missing data. Keep Recording suppresses both sides together while their timers continue. Reevaluate at expiry.

### Bind actions to one prompt

Pass a session and prompt identity through the presenter and menu snapshot. Validate both and consume the prompt before routing Stop through the existing store or applying suppression. Clear presentation on every capture exit and reserve the final warning window for the existing monitor, independent of delivery success. Keep per-tick state out of the tray snapshot.

## Risks / Trade-offs

- Included music plus microphone noise can keep both sides active → retain the menu pulse and final warning.
- A muted listener, solo presentation or long silent exercise can trigger a prompt → neutral wording, one-click suppression and no automatic stop.
- Screen sharing can expose the panel → show only recording status, duration and quiet context. Never include a title, participants or transcript.
