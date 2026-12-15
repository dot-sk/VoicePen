# Design

## Context

The pinned dispatcher has a stream lifecycle. GigaAM lacks its handlers. The prior probe recovers all E2E tensors.

## Goals / Non-Goals

Start at 320 ms and compare 160 and 640 ms. Exclude capture, insertion, distribution and model conversion.

## Decisions

Apply a separate patch after the vendor preparation step. Gate legacy metadata by identity. Retain overlapping PCM, frontend boundaries, per-layer histories and predictor state per session. Use the existing GGML graph with context masks and valid tail lengths. Independent batch chunks lose history and replaying prefixes scales poorly.

## Risks / Trade-offs

Host cache transfers can dominate short chunks. Measure wall time and backlog. Quantized Metal arithmetic can change close token decisions. Compare intermediate values and keep private traces ignored.
