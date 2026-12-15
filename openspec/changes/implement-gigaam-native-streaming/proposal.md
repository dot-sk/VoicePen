# Proposal

## Why

GigaAM currently waits for a complete recording. The existing Q8_0 weights already work in the PyTorch stream, so a native comparison can establish whether microphone integration is worthwhile.

## What Changes

- Build an isolated Metal prototype with incremental diagnostics and a single final result.
- Compare packet boundaries, streaming contexts, latency and recognition against matched references.

## Capabilities

### New Capabilities

### Modified Capabilities

- `native-gigaam-v4-runtime` gains an experimental stream contract.

## Impact

Local tools and an experimental patch only. Shipping framework, app, model and distribution remain unchanged.
