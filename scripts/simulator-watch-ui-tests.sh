#!/usr/bin/env bash
# Draait de schermtests van de Watch-app en bewaart de schermafdrukken.
# Tweede argument: hoe vaak de eerste training daarna nog op een schone simulator wordt getest (standaard 0).
set -euo pipefail
OUT="${1:-watch-test-results}"
EXTRA="${2:-0}"
mkdir -p "$OUT/screenshots"
# Een eigen Watch zonder gekoppelde iPhone. Anders start er een tweede simulator mee en wordt de computer te traag.
device=$(xcrun simctl list -j | python3 -c '
import json, subprocess, sys
data = json.load(sys.stdin)
kind = [d for d in data["devicetypes"] if d["name"].startswith("Apple Watch") and "46mm" in d["name"]][-1]
runtimes = [r for r in data["runtimes"] if r["isAvailable"] and r["name"].startswith("watchOS")
            and any(t["identifier"] == kind["identifier"] for t in r["supportedDeviceTypes"])]
runtime = max(runtimes, key=lambda r: [int(x) for x in r["version"].split(".")])
print(subprocess.check_output(["xcrun", "simctl", "create", "Skikaart-test", kind["identifier"], runtime["identifier"]], text=True).strip())
')
trap 'xcrun simctl delete "$device" || true' EXIT
echo "Watch-simulator $device"
xcrun simctl boot "$device"
xcodebuild build-for-testing -project apple/Skikaart.xcodeproj -scheme SkikaartWatch \
  -destination "platform=watchOS Simulator,id=$device" -derivedDataPath build-watch > "$OUT/xcodebuild-build.log" 2>&1 || {
    grep -E "error:|\*\* " "$OUT/xcodebuild-build.log" | tail -n 40; exit 1; }
xcrun simctl bootstatus "$device" -b
# De eerste start op een verse simulator duurt lang. Doe die los van de test, met een beeld als bewijs.
xcrun simctl install "$device" build-watch/Build/Products/Debug-watchsimulator/SkikaartWatch.app
for attempt in 1 2 3; do
  xcrun simctl launch "$device" nl.skikaart.app.watchkitapp -AppleLocale nl_NL -AppleLanguages '(nl)' -skiStoreSample skidag && break
  echo "Starten mislukt, poging $attempt"; sleep 15
done
sleep 20
xcrun simctl io "$device" screenshot "$OUT/screenshots/00-los-gestart.png" || true
xcrun simctl terminate "$device" nl.skikaart.app.watchkitapp || echo "De Watch-app draaide niet meer"
status=0
xcodebuild test-without-building -project apple/Skikaart.xcodeproj -scheme SkikaartWatch \
  -destination "platform=watchOS Simulator,id=$device" \
  -resultBundlePath "$OUT/Watch.xcresult" -derivedDataPath build-watch > "$OUT/xcodebuild-watch.log" 2>&1 || status=$?
grep -E "error:|Test Case|Executed|\*\* " "$OUT/xcodebuild-watch.log" | tail -n 40 || true
app_log() {
  xcrun simctl spawn "$device" log show --last 8m --style compact \
    --predicate 'subsystem == "nl.skikaart.app" AND category == "training"' | grep "app:training" | tee -a "$OUT/training.log" || true
}
app_log
for ((round = 1; round <= EXTRA; round++)); do
  # Alleen een schone Watch vraagt opnieuw om toegang tot Gezondheid.
  xcrun simctl shutdown "$device" || true
  xcrun simctl erase "$device"
  xcrun simctl boot "$device"
  xcrun simctl bootstatus "$device" -b
  xcrun simctl install "$device" build-watch/Build/Products/Debug-watchsimulator/SkikaartWatch.app
  xcrun simctl launch "$device" nl.skikaart.app.watchkitapp -AppleLocale nl_NL -AppleLanguages '(nl)' -skiStoreSample skidag || true
  sleep 20
  xcrun simctl terminate "$device" nl.skikaart.app.watchkitapp || true
  echo "Eerste training, ronde $round" | tee -a "$OUT/training.log"
  xcodebuild test-without-building -project apple/Skikaart.xcodeproj -scheme SkikaartWatch \
    -destination "platform=watchOS Simulator,id=$device" -derivedDataPath build-watch \
    -only-testing:SkikaartWatchUITests/SkikaartWatchUITests/test01_workoutMeasuresHeartRateAndIsSaved \
    > "$OUT/xcodebuild-training-$round.log" 2>&1 || status=$?
  grep -E "error:|Test Case.*(passed|failed)" "$OUT/xcodebuild-training-$round.log" | tee -a "$OUT/training.log" || true
  app_log
done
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
# Dezelfde schermen op de kleinste Watch, alleen als beeld.
xcrun simctl shutdown "$device" || true
small=$(xcrun simctl list -j | python3 -c '
import json, re, subprocess, sys
data = json.load(sys.stdin)
runtime = max((r for r in data["runtimes"] if r["isAvailable"] and r["name"].startswith("watchOS")),
              key=lambda r: [int(x) for x in r["version"].split(".")])
kinds = [t for t in runtime["supportedDeviceTypes"] if re.search(r"(\d+)mm", t["name"])]
kind = min(kinds, key=lambda t: int(re.search(r"(\d+)mm", t["name"]).group(1)))
print("Kleinste Watch", kind["name"], file=sys.stderr)
print(subprocess.check_output(["xcrun", "simctl", "create", "Skikaart-klein", kind["identifier"], runtime["identifier"]], text=True).strip())
') || small=""
if [ -n "$small" ]; then
  xcrun simctl bootstatus "$small" -b || true
  xcrun simctl install "$small" build-watch/Build/Products/Debug-watchsimulator/SkikaartWatch.app || true
  pause=25
  for shot in skidag/run skidag/today skidag/heights pauze/run vandaag/today; do
    sample=${shot%/*} page=${shot#*/}
    xcrun simctl launch --terminate-running-process "$small" nl.skikaart.app.watchkitapp \
      -AppleLocale nl_NL -AppleLanguages '(nl)' -skiStoreSample "$sample" -skiStorePage "$page" || true
    sleep "$pause"; pause=10
    xcrun simctl io "$small" screenshot "$OUT/screenshots/40-klein-$sample-$page.png" || true
  done
  xcrun simctl delete "$small" || true
fi
find ~/Library/Logs/DiagnosticReports -name "SkikaartWatch*" -exec cp {} "$OUT/" \; 2>/dev/null || true
rm -rf "$OUT/raw" "$OUT/Watch.xcresult"
exit "$status"
