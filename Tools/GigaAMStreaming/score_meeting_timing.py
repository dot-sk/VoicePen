"""Score MeetingLevelProbe --timing stdout. Only use the known public fixtures."""
import argparse
import array
import itertools
import math
import re
import statistics
import wave
from collections import Counter
from pathlib import Path


def bounds(name):
    with wave.open(str(Path(".local/gigaam-stream-native/verify/samples") / (name + ".wav"))) as f:
        assert (f.getframerate(), f.getnchannels(), f.getsampwidth()) == (16000, 1, 2)
        samples = array.array("h", f.readframes(f.getnframes()))
    energy = [sum(x*x for x in samples[i:i+320]) for i in range(0, len(samples), 320)]
    threshold = max(energy) * 0.001
    active = [i for i, power in enumerate(energy) if power >= threshold]
    return min(active) * .02, (max(active) + 1) * .02


def score(name, errors):
    if not errors:
        print(name, "no matches")
        return
    absolute = sorted(map(abs, errors))
    print(name, len(errors), "absolute median/p95/max (s)",
          *(round(x, 3) for x in (statistics.median(absolute), absolute[math.ceil(.95*len(errors))-1], absolute[-1])),
          "signed first/last", round(errors[0], 3), round(errors[-1], 3))


def seconds(value):
    h, m, s = map(int, value.split(":"))
    return h*3600 + m*60 + s


def verify_rows(rows, duration, russian, reverse):
    if duration in (12, 14):
        if [row[2] for row in rows] != [0, 1, 0]:
            raise ValueError("Expected A/B/A speaker transitions")
        if duration == 14 and "not" not in rows[0][3].lower().split("ask")[-1]:
            raise ValueError("Boundary word moved to the next speaker")
        return
    if len(rows) != duration // 12:
        raise ValueError(f"Expected {duration // 12} complete phrases, got {len(rows)}")
    controls = ["ru-short", "jfk"]
    if reverse:
        controls.reverse()
    for i, (start, end, label, text) in enumerate(rows):
        if label != i % 2 or not (12*i <= start <= 12*i + 2 and start < end <= 12*(i+1)):
            raise ValueError(f"Wrong speaker or time slot at phrase {i+1}")
        if russian:
            markers = ("добавил", "возможностей") if label == int(reverse) else ("рима", "церемонией")
            if not all(marker in text.lower() for marker in markers):
                raise ValueError(f"Missing phrase marker at phrase {i+1}")
        else:
            control = Path(".local/gigaam-stream-native") / (controls[label] + ".batch")
            reference = control.read_text().splitlines()[-1]
            if re.findall(r"\w+", text.lower()) != re.findall(r"\w+", reference.lower()):
                raise ValueError(f"Unexpected words at phrase {i+1}")


def diarization_error(reference, turns, duration):
    """10 ms frames, no collar, overlap included, best global speaker mapping."""
    def frames(intervals):
        return [
            {s for a, b, s in intervals if a <= (i + .5) / 100 < b}
            for i in range(duration * 100)
        ]

    ref = frames(reference)
    total = sum(map(len, ref))
    ids = sorted({s for _, _, s in turns})
    candidates = []
    for order in itertools.permutations(range(max(len(ids), 2)), len(ids)):
        mapping = dict(zip(ids, order))
        hyp = frames([(a, b, mapping[s]) for a, b, s in turns])
        missed = extra = confused = 0
        for r, h in zip(ref, hyp):
            missed += max(0, len(r) - len(h))
            extra += max(0, len(h) - len(r))
            confused += min(len(r), len(h)) - len(r & h)
        candidates.append(((missed + extra + confused) / total, missed, extra, confused))
    rate, missed, extra, confused = min(candidates)
    print(f"DER {rate:.2%}, reference {total/100:.2f} speaker-s, "
          f"miss {missed/100:.2f}, false alarm {extra/100:.2f}, confusion {confused/100:.2f}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path)
    parser.add_argument("--russian", action="store_true")
    parser.add_argument("--reverse", action="store_true")
    parser.add_argument("--stagger", action="store_true")
    parser.add_argument("--verify", action="store_true", help="Fail on missing phrases or incorrect labels in the public controls")
    args = parser.parse_args()
    log = args.log.read_text()
    duration = int(re.search(r"^replay (\d+) ", log, re.M)[1])
    raw, saved = log.split("SAVED ", 1)
    lines = saved.split("\nreplay ", 1)[0].splitlines()
    turns = [(float(a), float(b), int(s)) for a, b, s in re.findall(r"^TURN (\S+) (\S+) (\d+)", raw, re.M)]
    words = [(float(a), float(b)) for a, b in re.findall(r"^WORD (\S+) (\S+) ", raw, re.M)]
    rows = []
    for line in lines[1:]:
        match = re.fullmatch(r"\[([\d:]+) - ([\d:]+)\] (?:Speaker (\d+): )?(.+)", line)
        if match:
            a, b, label, text = match.groups()
            rows.append((seconds(a), seconds(b), int(label or 0)-1, text))
    print("seconds", duration, "speakers", lines[0], "saved rows per speaker (-1 unlabeled)", Counter(r[2] for r in rows))
    if args.verify:
        verify_rows(rows, duration, args.russian, args.reverse)
    if duration in (12, 14):
        path = Path(".local/gigaam-stream-native/verify/tests/golden")
        ref = path / ("sortformer/sortformer-2spk-mix.rttm" if duration == 12 else "parakeet/multitalker-2spk-mix.rttm")
        reference = []
        for line in ref.read_text().splitlines():
            fields = line.split()
            a, length = map(float, fields[3:5])
            print(fields[7], "reference", a, a+length)
            reference.append((a, a + length, ["spk_A", "spk_B"].index(fields[7])))
        diarization_error(reference, turns, duration)
        for a, b, s in turns:
            print("detected", s, round(a, 2), round(b, 2))
        return
    assert duration % 24 == 0
    refs = [bounds("ru-short"), bounds("fleurs-ru" if args.russian else "jfk")]
    if args.reverse:
        refs.reverse()
    print("reference windows", refs)
    for speaker, (start, end) in enumerate(refs):
        errors = [[] for _ in range(6)]
        labels = Counter()
        for t in range(speaker*12, duration, 24):
            shift = [0, .23, .49, .79][t // 24 % 4] if args.stagger else 0
            active = [x for x in turns if t <= (x[0]+x[1])/2 < t+12]
            timed = [x for x in words if t <= x[0] < t+12]
            rendered = [x for x in rows if t <= x[0] < t+12]
            labels[tuple(sorted(set(x[2] for x in active)))] += 1
            for i, group in enumerate([active, timed, rendered]):
                if group:
                    errors[2*i].append(group[0][0] - t - shift - start)
                    errors[2*i+1].append(group[-1][1] - t - shift - end)
        print("slot", speaker, "detected ids", labels)
        for name, values in zip(("turn start","turn end","ASR start","ASR end","saved start","saved end"), errors):
            score(name, values)
    if args.russian:
        for anchor in ("добавил", "рима", "возможностей", "церемонией"):
            print(anchor, Counter(label for _, _, label, text in rows if anchor in text.lower()))


if __name__ == "__main__":
    main()
