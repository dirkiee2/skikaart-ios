#!/usr/bin/env bash
# Installeert de native SwiftUI-app in een iPhone-simulator en maakt licht- & donkermodus schermafdrukken
# van alle kern-schermen (start, gebied, piste+Swift Charts, route, familie, skidag, 3D-vlucht, offline, zoeken).
# Gebruik: scripts/simulator-native-screens.sh <pad/naar/Skikaart.app> <uitvoermap>
set -euo pipefail
APP="$1"
OUT="$2"
mkdir -p "$OUT"
BUNDLE=nl.skikaart.app

DEVICE_INFO=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devs = [(rt, d) for rt, ds in json.load(sys.stdin)["devices"].items() if "iOS" in rt for d in ds]
pick = [(rt, d) for rt, d in devs if d["name"].startswith("iPhone") and "Plus" not in d["name"] and "Max" not in d["name"] and "SE" not in d["name"]]
rt, d = (pick or devs)[-1]
print(d["udid"] + "|" + d["name"] + "|" + rt)
')
IFS="|" read -r DEVICE DEVICE_NAME RUNTIME <<< "$DEVICE_INFO"
echo "Simulator (native): $DEVICE_NAME ($DEVICE) · $RUNTIME"

{
  echo "Device: $DEVICE_NAME ($DEVICE)"
  echo "Runtime: $RUNTIME"
  xcodebuild -version 2>/dev/null || true
  echo "iOS Simulator SDK: $(xcrun --sdk iphonesimulator --show-sdk-version 2>/dev/null || echo unknown)"
  echo "iOS Device SDK: $(xcrun --sdk iphoneos --show-sdk-version 2>/dev/null || echo unknown)"
} > "$OUT/build-info.txt"

xcrun simctl boot "$DEVICE" || true
xcrun simctl bootstatus "$DEVICE" -b
xcrun simctl status_bar "$DEVICE" override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 || true
xcrun simctl location "$DEVICE" set 46.9645,10.2985 || true
xcrun simctl install "$DEVICE" "$APP"
xcrun simctl privacy "$DEVICE" grant location-always "$BUNDLE" || xcrun simctl privacy "$DEVICE" grant location "$BUNDLE" || true
xcrun simctl privacy "$DEVICE" grant notifications "$BUNDLE" 2>/dev/null || true

shot() {
  local name="$1" mode="$2" start="${3:-}" wait="${4:-15}"
  xcrun simctl ui "$DEVICE" appearance "$mode" || true
  xcrun simctl terminate "$DEVICE" "$BUNDLE" 2>/dev/null || true
  if [ -n "$start" ]; then
    xcrun simctl launch "$DEVICE" "$BUNDLE" -skikaartStart "$start"
  else
    xcrun simctl launch "$DEVICE" "$BUNDLE" -skikaartStart ""
  fi
  sleep "$wait"
  xcrun simctl io "$DEVICE" screenshot "$OUT/$name.png"
  echo "Schermafdruk: $name ($mode)"
}

shot 1-native-start light "" 15
shot 2-native-ischgl light "gebied/7c2f2690d339" 18
shot 3-native-piste light "gebied/7c2f2690d339/piste/26" 22
shot 4-native-route light "gebied/7c2f2690d339/route/26-14" 26
shot 5-native-familie light "familie/ABC-123" 12

# Skidag opnemen met gesimuleerde rit over de Idalp in Ischgl
xcrun simctl location "$DEVICE" start --speed=8 --interval=2 46.9770,10.2930 46.9740,10.2960 46.9705,10.2990 46.9680,10.3010 46.9650,10.3040 || true
shot 6-native-skidag light "skidag/start" 25
xcrun simctl location "$DEVICE" clear || true

shot 7-native-vlucht light "gebied/7c2f2690d339/vlucht/1" 40
python3 - "$DEVICE" "$OUT/3d-log.txt" <<'PY' || true
import subprocess, sys
device, out = sys.argv[1], sys.argv[2]
try:
    r = subprocess.run(
        ["xcrun", "simctl", "spawn", device, "log", "show", "--last", "2m",
         "--predicate", 'subsystem == "nl.skikaart.app" AND category == "Run3D"', "--style", "compact"],
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=25,
    )
    lines = [ln for ln in r.stdout.splitlines() if "[3D]" in ln]
    with open(out, "w") as f:
        f.write("\n".join(lines[-40:]) + ("\n" if lines else ""))
except Exception:
    pass
PY
shot 8-native-bewaar light "gebied/5372192bd888/bewaar" 22
# Pistes en plek-icoontjes zonder geopend gebied (Idalpe + Ischgl), en de 3D-kaart van hetzelfde kaartbeeld
shot 9a-native-kaart light "kaart/46.981,10.305,13.5" 25
shot 9b-native-3dkaart light "kaart/46.981,10.305,13.5/3d" 40

# Donkere modus op alle kern-schermen + ingezoomde donkere kaart met berg-icoontjes
shot 10-native-dark-ischgl dark "gebied/7c2f2690d339" 18
shot 10b-native-dark-kaart dark "kaart/46.981,10.305,13.8" 22
shot 11-native-dark-piste dark "gebied/7c2f2690d339/piste/26" 18
shot 12-native-dark-route dark "gebied/7c2f2690d339/route/26-14" 22
shot 13-native-dark-familie dark "familie/ABC-123" 12
xcrun simctl ui "$DEVICE" appearance light || true

shot 14-native-zoek light "gebied/7c2f2690d339/zoek" 14

RUNNING=$(xcrun simctl spawn "$DEVICE" launchctl list 2>/dev/null || true)
if printf '%s\n' "$RUNNING" | grep -q "$BUNDLE"; then
  echo "Native app draait nog."
else
  echo "LET OP: native app draait niet meer"
fi
