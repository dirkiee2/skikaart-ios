#!/usr/bin/env bash
# Draait de interactieve XCUITest-suite (SkikaartUITests) op de iOS 26-simulator,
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
import json, sys
devs = [(rt, d) for rt, ds in json.load(sys.stdin)["devices"].items() if "iOS" in rt for d in ds]
pick = [(rt, d) for rt, d in devs if d["name"].startswith("iPhone") and "Plus" not in d["name"] and "Max" not in d["name"] and "SE" not in d["name"]]
rt, d = (pick or devs)[-1]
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
xcrun simctl uninstall "$DEVICE" "$BUNDLE" 2>/dev/null || true
xcrun simctl install "$DEVICE" "$APP_PATH"
xcrun simctl privacy "$DEVICE" grant location-always "$BUNDLE" || xcrun simctl privacy "$DEVICE" grant location "$BUNDLE" || true
xcrun simctl privacy "$DEVICE" grant notifications "$BUNDLE" 2>/dev/null || true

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
if [ "$FILTER" = "audit-remaining" ]; then
  python3 -u scripts/audit/mock_family.py > "$OUT_ABS/local-family.log" 2>&1 &
  FIXTURE_PID=$!
  trap 'stop_video; kill "$FIXTURE_PID" 2>/dev/null || true' EXIT
  APP_DATA=$(xcrun simctl get_app_container "$DEVICE" "$BUNDLE" data)
  mkdir -p "$APP_DATA/Documents"
  cp scripts/audit/audit-import.gpx "$APP_DATA/Documents/SkiAuditGPX.gpx"
  TEST_ARGS+=(-parallel-testing-enabled NO -only-testing:SkikaartUITests/AuditFamily -only-testing:SkikaartUITests/AuditImport -only-testing:SkikaartUITests/AuditRemainingControls)
elif [ -n "$FILTER" ]; then
  TEST_ARGS+=("-only-testing:$FILTER")
fi

set +e
xcodebuild "${TEST_ARGS[@]}" 2>&1 | tee "$OUT_ABS/xcodebuild-uitest.log" | tail -n 120
TEST_STATUS=${PIPESTATUS[0]}
set -e

stop_video
trap - EXIT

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

if [ "$FILTER" = "audit-remaining" ]; then
  cat "$OUT_ABS/summary.json" || true
  grep -E "Test Case .* (passed|failed)|error: .*|XCTAssert.*failed" "$OUT_ABS/xcodebuild-uitest.log" | tail -n 40 || true
  kill "$FIXTURE_PID" 2>/dev/null || true
fi
exit "$TEST_STATUS"
