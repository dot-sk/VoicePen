"""Generate public English fixtures only. No private files, models or network."""
import argparse
import hashlib
import json
from pathlib import Path
import random
import subprocess
import zipfile

import duckdb


def verified(path, digest):
    if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
        raise ValueError(f"Unexpected digest for {path.name}")
    return path


def prepare(root, libri, commands):
    root.mkdir(exist_ok=False, parents=True)
    (root / "fixtures").mkdir()
    refs = {}
    for i, (audio, text) in enumerate(duckdb.sql(
        "SELECT audio.bytes, text FROM read_parquet(?) ORDER BY id", params=[str(libri)]
    ).fetchall()):
        name = f"{i:03}.wav"
        subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-i", "pipe:0",
                        "-ar", "16000", "-ac", "1", str(root / "fixtures" / name)],
                       input=audio, check=True)
        refs[name] = text
    if len(refs) != 73:
        raise ValueError("Incomplete English fixture set")
    (root / "refs.json").write_text(json.dumps(refs))
    for group in ("words", "independent"):
        (root / group / "fixtures").mkdir(parents=True)
    rng = random.Random(434)
    with zipfile.ZipFile(commands) as archive:
        for label in "down go left no right stop up yes".split():
            names = sorted(n for n in archive.namelist()
                           if n.startswith(f"mini_speech_commands/{label}/") and n.endswith(".wav"))
            first = rng.sample(names, 12)
            held = random.Random("heldout-" + label).sample(sorted(set(names) - set(first)), 20)
            for group, selection in (("words", first), ("independent", held)):
                for index, name in enumerate(selection):
                    (root / group / "fixtures" / f"{label}-{index}.wav").write_bytes(archive.read(name))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("libri", type=Path)
    parser.add_argument("commands", type=Path)
    args = parser.parse_args()
    prepare(args.output,
            verified(args.libri, "4e69a06fa5edc90921e5e7e39a7084881f8b3ed9c805c574f4f39c6fde27c603"),
            verified(args.commands, "49650f2341b26d886b46b3f4fb8fed59e30300b17550f1ee4a768b3106cf93a0"))
