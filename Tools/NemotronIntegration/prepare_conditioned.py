"""Generate identical PCM16 inputs for replay through Core ML and GGUF."""
from pathlib import Path
import sys
import wave

sys.path.insert(0, "Tools/NoSpeech")
from study import np, prepare, silero, vad


def condition(root):
    silero()
    output = root / "conditioned/fixtures"
    output.mkdir(exist_ok=False, parents=True)
    for group in ("words", "independent"):
        count = 0
        for file in sorted((root / group / "fixtures").glob("*.wav")):
            with wave.open(str(file)) as source:
                assert (source.getframerate(), source.getnchannels(), source.getsampwidth()) == (16000, 1, 2)
                samples = np.frombuffer(source.readframes(source.getnframes()), "<i2").astype("f") / 32768
            full, trim, _ = prepare(samples)
            if vad(full)["peak"] < .5:
                continue
            signal = trim if len(trim) else full
            with wave.open(str(output / (group + "-" + file.name)), "wb") as target:
                target.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
                target.writeframes(np.rint(signal * 32768).clip(-32768, 32767).astype("<i2").tobytes())
            count += 1
        print(group, count)


if __name__ == "__main__":
    condition(Path(sys.argv[1]))
