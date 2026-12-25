# Meeting replay results, 2026-12-17

## Rollout decision

Normal startup attempts the continuous path for eligible GigaAM meetings. The [continuous gain and paired pipeline checks](leveling.md) cover the causal profile. Complete-master recognition remains the fallback for incompatible options, missing sources, unverified coverage, failed or slow inference and missing requested alignment. The native controls below isolate decoder performance and exclude capture, leveling, speaker analysis and persistence.

A deterministic synthetic test, `latePeakChangesAlreadyCapturedPrefixOfBatchMaster`, renders the same first 30 seconds both alone and with a 0.9 impulse at 30.5 s over a 0.02 baseline. The first second of the shorter render is more than twice as loud. Source gain depends on the full distribution of RMS frames, and master scale depends on the future peak. Applying per-window leveling or using a gain estimated from a prefix would change the audio submitted to ASR. The stationary control therefore uses explicitly supplied fixed gains. Production uses a persistent causal envelope per source. `incrementalMixMatchesStationaryDualSourceMasterAcrossBoundary` compares that mix with the file master for two stationary tracks with markers on opposite sides of the 30 s boundary.

## Native controls

Apple M1 Max, bundled GigaAM v4 Q8_0, 320 ms native context. One run per duration. Public dots.pcm, float32 mono 16 kHz, repeated and truncated to the exact sample count for longer inputs. No private inputs. The existing replay.cpp probe sent 1,600-sample packets without pacing. The short control ran lifecycle checks and batch first. Long controls ran stream first and batch in the same process. Other local build and test jobs were running. Peak RSS includes the loaded input and preceding work in the process.

| Audio | Batch wall s | Stream wall s | Native finalization ms | Feed p95 / max ms | Stream peak RSS bytes | Stream tokens | First / last token start s |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 35.33 s | 0.773 | 1.224 | 11.58 | 11.41 / 24.51 | 149504000 | 224 | 0.76 / 35.28 |
| 30 min | 12.053 | 65.007 | 13.38 | 12.16 / 145.02 | 266584064 | 11294 | 0.76 / 1799.92 |
| 120 min | 37.219 | 293.129 | 15.76 | 13.57 / 387.06 | 608075776 | 45176 | 0.76 / 7199.92 |

Token starts were nondecreasing. All three stream runs produced text after 1 s of submitted audio. Batch first token started at 0.60 s in all runs. The stream and batch word counts were 103/103, 5246/5281 and 20984/21124. These counts cannot substitute for annotated WER. The longest feed exceeded the packet duration. The native runtime also detokenizes the growing sequence per block. A hard bound on per-block work has not been established.

## Paced Swift smoke

After building the test module, with the public fixtures from Tools/GigaAMStreaming/README.md installed locally, run:

```sh
mkdir -p .local/meeting-stream-replay
sh Tools/GigaAMStreaming/client-smoke.sh .local/meeting-stream-replay --meeting
```

The smoke supplies the first half on the microphone track and the second on the system track, with explicit silence on the other track. The shared native gate and a single stream processed 565319 samples. Mixer high-water mark was 1600 frames. The output contained 103 aligned words from 0.76 s through 35.32 s. The tail took 17.85 ms. This probes routing and timing only. The numbers above exclude end-to-end latency and hardware capture drops.

## Automated integration checks

The isolated menu test uses fresh SQLite storage, synthetic audio, a simulated local installation and a second controller for relaunch. It defers the saved entry and resumes it by ID. The stream tests use real WAV files and a deterministic recognizer. They exercise offset 48 kHz stereo system audio, microphone noise suppression on and off with a test processor, late buffers trimmed at Stop, speaker labeling, dictionary normalization, no speech, cancellation during capture and finalization, timeout, profile changes, cold and failed inference, overflow and lost alignment. The success cases require recognition before Stop and zero batch requests. The runtime lifecycle test checks gate access between packets and cancellation during native finalization. These tests do not exercise physical devices.
