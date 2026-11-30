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
xcrun simctl install "$DEVICE" "$APP"
# Toestemmingen pas na de installatie geven (anders vraagt iOS er alsnog om).
xcrun simctl privacy "$DEVICE" grant location-always "$BUNDLE" || xcrun simctl privacy "$DEVICE" grant location "$BUNDLE" || true
xcrun simctl privacy "$DEVICE" grant notifications "$BUNDLE" 2>/dev/null || true

shot() {
  sleep "$2"
  xcrun simctl io "$DEVICE" screenshot "$OUT/$1.png"
  echo "Schermafdruk: $1"
}

# Elk scherm: de app opnieuw starten met een startlink (een gewone link geeft een iOS-vraag "Openen?").
screen() {
  local name="$1" start="$2" wait="$3"
  if [ -n "$start" ]; then
    xcrun simctl launch --terminate-running-process "$DEVICE" "$BUNDLE" -skikaartStart "$start"
  else
    xcrun simctl launch --terminate-running-process "$DEVICE" "$BUNDLE" -skikaartStart ""
  fi
  shot "$name" "$wait"
}

screen 1-start "" 25
screen 2-ischgl "gebied/7c2f2690d339" 25
screen 3-piste "gebied/7c2f2690d339/piste/26" 25
screen 4-route "gebied/7c2f2690d339/route/26-14" 35
screen 5-familie "familie/ABC-123" 15
screen 6-mayrhofen "gebied/0e7ba1fd10a2" 25
# Skidag opnemen terwijl de simulator een rit over de Idalp in Ischgl afspeelt.
xcrun simctl location "$DEVICE" start --speed=8 --interval=2 46.9770,10.2930 46.9740,10.2960 46.9705,10.2990 46.9680,10.3010 46.9650,10.3040 || true
screen 7-skidag "skidag/start" 70
xcrun simctl location "$DEVICE" clear || true

# 3D-vlucht over piste 1 (via de ingebedde web-weergave).
screen 7b-vlucht "gebied/7c2f2690d339/vlucht/1" 50
xcrun simctl spawn "$DEVICE" log show --last 2m --predicate 'process == "Skikaart"' --style compact 2>/dev/null | grep -i "\[3D\]" | tail -n 40 > "$OUT/3d-log.txt" || true

# Offline bewaren van Gerlos, daarna het gebied openen: het kaartje moet "Offline bewaard" tonen.
screen 8-bewaren "gebied/5372192bd888/bewaar" 90
screen 9-bewaard "gebied/5372192bd888" 20

# Loopt de app nog? (Een crash zie je hier en in de systeemlog.)
if xcrun simctl spawn "$DEVICE" launchctl list | grep -q "$BUNDLE"; then echo "App draait nog."; else echo "LET OP: app draait niet meer"; xcrun simctl spawn "$DEVICE" log show --last 2m --predicate 'process == "Skikaart"' --style compact | tail -n 80 > "$OUT/log.txt" || true; fi
