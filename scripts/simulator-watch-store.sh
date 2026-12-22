#!/usr/bin/env bash
set -euo pipefail
device=$(xcrun simctl list devices available -j | python3 -c '
import sys, json
devices = json.load(sys.stdin)["devices"]
choices = [d for rt, rows in devices.items() if "watchOS" in rt for d in rows if "46mm" in d["name"]]
if not choices: sys.exit("Geen Apple Watch-simulator van 46 mm")
print(choices[0]["udid"])
')
xcodebuild build -project apple/Skikaart.xcodeproj -scheme SkikaartWatch \
  -configuration Release -destination "platform=watchOS Simulator,id=$device" \
  -derivedDataPath build-watch | tail -50
app=build-watch/Build/Products/Release-watchsimulator/SkikaartWatch.app
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
mkdir -p watch-shots
for scenario in skidag vandaag; do
  xcrun simctl launch --terminate-running-process "$device" nl.skikaart.app.watchkitapp \
    -AppleLocale nl_NL -AppleLanguages '(nl)' -skiStoreSample "$scenario"
  sleep 12
  xcrun simctl io "$device" screenshot "watch-shots/$scenario.png"
  python3 scripts/png-store-ready.py "watch-shots/$scenario.png" 416x496
done
