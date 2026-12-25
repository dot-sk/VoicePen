# Design

## Context

The standard app can feed a warm GigaAM v4 model during capture. The native API exposes borrowed text snapshots. Speech detection, route selection, dictionary processing and optional commands can change or discard the final output.

## Goals / Non-Goals

Show what the recognizer currently hears without disturbing the destination. Keep the existing delivery path and timing. Exclude live typing, editable drafts, new hotkeys, translation, another recognizer, meeting transcripts and release packaging.

## Decisions

1. **Activation.** Follow streaming eligibility on ordinary launch. Ignore any previous preview setting and expose no separate control. Only show drafts from an eligible stream.
2. **Presentation.** Show the microphone immediately and reserve a stationary two-line caption above it in the nonactivating, click-through panel. Reveal the caption only for readable text, keeping the latest ending visible. Preserve microphone feedback and capture timing with elapsed time deferred until 30 seconds of capture.
3. **Source.** In TranscribeNativeContext request feed updates only for a subscribed stream. Copy the current full hypothesis into Swift-owned text before the next native mutation, on the serialized native path. Replace the displayed snapshot on changes. Never concatenate repeated hypotheses. Do not treat agreement across feed calls as evidence of new speech because multiple packets may yield one encoder block. Use a bounded Unicode-safe suffix for display, ignore incomplete trailing byte fragments and render plain text. Leave final recognition untouched.
4. **Delivery.** Let DictationStream offer a separate latest-only channel. A single main-actor consumer owned by the active dictation updates transient overlay state. Bound pending drafts independently of the ordered PCM queue. Avoid per-packet UI tasks, screen repositioning or awaiting UI work under the native gate. Keep AppController limited to wiring.
5. **Lifetime.** Key updates by recording identity. Start displaying only once recording is active. On release invalidate the preview before awaiting recorder shutdown, while the recognition stream continues draining. Clear the draft on every exit and on stream invalidation. Ignore late events and hide completions from a previous attempt. If only preview retrieval fails, clear and disable preview for that attempt. Never send partials through dictionary commands, developer actions, insertion or history.

## Risks / Trade-offs

The draft can expose speech on screen before Silero accepts it, including during screen sharing. Keep it ephemeral. A different final model or normalization can produce different text. Skipping intermediate snapshots prevents UI backlog. Measure first visible text separately from release-to-insertion and compare preview on/off using the same recording and warm model.
