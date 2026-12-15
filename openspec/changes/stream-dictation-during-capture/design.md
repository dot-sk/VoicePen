# Design

## Context

The verified Q8_0 can run with a 320 ms native context. The standard package includes this handler through configure-gigaam-streaming.

## Goals / Non-Goals

Reuse cached model ownership and the existing final delivery path. Exclude live text, meeting streaming, automatic model selection changes and release packaging.

## Decisions

Forward ordered mono 16 kHz PCM from the chosen raw or denoised branch. Whole-recording normalization and trimming remain available for VAD and fallback. Serialize native operations per stream and release the shared execution gate between calls. Reject incomplete or stale results.

## Risks / Trade-offs

A short utterance can finish faster with batch. Retain the quality follow-up for confirmed references. Discard overflow instead of slowing capture.
