"""Generate the same 441 public and synthetic negative controls as the decoder comparison."""
import argparse
from pathlib import Path
import numpy as np


def signals(esc):
    files = sorted(esc.glob("*.f32"))
    if len(files) != 120:
        raise ValueError("Cache the 120 ESC clips with Tools/NoSpeech first")
    for path in files:
        audio = np.fromfile(path, dtype="<f4")
        assert len(audio) == 80_000
        yield audio
        yield audio[:16_000]
    t = np.arange(32_000) / 16_000
    for seed in range(10):
        rng = np.random.default_rng(seed)
        for db in (-65, -55, -45, -35, -25):
            for signal in (rng.normal(size=len(t)), np.sin(2*np.pi*100*t),
                           np.sin(2*np.pi*700*t)*(t < .35), np.arange(len(t)) == 5000):
                yield signal * 10**(db/20)
    yield np.zeros(len(t))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("esc", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.mkdir(exist_ok=False)
    for i, audio in enumerate(signals(args.esc)):
        audio.astype("<f4").tofile(args.output / f"{i:03}.f32")
