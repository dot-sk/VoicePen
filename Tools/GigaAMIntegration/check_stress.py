"""Validate the v4 two-hour adapter result and source-relative speech positions."""
import argparse
import json
import math
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--result", type=Path, required=True)
parser.add_argument("--output", type=Path, required=True)
args = parser.parse_args()
result = json.loads(args.result.read_text())

if result["status"] != "completed" or result["duration_s"] != 7200 or result["input_samples"] != 115_200_000:
    raise ValueError("Incomplete two-hour adapter result")
if (
    result["package_id"] != "voicepen-gigaam-v4-1"
    or result["model_sha256"] != "debd6179b9948beba5c60c0944285e577f732610dd50dee1233884e4b46e3e29"
    or not result["native_backend"].startswith("MTL")
):
    raise ValueError("Expected the pinned GigaAM v4 Q8_0 runtime on Metal")
speech_duration = result["speech_duration_s"]
first_start = result["first_word_start_s"]
last_end = result["last_word_end_s"]
if (
    not 0 < speech_duration < result["duration_s"] / 2
    or not 0 <= first_start < speech_duration
    or not result["duration_s"] - speech_duration < last_end <= result["duration_s"] + 0.04
    or result["anchor_occurrences"] < 2
):
    raise ValueError("Missing or mistimed speech at a fixture boundary")
if not math.isfinite(result["wall_s"]) or result["wall_s"] <= 0 or result["peak_rss_bytes"] <= 0:
    raise ValueError("Missing execution measurements")

evidence = {
    key: result[key]
    for key in (
        "duration_s", "input_samples", "speech_duration_s", "first_word_start_s", "last_word_end_s",
        "anchor_occurrences", "wall_s", "peak_rss_bytes", "model_sha256", "package_id", "native_backend",
    )
}
args.output.write_text(json.dumps(evidence, indent=2) + "\n")
print(json.dumps(evidence))
