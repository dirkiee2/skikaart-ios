#!/usr/bin/env bash
# Draait de interactieve XCUITest-suite (SkikaartUITests) op de iOS 27-simulator,
# neemt een schermvideo op en exporteert alle PNG-schermafdrukken + testoverzicht uit .xcresult.
# Gebruik: scripts/simulator-native-ui-tests.sh <uitvoermap> [test_filter] [light|dark] [derived_data]
set -euo pipefail
OUT="$1"
FILTER="${2:-}"
APPEARANCE="${3:-light}"
DERIVED="${4:-build-native-ui}"
BUNDLE="nl.skikaart.app"
mkdir -p "$OUT"
OUT_ABS="$(cd "$OUT" && pwd)"
RESULT_BUNDLE="$OUT_ABS/SkikaartUITests.xcresult"
rm -rf "$RESULT_BUNDLE"

DEVICE_INFO=$(xcrun simctl list devices available -j | python3 -c '
import json, re, sys
devs = [(rt, d) for rt, ds in json.load(sys.stdin)["devices"].items() if "iOS" in rt for d in ds]
# Een gewone iPhone met nummer ("iPhone 18", "iPhone 18 Pro"), geen opvouwbaar, mini- of extra groot model.
pick = [(rt, d) for rt, d in devs if re.fullmatch(r"iPhone \d+( Pro)?", d["name"])]
if not pick:
    sys.exit("Geen gewone iPhone-simulator gevonden: " + ", ".join(sorted({d["name"] for _, d in devs})))
latest = max(rt for rt, _ in pick)
rt, d = max((p for p in pick if p[0] == latest), key=lambda p: (int(re.search(r"\d+", p[1]["name"]).group()), "Pro" not in p[1]["name"]))
print(d["udid"] + "|" + d["name"] + "|" + rt)
')
IFS="|" read -r DEVICE DEVICE_NAME RUNTIME <<< "$DEVICE_INFO"
echo "UI-test simulator: $DEVICE_NAME ($DEVICE) · $RUNTIME · $APPEARANCE"

xcrun simctl boot "$DEVICE" || true
xcrun simctl bootstatus "$DEVICE" -b
xcrun simctl ui "$DEVICE" appearance "$APPEARANCE" || true
xcrun simctl status_bar "$DEVICE" override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 || true
xcrun simctl location "$DEVICE" set 46.9645,10.2985 || true

# Bouw app + UI-testrunner vooraf zodat we schoon kunnen installeren en toestemmingen verlenen vóór de eerste start.
xcodebuild build-for-testing \
  -project apple/Skikaart.xcodeproj \
  -scheme SkikaartUITests \
  -destination "platform=iOS Simulator,id=$DEVICE" \
  -derivedDataPath "$DERIVED" \
  2>&1 | tail -n 80

APP_PATH="$DERIVED/Build/Products/Debug-iphonesimulator/Skikaart.app"
# Op een verse simulator vertaalt Metal de kaart bij de eerste starts, en staat de app soms een halve minuut stil.
# Doe dat los van de tests. Daarna begint de app weer schoon.
xcrun simctl install "$DEVICE" "$APP_PATH"
for start in "" "gebied/7c2f2690d339"; do
  xcrun simctl launch --terminate-running-process "$DEVICE" "$BUNDLE" -skikaartStart "$start" || true
  sleep 45
done
xcrun simctl terminate "$DEVICE" "$BUNDLE" || true
xcrun simctl uninstall "$DEVICE" "$BUNDLE" 2>/dev/null || true
xcrun simctl install "$DEVICE" "$APP_PATH"
xcrun simctl privacy "$DEVICE" grant location-always "$BUNDLE" || xcrun simctl privacy "$DEVICE" grant location "$BUNDLE" || true
xcrun simctl privacy "$DEVICE" grant notifications "$BUNDLE" 2>/dev/null || true
python3 "$(dirname "$0")/seed-ski-days.py" apple/TestData/skidag-ischgl.json \
  "$(xcrun simctl get_app_container "$DEVICE" "$BUNDLE" data)/Documents/skikaart"

# Neem het volledige interactieve testverloop op als MP4-schermvideo.
VIDEO_PATH="$OUT_ABS/ui-tests-video.mp4"
xcrun simctl io "$DEVICE" recordVideo --codec=h264 --force "$VIDEO_PATH" >/dev/null 2>&1 &
REC_PID=$!
stop_video() {
  if [ -n "${REC_PID:-}" ] && kill -0 "$REC_PID" 2>/dev/null; then
    kill -INT "$REC_PID" 2>/dev/null || true
    wait "$REC_PID" 2>/dev/null || true
  fi
}
trap stop_video EXIT

TEST_ARGS=(
  test-without-building
  -project apple/Skikaart.xcodeproj
  -scheme SkikaartUITests
  -destination "platform=iOS Simulator,id=$DEVICE"
  -derivedDataPath "$DERIVED"
  -resultBundlePath "$RESULT_BUNDLE"
)
if [ -n "$FILTER" ]; then
  # xcodebuild geeft TEST_RUNNER_-variabelen door aan de testrunner.
  if [[ "$FILTER" == *test17_* ]]; then export TEST_RUNNER_REAL_DOWNLOAD=1; fi
  IFS=',' read -ra FILTERS <<< "$FILTER"
  for test_id in "${FILTERS[@]}"; do
    TEST_ARGS+=("-only-testing:$test_id")
  done
fi

LOG_START="$(date '+%Y-%m-%d %H:%M:%S')"

# Blijft een zoekopdracht van de test hangen, leg dan vast waar de app op dat moment mee bezig is.
watch_for_stall() {
  local seen=0 now pid
  while sleep 2; do
    now=$(grep -c "(retry 1)" "$OUT_ABS/xcodebuild-uitest.log" 2>/dev/null || true)
    if [ "${now:-0}" -gt "$seen" ]; then
      seen=$now
      pid=$(pgrep -f "Skikaart.app/Skikaart( |$)" | head -n 1 || true)
      [ -n "$pid" ] || continue
      sample "$pid" 5 -file "$OUT_ABS/vastgelopen-$seen.txt" >/dev/null 2>&1 || true
      ps -Ao pcpu,comm -r | head -n 12 > "$OUT_ABS/vastgelopen-$seen-processen.txt" || true
    fi
  done
}
watch_for_stall &
STALL_PID=$!

set +e
xcodebuild "${TEST_ARGS[@]}" 2>&1 | tee "$OUT_ABS/xcodebuild-uitest.log" | tail -n 120
TEST_STATUS=${PIPESTATUS[0]}
set -e
kill "$STALL_PID" 2>/dev/null || true

stop_video
trap - EXIT

# Bewaar crashrapporten van de app (ook uit submappen als Retired) zodat ze in het CI-artifact belanden.
mkdir -p "$OUT_ABS/crashes"
if [ -d "$HOME/Library/Logs/DiagnosticReports" ]; then
  find "$HOME/Library/Logs/DiagnosticReports" -type f -name 'Skikaart*' -exec cp {} "$OUT_ABS/crashes/" \; 2>/dev/null || true
fi
echo "Gekopieerde crashrapporten:"
ls -la "$OUT_ABS/crashes" || true

# Systeemlog van de simulator tijdens de tests: waarom iOS de app stopte (watchdog, geheugen) en wat WebKit deed.
xcrun simctl spawn "$DEVICE" log show --style compact --start "$LOG_START" \
  --predicate 'process == "Skikaart" OR eventMessage CONTAINS[c] "nl.skikaart.app" OR eventMessage CONTAINS[c] "watchdog"' \
  > "$OUT_ABS/simulator-log.txt" 2>&1 || true
gzip -f "$OUT_ABS/simulator-log.txt" || true
ls -lh "$OUT_ABS/simulator-log.txt.gz" 2>/dev/null || true

# Exporteer testoverzicht en alle PNG-schermafdrukken netjes op naam uit de .xcresult-bundel.
if [ -d "$RESULT_BUNDLE" ]; then
  xcrun xcresulttool get test-results summary --path "$RESULT_BUNDLE" > "$OUT_ABS/summary.json" 2>/dev/null || true
  RAW_ATTACH="$OUT_ABS/raw-attachments"
  mkdir -p "$RAW_ATTACH" "$OUT_ABS/screenshots"
  xcrun xcresulttool export attachments --path "$RESULT_BUNDLE" --output-path "$RAW_ATTACH" 2>/dev/null || true
  python3 - "$RAW_ATTACH" "$OUT_ABS/screenshots" <<'PY' || true
import json, os, re, shutil, sys
raw_dir, out_dir = sys.argv[1], sys.argv[2]
manifest_path = os.path.join(raw_dir, "manifest.json")
if os.path.exists(manifest_path):
    shutil.copy2(manifest_path, os.path.join(out_dir, "manifest.json"))
    for test in json.load(open(manifest_path)):
        for att in test.get("attachments", []):
            src_name = att.get("exportedFileName", "")
            if not src_name.lower().endswith(".png"):
                continue
            src = os.path.join(raw_dir, src_name)
            if not os.path.exists(src):
                continue
            human = att.get("suggestedHumanReadableName", src_name)
            clean = re.sub(r"_[0-9]+_[0-9A-Fa-f-]+\.png$", ".png", human)
            clean = re.sub(r"[^A-Za-z0-9._-]+", "_", clean)
            shutil.copy2(src, os.path.join(out_dir, clean))
PY
  rm -rf "$RAW_ATTACH"
  echo "Geëxporteerde schermafdrukken:"
  ls -la "$OUT_ABS/screenshots" || true
fi

if [ -f "$VIDEO_PATH" ]; then
  ls -lh "$VIDEO_PATH"
fi

exit "$TEST_STATUS"
