#!/usr/bin/env bash
# Installeert de app in een iPhone-simulator en maakt schermafdrukken van de belangrijkste schermen.
# Gebruik: scripts/simulator-screens.sh <pad/naar/Skikaart.app> <uitvoermap>
set -euo pipefail
APP="$1"
OUT="$2"
mkdir -p "$OUT"
BUNDLE=nl.skikaart.app

# Nieuwste iPhone die beschikbaar is (geen Plus/Pro Max: gewone schermgrootte).
DEVICE_INFO=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devs = [(rt, d) for rt, ds in json.load(sys.stdin)["devices"].items() if "iOS" in rt for d in ds]
pick = [(rt, d) for rt, d in devs if d["name"].startswith("iPhone") and "Plus" not in d["name"] and "Max" not in d["name"] and "SE" not in d["name"]]
rt, d = (pick or devs)[-1]
print(d["udid"] + "|" + d["name"] + "|" + rt)')
IFS='|' read -r DEVICE DEVICE_NAME DEVICE_RUNTIME <<< "$DEVICE_INFO"
echo "Simulator: $DEVICE ($DEVICE_NAME · $DEVICE_RUNTIME)"
{
  echo "Device: $DEVICE_NAME ($DEVICE)"
  echo "Runtime: $DEVICE_RUNTIME"
  xcodebuild -version 2>/dev/null || true
  xcrun --sdk iphonesimulator --show-sdk-version 2>/dev/null | sed 's/^/iOS Simulator SDK: /' || true
  xcrun --sdk iphoneos --show-sdk-version 2>/dev/null | sed 's/^/iOS Device SDK: /' || true
} > "$OUT/build-info.txt"

xcrun simctl boot "$DEVICE" || true
xcrun simctl bootstatus "$DEVICE" -b
xcrun simctl ui "$DEVICE" appearance light || true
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

# macOS heeft standaard geen GNU timeout; begrens simctl log show zodat een hangende logd nooit de build blokkeert.
log_show_to() {
  python3 - "$DEVICE" "$1" "$2" "$3" <<'PY' || true
import subprocess, sys
device, pattern, limit, out = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4]
try:
    r = subprocess.run(
        ["xcrun", "simctl", "spawn", device, "log", "show", "--last", "2m", "--predicate", 'process == "Skikaart"', "--style", "compact"],
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=25,
    )
    lines = r.stdout.splitlines()
    if pattern:
        lines = [ln for ln in lines if pattern.lower() in ln.lower()]
    with open(out, "w") as f:
        f.write("\n".join(lines[-limit:]) + ("\n" if lines else ""))
except Exception:
    pass
PY
}

# 3D-vlucht over piste 1 (via de ingebedde web-weergave).
screen 7b-vlucht "gebied/7c2f2690d339/vlucht/1" 50
log_show_to "[3D]" 40 "$OUT/3d-log.txt"

# Offline bewaren van Gerlos, daarna het gebied openen: het kaartje moet "Offline bewaard" tonen.
screen 8-bewaren "gebied/5372192bd888/bewaar" 90
screen 9-bewaard "gebied/5372192bd888" 20

# Donkere modus controleren op de kern-schermen (kaart blijft licht, UI + glas worden donker).
xcrun simctl ui "$DEVICE" appearance dark || true
screen 10-dark-ischgl "gebied/7c2f2690d339" 20
screen 11-dark-piste "gebied/7c2f2690d339/piste/26" 20
screen 12-dark-route "gebied/7c2f2690d339/route/26-14" 30
screen 13-dark-familie "familie/ABC-123" 15
xcrun simctl ui "$DEVICE" appearance light || true

# Globale zoekmodus in het paneel (Stap 3).
screen 14-zoek "gebied/7c2f2690d339/zoek" 20

# Loopt de app nog? (Een crash zie je hier en in de systeemlog.)
if xcrun simctl spawn "$DEVICE" launchctl list | grep -q "$BUNDLE"; then echo "App draait nog."; else echo "LET OP: app draait niet meer"; log_show_to "" 80 "$OUT/log.txt"; fi
