# Timing and speaker verification, 2026-12-17

**Initial findings before the corrections below.** Keep quality validation open. Stable speaker IDs in Nemotron output did not guarantee complete or correctly attributed text in history.

## Method

The [leveling probe](leveling.md) now supports a timing mode. It uses GigaAM v4 Q8_0 and the installed offline Nemotron model on Apple M1 Max. Each test checks the actual decoder words, diarizer turns and transcript read from an isolated history database. The test clock feeds PCM faster than real time. Hardware capture, device clock drift and private meetings are outside this test.

For alternating speech, compare two public recordings in separate 12 s slots, one on the microphone and the other on system audio. Each 24 s cycle uses the same voices and phrases. Within each clip, estimate the audible interval from the first and last 20 ms frames above −30 dB relative to maximum frame power. This approximates phrase boundaries and includes some noise. It does not measure individual word errors against human labels. The saved timestamps have whole-second precision.

| Fixture | Nemotron | Saved result |
| --- | --- | --- |
| 30 min RU/RU, 75 cycles | Correct IDs in 150/150 slots. Maximum start deviation 40 ms and end deviation 510 ms. | All 150 phrase starts attributed correctly. One final word unlabeled. Start deviations 20–180 ms, end deviations 120–500 ms. |
| 96 s RU/RU, offsets 0, 230, 490, 790 ms | Correct IDs in 8/8 slots. | Maximum absolute start error 610 ms and end error 650 ms. All four occurrences of the first speaker's final word lacked a label. |
| 30 min RU/EN, 75 cycles | Correct IDs in 150/150 slots. | 75 Russian lines, zero English lines. All 1,650 aligned ASR words belonged to the Russian clip. Both speakers counted. |
| 48 s EN/RU, reversed source and order | Both voices detected in both cycles. | Only the first English phrase was recognized. Its last word crossed the pause and was attributed to the Russian speaker. |

No accumulating drift was observed in the RU/RU test. First and last cycles had identical saved boundary errors. The ASR start lag was 220 and 460 ms and end lag was 700 and 720 ms respectively. Time from Stop to reading the saved entry with speaker labeling was 31.897 s RU/RU and 32.201 s RU/EN. ASR alone finished in 117 and 90 ms respectively. Offline speaker analysis still runs after Stop.

On the 48 s RU/RU batch retry, both speakers were labeled, including the final word that lacked a label on the first streaming pass. On the RU/EN retry, portions of English were rendered phonetically in Russian and some text was attributed incorrectly. The English clip alone passed the short control in leveling.md. The mixed-language failure needs investigation upstream of text formatting.

## Overlapping speech

Two public pre-mixed clips with authored RTTM tracks were fed on one channel with silence on the other. The score uses 10 ms frames, no boundary collar, overlap included and the best global speaker permutation. Reference windows include pauses within clips, so misses include some silence. These are fixture diagnostics, not general DER estimates.

| Fixture | Reference speaker-seconds | Miss / extra / confused seconds | DER | Saved result |
| --- | ---: | --- | ---: | --- |
| sortformer, 12 s, 1.5 s overlap | 12.50 | 3.95 / 0.02 / 0 | 31.76% | Both speakers detected, one label for all 18 words. |
| multitalker, 14 s, 0.5 s overlap | 14.50 | 2.45 / 0 / 0.09 | 17.52% | Correct A/B/A order, “not” moved to speaker B. |

The merger in MeetingPipeline.swift chooses a single majority speaker for the entire segment if any word group is weak. In the 12 s case, the last word spans 9.04–9.96 s and overlaps the second turn by 260 ms versus 250 ms for the first speaker. This produces a single-word group under one second and triggers that branch. The 14 s word “not” spans 4.48–5.48 s, while the second detected speaker begins at 5.22 s. Check boundary-spanning words and preserve independent strong groups before claiming reliable attribution.

## Reproduction

Use the setup in leveling.md with the installed Nemotron assets and the pinned transcribe.cpp checkout at .local/gigaam-stream-native/verify. Keep stdout separate from runtime diagnostics.

```sh
D=.local/meeting-stream-replay
mkdir -p "$D"
sh Tools/GigaAMStreaming/client-smoke.sh "$D" --meeting-levels 48 --timing --russian --paired > "$D/paired.log"
check_timing() {
    name=$1
    duration=$2
    shift 2
    "$D/meeting-level-probe" "$duration" --timing "$@" > "$D/$name.log" &&
    python3 Tools/GigaAMStreaming/score_meeting_timing.py "$D/$name.log" --verify "$@"
}
check_timing ru 1800 --russian
check_timing stagger 96 --russian --stagger
check_timing mixed 1800
check_timing reversed 48 --reverse
check_timing sortformer 12
check_timing multitalker 14
```

## Replay after corrections

One streaming meeting request now refreshes GigaAM after 800 ms of consecutive low-energy frames following activity. The threshold is 0.002 RMS on 10 ms frames. The decoder carries the cumulative input sample offset into every aligned segment and word. Pauses shorter than this keep the same context. The formatter uses the onset of a word for speaker overlap because the last punctuation token can extend into the next turn. Isolated short flips are smoothed locally.

| Control | Observed saved history |
| --- | --- |
| 30 min RU/EN | 75 Russian and 75 English lines, all matched the expected speaker and repeated phrase. 3,300 timed words instead of 1,650. All 28,800,000 frames accounted for. |
| 48 s RU/EN and EN/RU | All four lines in both orders, with both speakers and the final English word on the right line. |
| 96 s staggered RU/RU | Eight labeled lines. All four endings previously missing their label are attached to the correct speaker. |
| 12 s sortformer | A/B/A across the recognized words. The previously collapsed middle phrase has its own label. The last overlapping speech after 10 s still has no separate recognized words. |
| 14 s multitalker | A/B/A and the word “not” stays with A. |
| Five standalone controls | All 206 normalized control words still matched. |

The long mixed replay took 55 ms to finish ASR and 32.034 s to read back the saved entry with offline speaker analysis. The maximum absolute saved start deviation from the energy estimate was 680 ms and the maximum end deviation was 500 ms. There was no accumulated drift. The final adjustment for tightly connected word endings was then checked on both short overlaps, the staggered replay and both language orders.

These results apply to the stated fixtures. The two repeated phrases have clean gaps. Continuous code-switching, background noise and simultaneous speech are harder cases. The change does not separate overlapping voices or alter Nemotron's raw turns. DER for the raw turns remains distinct from word-to-speaker assignment. Ordinary batch retry still uses the original full-file decoder.
