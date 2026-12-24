#!/usr/bin/env bash
# Draait de schermtests van de Watch-app en bewaart de schermafdrukken.
set -euo pipefail
OUT="${1:-watch-test-results}"
mkdir -p "$OUT/screenshots"
device=$(xcrun simctl list devices available -j | python3 -c '
import sys, json
devices = json.load(sys.stdin)["devices"]
choices = [d for rt, rows in devices.items() if "watchOS" in rt for d in rows if "46mm" in d["name"]]
if not choices: sys.exit("Geen Apple Watch-simulator van 46 mm")
print(choices[-1]["udid"])
')
xcrun simctl bootstatus "$device" -b
status=0
xcodebuild test -project apple/Skikaart.xcodeproj -scheme SkikaartWatch \
  -destination "platform=watchOS Simulator,id=$device" \
  -resultBundlePath "$OUT/Watch.xcresult" -derivedDataPath build-watch > "$OUT/xcodebuild-watch.log" 2>&1 || status=$?
grep -E "error:|Test Case|Executed|\*\* " "$OUT/xcodebuild-watch.log" | tail -n 40 || true
if [ -d "$OUT/Watch.xcresult" ]; then
  xcrun xcresulttool export attachments --path "$OUT/Watch.xcresult" --output-path "$OUT/raw" || true
  python3 - "$OUT" <<'PY'
from pathlib import Path
import json, re, shutil, sys
out = Path(sys.argv[1])
manifest = out / "raw/manifest.json"
if manifest.exists():
    for test in json.loads(manifest.read_text()):
        for item in test.get("attachments", []):
            name = re.sub(r"_\d+_[0-9A-F-]+(?=\.png$)", "", item.get("suggestedHumanReadableName", ""))
            if re.match(r"\d\d-.*\.png$", name):
                shutil.copyfile(out / "raw" / item["exportedFileName"], out / "screenshots" / name)
PY
fi
rm -rf "$OUT/raw" "$OUT/Watch.xcresult"
exit "$status"
