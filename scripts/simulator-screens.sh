#!/usr/bin/env bash
# Installeert de app in een iPhone-simulator en maakt schermafdrukken van de belangrijkste schermen.
# Gebruik: scripts/simulator-screens.sh <pad/naar/Skikaart.app> <uitvoermap>
set -euo pipefail
APP="$1"
OUT="$2"
mkdir -p "$OUT"
BUNDLE=nl.skikaart.app

# Nieuwste iPhone die beschikbaar is (geen Plus/Pro Max: gewone schermgrootte).
DEVICE=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devs = [d for rt, ds in json.load(sys.stdin)["devices"].items() if "iOS" in rt for d in ds]
pick = [d for d in devs if d["name"].startswith("iPhone") and "Plus" not in d["name"] and "Max" not in d["name"] and "SE" not in d["name"]]
print((pick or devs)[-1]["udid"])')
echo "Simulator: $DEVICE"
xcrun simctl boot "$DEVICE" || true
xcrun simctl bootstatus "$DEVICE" -b
xcrun simctl status_bar "$DEVICE" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 || true
xcrun simctl location "$DEVICE" set 46.9645,10.2985 || true
xcrun simctl privacy "$DEVICE" grant location "$BUNDLE" || true
xcrun simctl install "$DEVICE" "$APP"

shot() {
  sleep "$2"
  xcrun simctl io "$DEVICE" screenshot "$OUT/$1.png"
  echo "Schermafdruk: $1"
}

xcrun simctl launch "$DEVICE" "$BUNDLE"
shot 1-start 25
xcrun simctl openurl "$DEVICE" "skikaart://gebied/7c2f2690d339"
shot 2-ischgl 25
xcrun simctl openurl "$DEVICE" "skikaart://gebied/7c2f2690d339/piste/26"
shot 3-piste 25
xcrun simctl openurl "$DEVICE" "skikaart://gebied/0e7ba1fd10a2"
shot 4-mayrhofen 25

# Loopt de app nog? (Een crash zie je hier en in de systeemlog.)
if xcrun simctl spawn "$DEVICE" launchctl list | grep -q "$BUNDLE"; then echo "App draait nog."; else echo "LET OP: app draait niet meer"; xcrun simctl spawn "$DEVICE" log show --last 2m --predicate 'process == "Skikaart"' --style compact | tail -n 80 > "$OUT/log.txt" || true; fi
