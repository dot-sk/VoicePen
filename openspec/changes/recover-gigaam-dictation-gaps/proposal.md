## Why

GigaAM can return fluent but incomplete text during long push-to-talk recordings. A second local decode of a voiced gap can recover missing words, but a single retry can also change the meaning.

## What Changes

- Confirm short interior insertions on two different audio windows using the loaded GigaAM model.
- Bound work and preserve the original result on uncertainty or recovery failure.

## Capabilities

### New Capabilities

### Modified Capabilities

- `push-to-talk-dictation-pipeline`: optional recovery of omissions in final GigaAM dictation.

## Impact

Local stream finalization, speech evidence and confidence mapping. No new settings, assets, network calls or persistent data.
