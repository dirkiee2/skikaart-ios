#!/usr/bin/env bash
# Controleert een ondertekende distributie-.ipa vóór upload: App Group-entitlement en privacymanifest
# in zowel de app als de widget-extensie, plus appicoon, versie en buildnummer.
# Gebruik: scripts/inspect-signed-ipa.sh <pad/naar/Skikaart.ipa>
set -euo pipefail
IPA="$1"
GROUP="group.nl.skikaart.app"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
unzip -q "$IPA" -d "$WORK"
APP="$WORK/Payload/Skikaart.app"
WIDGET="$APP/PlugIns/SkikaartWidgetExtension.appex"
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/stdout}"

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Info.plist")
BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Info.plist")
{
  echo "### Ondertekende build $VERSION ($BUILD)"
  echo
  echo "| Bundel | App Group | Privacymanifest |"
  echo "|---|---|---|"
} >> "$SUMMARY"

WATCH="$APP/Watch/SkikaartWatch.app"
test -f "$WATCH/PrivacyInfo.xcprivacy"
test -s "$WATCH/Assets.car"
test "$(plutil -extract WKCompanionAppBundleIdentifier raw "$WATCH/Info.plist")" = nl.skikaart.app
test "$(plutil -extract CFBundleIdentifier raw "$WATCH/Info.plist")" = nl.skikaart.app.watchkitapp
test "$(plutil -extract CFBundleShortVersionString raw "$WATCH/Info.plist")" = "$VERSION"
test "$(plutil -extract CFBundleVersion raw "$WATCH/Info.plist")" = "$BUILD"
codesign --verify "$WATCH"
# Zonder deze twee kan de Watch geen training starten of met het scherm uit blijven meten.
if ! codesign -d --entitlements - --xml "$WATCH" 2>/dev/null | tr -d ' \n\t' | grep -q '<key>com.apple.developer.healthkit</key><true/>'; then
  echo "::error::SkikaartWatch.app mist entitlement com.apple.developer.healthkit"
  exit 1
fi
test "$(plutil -extract WKBackgroundModes.0 raw "$WATCH/Info.plist")" = workout-processing
echo "Toegang tot Apple Gezondheid en trainingsmodus aanwezig in SkikaartWatch.app."
echo "Ondertekende Watch-app $VERSION ($BUILD) en koppeling met iPhone aanwezig."

fail=0
# Het Icon Composer-pakket wordt door Xcode in de assetcatalogus gecompileerd.
icon=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconName" "$APP/Info.plist" 2>/dev/null || true)
if [ "$icon" != "AppIcon" ] || [ ! -s "$APP/Assets.car" ]; then
  echo "::error::Het primaire appicoon AppIcon of de gecompileerde assetcatalogus ontbreekt in de .ipa"
  fail=1
else
  echo "Primair appicoon $icon en assetcatalogus aangetroffen in de ondertekende app."
fi
for bundle in "$APP" "$WIDGET"; do
  name=$(basename "$bundle")
  if [ ! -d "$bundle" ]; then
    echo "::error::$name ontbreekt in de .ipa"
    fail=1
    continue
  fi
  ents=$(codesign -d --entitlements - --xml "$bundle" 2>/dev/null || codesign -d --entitlements :- "$bundle" 2>/dev/null || true)
  if printf '%s' "$ents" | grep -q "$GROUP"; then
    group="ja"
  else
    group="**nee**"
    fail=1
    echo "::error::$name mist entitlement $GROUP"
    echo "Gevonden entitlements voor $name:"
    printf '%s\n' "$ents"
  fi
  # Zonder dit recht mislukt elke vraag aan Apple Gezondheid. Alleen de app heeft het nodig.
  if [ "$bundle" = "$APP" ]; then
    if printf '%s' "$ents" | tr -d ' \n\t' | grep -q '<key>com.apple.developer.healthkit</key><true/>'; then
      echo "Toegang tot Apple Gezondheid aanwezig in $name."
    else
      fail=1
      echo "::error::$name mist entitlement com.apple.developer.healthkit"
    fi
  fi
  if [ -f "$bundle/PrivacyInfo.xcprivacy" ]; then manifest="ja"; else manifest="**nee**"; fail=1; echo "::error::$name mist PrivacyInfo.xcprivacy"; fi
  echo "| $name | $group | $manifest |" >> "$SUMMARY"
done

if [ "$fail" -ne 0 ]; then
  echo "Controle van de ondertekende build mislukt; er wordt niets geüpload."
  exit 1
fi
echo "Ondertekende build $VERSION ($BUILD): App Group en privacymanifesten in app en widget aanwezig."

# Inventariseer ook de in de distributie opgenomen SDK-manifesten.
python3 - "$APP" <<'PY'
from pathlib import Path
import plistlib, sys
app = Path(sys.argv[1])
for path in sorted(app.rglob('PrivacyInfo.xcprivacy')):
    manifest = plistlib.loads(path.read_bytes())
    print('Privacymanifest', path.relative_to(app), 'tracking', manifest.get('NSPrivacyTracking', 'onbekend'),
          'gegevenssoorten', len(manifest.get('NSPrivacyCollectedDataTypes') or []))
PY
