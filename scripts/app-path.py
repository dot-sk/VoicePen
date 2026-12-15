"""Print the VoicePen bundle path from xcodebuild -showBuildSettings -json."""

import json
import sys
from pathlib import Path

apps = [
    target["buildSettings"]
    for target in json.load(sys.stdin)
    if target.get("target") == "VoicePen"
]
if len(apps) != 1 or not apps[0].get("TARGET_BUILD_DIR") or not apps[0].get("FULL_PRODUCT_NAME"):
    sys.exit("Expected build settings for one VoicePen app target")
print(Path(apps[0]["TARGET_BUILD_DIR"]) / apps[0]["FULL_PRODUCT_NAME"])
