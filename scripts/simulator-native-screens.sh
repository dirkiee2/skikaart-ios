#!/usr/bin/env bash
# Installeert de native SwiftUI-app in een iPhone-simulator en maakt licht- & donkermodus schermafdrukken
# van alle kern-schermen (start met tabbalk, gebied + weer, piste + profiel, route, familie, skidag, lagen, bewaard, zoeken, donker).
# Gebruik: scripts/simulator-native-screens.sh <pad/naar/Skikaart.app> <uitvoermap>
# Optioneel: SIM_DEVICE_NAME="iPhone 18 Pro Max" kiest exact dat toestel (stopt als het ontbreekt);
#            EXPECT_SIZE=1320x2868 controleert elke afdruk op die maat en verwijdert het alfakanaal (App Store).
set -euo pipefail
APP="$1"
OUT="$2"
mkdir -p "$OUT"
BUNDLE=nl.skikaart.app

DEVICE_INFO=$(xcrun simctl list devices available -j | SIM_DEVICE_NAME="${SIM_DEVICE_NAME:-}" python3 -c '
import json, os, re, sys
devs = [(rt, d) for rt, ds in json.load(sys.stdin)["devices"].items() if "iOS" in rt for d in ds]
want = os.environ.get("SIM_DEVICE_NAME", "")
if want:
    pick = [(rt, d) for rt, d in devs if d["name"] == want]
    if not pick:
        sys.exit("Simulator \"%s\" niet gevonden. Beschikbaar: %s" % (want, ", ".join(sorted({d["name"] for _, d in devs}))))
else:
    # Een gewone iPhone met nummer, geen opvouwbaar, mini- of extra groot model.
    pick = [(rt, d) for rt, d in devs if re.fullmatch(r"iPhone \d+( Pro)?", d["name"])]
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
  if [ "${ZILLERTAL:-}" = true ]; then
    xcrun simctl launch "$DEVICE" "$BUNDLE" -AppleLocale nl_NL -AppleLanguages '(nl)' -skikaartStart "$start"
  elif [ -n "$start" ]; then
    xcrun simctl launch "$DEVICE" "$BUNDLE" -skikaartStart "$start"
  else
    xcrun simctl launch "$DEVICE" "$BUNDLE" -skikaartStart ""
  fi
  sleep "$wait"
  xcrun simctl io "$DEVICE" screenshot "$OUT/$name.png"
  if [ -n "${EXPECT_SIZE:-}" ]; then
    python3 "$(dirname "$0")/png-store-ready.py" "$OUT/$name.png" "$EXPECT_SIZE"
  fi
  echo "Schermafdruk: $name ($mode)"
}

# Losse App Store-reeks. Gebruik voor alle afdrukken dezelfde skiregio en een gesimuleerde positie.
if [ "${ZILLERTAL:-}" = true ]; then
  AREA="gebied/bbbfaa27816f"
  xcrun simctl location "$DEVICE" set 47.2281,12.1443
  shot 00-start light "" 12
  shot 01-gebied light "$AREA" 22
  shot 02-pistekiezer light "$AREA/pistekiezer/85" 22
  shot 03-piste light "$AREA/piste/85" 24
  shot 04-route light "$AREA/route/52-85" 30
  shot 05-kaart light "kaart/47.237,12.124,13.7" 24
  shot 06-weer light "$AREA/weer" 20
  shot 07-donker dark "kaart/47.24,12.12,13.6" 26
  shot 08-3d light "kaart/47.24,12.12,13.6/3d" 42
  shot 09-familie light "familie" 12
  xcrun simctl location "$DEVICE" start --speed=8 --interval=2 47.22713,12.14392 47.22727,12.14396 47.22907,12.1448 47.2303,12.1452
  shot 10-skidag light "skidag/start" 23
  xcrun simctl location "$DEVICE" clear || true
  exit 0
fi

shot 1-native-start-tabs light "" 15
shot 2-native-ischgl light "gebied/7c2f2690d339" 18
shot 2b-native-weer light "gebied/7c2f2690d339/weer" 18
shot 3-native-piste light "gebied/7c2f2690d339/piste/26" 22
shot 3b-native-pistekiezer light "gebied/7c2f2690d339/pistekiezer/26" 22
shot 4-native-route light "gebied/7c2f2690d339/route/26-14" 26
shot 5-native-familie light "familie/ABC-123" 12

# Skidag opnemen met gesimuleerde rit over de Idalp in Ischgl
xcrun simctl location "$DEVICE" start --speed=8 --interval=2 46.9770,10.2930 46.9740,10.2960 46.9705,10.2990 46.9680,10.3010 46.9650,10.3040 || true
shot 6-native-skidag light "skidag/start" 25
xcrun simctl location "$DEVICE" clear || true

shot 7-native-lagen light "lagen" 12
shot 8-native-bewaard light "bewaard" 12
shot 9a-native-kaart light "kaart/46.981,10.305,13.5" 25
shot 9b-native-3dkaart light "kaart/46.981,10.305,13.5/3d" 40

# Donkere modus op kern-schermen + ingezoomde donkere kaart met tabbalk en berg-icoontjes
shot 10-native-dark-ischgl dark "gebied/7c2f2690d339" 18
shot 10b-native-dark-kaart dark "kaart/46.981,10.305,13.8" 22
shot 11-native-dark-piste dark "gebied/7c2f2690d339/piste/26" 18
shot 11b-native-dark-pistekiezer dark "gebied/7c2f2690d339/pistekiezer/26" 18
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
