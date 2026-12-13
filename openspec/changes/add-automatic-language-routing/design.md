# Design

## Context

Docs/evaluate-tinylid.md reports early evidence on 225 clips and unresolved distribution rights. Existing auto is a decoder option. The current missing-model flow protects the selected model.

## Goals / Non-Goals

Enable local Debug experiments with real batch dictation and existing language preferences. Do not bundle TinyLID, expose it in release settings, stream audio, modify ASR input or change Meetings.

## Decisions

An explicit developer environment path enables a locally built detector. Require the selected installed broad multilingual model as fallback. Capture selection and installed models once. Use up to five seconds of raw audio after archive scheduling, the tested energy mask with seven frames of context, at least two seconds of retained audio and the measured confidence policy. Keep detection bounded and off the main actor. Prepare one explicit model through RoutingTranscriptionClient and use effective language for glossary and ASR. Attach optional fields to existing metadata JSON without schema migration.

## Risks / Trade-offs

Mixed speech can be ambiguous. Unsupported classes and failures fall back, cancellation propagates. This does not resolve weight licensing. Before shipping require licensing approval and independent accuracy checks. Roll back by unsetting the local opt-in.
