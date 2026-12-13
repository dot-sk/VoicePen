# Offline dictation gate experiment

Run from the VoicePen root on Apple Silicon. Only the ESC downloader and the public TensorFlow download need the network. All audio, logs and intermediate results stay in ignored `.local/no-speech`. Do not share that folder or add it to Git. The Swift adapter calls the production clarity processor, trimmer and text filter. The native adapter links the same two locally built frameworks as the app and runs its bundled Silero on one CPU thread.

Prerequisites are Xcode, the existing `.build/debug` frameworks, Python 3.12 with NumPy, ffmpeg, the installed local Whisper Q5_0 and GigaAM v4 Q8_0 models, plus the Nemotron Q8_0 candidate at `.local/lid/ggml/en.gguf`. The latter needs the exact digest in the Nemotron asset guide. The private experiments reuse the [TinyLID sample index and RNNoise helper](../TinyLID/README.md). Private WAVs must still match their hashes. The short and held-out sets come from live read-only history so their counts can change.

## Prepare public inputs once

```sh
umask 077
mkdir -p .local/no-speech
python3.12 Tools/NoSpeech/esc.py
curl -fsSL https://storage.googleapis.com/download.tensorflow.org/data/mini_speech_commands.zip -o .local/no-speech/mini.zip
echo '49650f2341b26d886b46b3f4fb8fed59e30300b17550f1ee4a768b3106cf93a0  .local/no-speech/mini.zip' | shasum -a 256 -c -
```

## Run locally

```sh
d=.local/no-speech
bash Tools/NoSpeech/build.sh
if [ ! -e "$d/turbo.bin" ]; then
  ln -s "$HOME/Library/Application Support/VoicePen/Models/ggml-large-v3-turbo-q5_0/ggml-large-v3-turbo-q5_0.bin" "$d/turbo.bin"
fi
python3.12 Tools/NoSpeech/study.py esc 2>"$d/esc.log"
python3.12 Tools/NoSpeech/commands.py 2>"$d/commands.log"
python3.12 Tools/NoSpeech/private.py original short mix quiet rn_short rn_esc rn_original rn_mix 2>"$d/run.log"
python3.12 Tools/NoSpeech/extra.py 2>"$d/extra.log"
python3.12 Tools/NoSpeech/holdout.py 2>"$d/holdout.log"
for kind in 0 1 2 3; do
  python3.12 Tools/NoSpeech/study.py asr "$kind" 2>"$d/asr$kind.log"
done
for kind in 0 2 3; do
  python3.12 Tools/NoSpeech/study.py asr "$kind" --rn 2>"$d/rn-asr$kind.log"
done
python3.12 Tools/NoSpeech/check_words.py 2>"$d/words.log"
python3.12 Tools/NoSpeech/summary.py
```

ASR indices 0–3 correspond to Whisper auto, Whisper ru, GigaAM and Nemotron. Output classes are -2 for a native error, -1 if RMS skipped inference, 0 for blank, 1 for removed by the production text filter, 2 for symbols only and 3 for surviving text with letters or digits. An error fails the summary check. Only public clips go to ASR. User dictations are scored locally by signal and VAD only.

The default decision uses the built-in segment rules. Peak50 uses at least one Silero frame at 0.5 or higher. Pair50 requires two consecutive such frames. The ASR comparison uses the current accepted audio plus counterfactual filtering. The separate public word test decodes disagreements, using untrimmed processed audio where the current trimmer refused a recording.

Run `python3.12 Tools/NoSpeech/production.py` for aggregate decisions over all production Dictation WAVs, including files with no matching insertion attempt. The read-only database query checks the relationship to history only. It never requests transcript contents.
