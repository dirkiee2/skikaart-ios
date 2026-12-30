#!/usr/bin/env bash
# Tijdelijke proef: krijgt een training hartslag als hij begint voordat het verzoek om toegang klaar is?
set -uo pipefail
mode=$1; OUT=proef; mkdir -p $OUT
device=$(xcrun simctl list -j | python3 -c '
import json, subprocess, sys
data = json.load(sys.stdin)
kind = [d for d in data["devicetypes"] if d["name"].startswith("Apple Watch") and "46mm" in d["name"]][-1]
runtime = max((r for r in data["runtimes"] if r["isAvailable"] and r["name"].startswith("watchOS")), key=lambda r: [int(x) for x in r["version"].split(".")])
print(subprocess.check_output(["xcrun", "simctl", "create", "Proef", kind["identifier"], runtime["identifier"]], text=True).strip())
')
xcrun simctl boot "$device"
xcodebuild build-for-testing -project apple/Skikaart.xcodeproj -scheme SkikaartWatch -destination "platform=watchOS Simulator,id=$device" -derivedDataPath build-watch > $OUT/build.log 2>&1 || { grep error: $OUT/build.log | head; exit 1; }
for n in 1 2 3; do
  [ $n = 1 ] || { xcrun simctl shutdown "$device"; xcrun simctl erase "$device"; xcrun simctl boot "$device"; }
  xcrun simctl bootstatus "$device" -b > /dev/null
  xcrun simctl install "$device" build-watch/Build/Products/Debug-watchsimulator/SkikaartWatch.app
  xcrun simctl launch "$device" nl.skikaart.app.watchkitapp -skiStoreSample skidag || true
  sleep 20; xcrun simctl terminate "$device" nl.skikaart.app.watchkitapp || true
  race=0; [ "$mode" = vroeg ] && race=1
  TEST_RUNNER_SKI_RACE=$race xcodebuild test-without-building -project apple/Skikaart.xcodeproj -scheme SkikaartWatch -destination "platform=watchOS Simulator,id=$device" -derivedDataPath build-watch \
    -only-testing:SkikaartWatchUITests/SkikaartWatchUITests/test01_workoutMeasuresHeartRateAndIsSaved > $OUT/test-$n.log 2>&1
  echo "UITSLAG $mode $n: $(grep -E "Test Case.*(passed|failed)" $OUT/test-$n.log | tail -1) $(grep -oE "error: -.*" $OUT/test-$n.log | head -1)"
  xcrun simctl spawn "$device" log show --last 6m --style compact --predicate 'category == "PROEF"' | grep PROEF | tee $OUT/log-$n.txt
done
xcrun simctl delete "$device"
