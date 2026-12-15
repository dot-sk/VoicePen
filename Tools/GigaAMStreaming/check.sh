#!/bin/sh
set -eu
umask 077
P=.local/asr-quality/v4-probe
T=Tools/GigaAMStreaming
D=.local/gigaam-stream-native
PY="$P/transcribe.cpp-1690f28829bb5690de013b5b9b9d1c387b373209/scripts/envs/gigaam-v4/.venv/bin/python"
M="$P/v4-Q8_0.gguf"
export HF_HUB_OFFLINE=1
unset VOICEPEN_TRACE VOICEPEN_CONTEXT_MS
"$D/v4" "$M" "$D/ru.pcm" 2>"$D/v4.log"
if [ -f "$P/v4-F16.gguf" ]; then
    "$D/replay" "$P/v4-F16.gguf" "$D/ru.pcm" reject 2>"$D/reject.log"
fi
if [ -n "${VOICEPEN_SECOND_MODEL:-}" ]; then
    "$D/replay" "$VOICEPEN_SECOND_MODEL" "$D/jfk.pcm" 1600 >"$D/nemo.txt" 2>"$D/nemo.log"
    awk 'NR==1 {if ($4<=0 || $4>=11000) exit 1} NR==4 {if (!length) exit 1} END {if (NR!=4) exit 1}' "$D/nemo.txt"
fi
DYLD_PRINT_LIBRARIES=1 "$D/replay" "$M" "$D/ru.pcm" test 1600 >"$D/test.txt" 2>"$D/test.log"
grep -F "$PWD/$D/build/src/VoicePenGigaAM.framework/" "$D/test.log"
: >"$D/native.f32"
VOICEPEN_TRACE="$D/native.f32" "$D/replay" "$M" "$D/ru.pcm" 1600 >"$D/smoke" 2>"$D/smoke.log"
for pcm in "$D"/*.pcm; do
    "$D/bundled" "$M" "$pcm" batch >"${pcm%.pcm}.batch" 2>"${pcm%.pcm}.batch.log"
done
for ctx in 320 160 640; do
  for pcm in "$D"/*.pcm; do
    name=${pcm%.pcm}-$ctx
    VOICEPEN_CONTEXT_MS=$ctx "$D/replay" "$P/v4-Q8_0.gguf" "$pcm" 1600 997 irregular batch >"$name.out" 2>"$name.log"
  done
done
"$D/replay" "$M" "$D/long.raw" 1600 997 >"$D/long.txt" 2>"$D/long.log"
if [ "${SKIP_PACED:-0}" = 0 ]; then
    set -- paced
    for i in 1 2 3 4 5; do set -- "$@" paced paced paced paced; done
    "$D/replay" "$M" "$D/ru.pcm" "$@" batch batch >"$D/ru.paced" 2>"$D/ru.paced.log"
    "$D/replay" "$M" "$D/dots.pcm" paced paced paced paced batch batch >"$D/dots.paced" 2>"$D/dots.paced.log"
    set -- batch
    for i in 1 2 3 4 5; do set -- "$@" batch batch batch batch; done
    for clip in ru dots; do
        "$D/bundled" "$M" "$D/$clip.pcm" "$@" >"$D/$clip.offline" 2>"$D/$clip.offline.log"
    done
fi
"$PY" -B "$T/compare.py"
