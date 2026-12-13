# Denoise microphone audio before downsampling

## Why

Dictation and Meeting currently reduce 48 kHz microphone input to 16 kHz, then upsample it for RNNoise and convert it back to 16 kHz. Upsampling cannot restore lost frequencies, and Meeting currently runs suppression even when the user has switched it off.

Prepared capture can survive a device change or failed start. Dictation currently counts startup time toward recorded duration, and a successful start call alone does not establish that samples arrived.

## What Changes

- **BREAKING** Use the system mono input mapping for both modes. VoicePen will no longer discover an active microphone on arbitrary physical channels.
- Make the shared microphone source own optional suppression. Both consumers receive ready-to-use 16 kHz mono audio.
- Use the existing toggle for both microphone paths, including retries. Keep saved values and the off default, so Meeting suppression now requires opt-in.
- Feed RNNoise directly from 48 kHz microphone audio in both modes. Convert other device rates directly to 48 kHz when suppression runs.
- Reduce the processed signal to 16 kHz mono for dictation preprocessing and Meeting mastering.
- Preserve the independent unprocessed 16 kHz path for saved originals, recovery and fallback. Leave system audio untouched.
- Revalidate prepared inputs, discard failed units and confirm readiness from actual PCM. Detect stalled capture separately from silence.
- Derive dictation duration from written frames. Measure startup stages separately to isolate Bluetooth delays.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `audio-settings-voice-processing` owns microphone readiness, recovery, dictation frame accounting and the shared suppression path.

## Impact

Microphone capture, RNNoise processing, dictation preprocessing, Meeting source preparation and their tests. Update the Settings label and help. No changes to recognition, VAD, text processing, models, dependencies, preference keys or persisted audio formats.
