# VoicePen changes to transcribe.cpp

Apply these patches only to the archive identified by pins.json. The supplied upstream E2E converter owns the tensor and vocabulary mapping.

- 0001 builds a dynamic framework using private static ggml and embedded Metal kernels. Only transcribe symbols are exported. The runtime reports the package-specific revision used by the Swift compatibility check.
- 0002 rejects missing Metal matrix multiplication, checks malformed PCM, handles silence, polls cancellation during decoding, and retains emitted RNN-T posteriors. Span logits need the joint output bias added, while the scalar path already includes it. Softmax runs only for chosen nonblank emissions, including multiple pieces emitted on a single frame.
- 0003 adds incremental GigaAM v4 recognition for the pinned Q8_0 digest with a 320 ms context. Offline recognition remains available. Only the diagnostic build defines `VOICEPEN_STREAM_PROBE` to enable context sweeps and trace output.

On rebase compare packaged calls against the unpatched native benchmark and the official E2E output. Exercise cancellation/reuse, malformed input, silence, timing, word evidence, both Whisper load orders, the long input and the frozen corpus before promoting the new candidate. Rebuild the manifest and rerun package verification whenever the patch set changes.
