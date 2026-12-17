# Skikaart voor iPhone

Native SwiftUI-app van de Skikaart voor **iOS 26+** met echt Liquid Glass, MapLibre Native iOS, MapKit-routepreviews, Swift Charts-hoogteprofielen, Live Activities en widgets.
Pistes, liften en hoogteprofielen van ongeveer 4.000 skigebieden wereldwijd. Download een gebied vooraf om het offline te gebruiken.

Zie ook [het testplan per TestFlight-build](docs/testflight-winter.md).

De web-app staat op https://ski-app.skikaart.workers.dev; deze app gebruikt dezelfde gegevens en dezelfde gedeelde TypeScript-rekencode (map `shared/`, gebundeld naar `SkiCore.js` voor Apple JavaScriptCore).

## Wat de app kan

- **Kaart**: winterkaart met reliëf, pistes (in hun kleur), liften en POI-icoontjes (hutten, restaurants, uitzichtpunten, parkeren, skiverhuur, EHBO) van ±4.000 skigebieden wereldwijd, inclusief buurgebieden binnen 15 km en donkere/lichte modus.
- **Zoeken & filteren**: zoeken naar skigebieden, pistes (op nummer of naam), liften en plekken, inclusief kleurfilter en favorieten.
- **Piste- en liftdetails**: lengte, hoogteverschil, steilste stuk, interactief hoogteprofiel (Swift Charts) en 3D-vlucht over de piste.
- **Routeplanner**: route over pistes en liften met moeilijkheidsvoorkeur. Openingstijden en actuele afsluitingen worden niet gecontroleerd.
- **Offline bewaren**: kaart, reliëf, pistes, plekken en hoogtetegels van een heel gebied opslaan voor gebruik zonder bereik.
- **Mijn skidag**: GPS-opname (ook op de achtergrond) met live statistieken, Live Activity op het toegangsscherm en Dynamic Island, plus per opgenomen dag een volledig dagoverzicht met kaartpreview, statistieken, gereden pistes/liften en chronologische tijdlijn.
- **Familiegroep**: zelfde groep als in de web-app, met elkaars locatie op de kaart, ontmoetingspunt en dagplanning.
- **Delen**: huidige locatie, ontmoetingspunt, pistes, liften en plekken delen via WhatsApp of Berichten.

## TestFlight uitbrengen via GitHub Actions

De app wordt rechtstreeks vanuit GitHub Actions gebouwd, ondertekend en geüpload naar **TestFlight** (zonder lokale Mac):

1. Zorg dat de vier GitHub-geheimen staan ingesteld onder *Settings › Secrets and variables › Actions*:
   - `ASC_KEY_ID` (App Store Connect API Key ID)
   - `ASC_ISSUER_ID` (App Store Connect Issuer ID)
   - `ASC_KEY_P8` (volledige inhoud van `AuthKey_<ID>.p8`)
   - `APPLE_TEAM_ID` (10-tekens Apple Developer Team ID)
2. Start **Actions › Native SwiftUI naar TestFlight › Run workflow** (`.github/workflows/native-testflight.yml`).
3. Laat voor een nieuwe upload beide opties op de standaardwaarde staan. Reken na het bouwen op enkele minuten verwerking door Apple.

Kies voor controle van een eerdere upload in dezelfde workflow **Alleen de laatste TestFlight-builds controleren**. De samenvatting toont de laatste zes builds. Bij `IN_BETA_TESTING` en een gekoppelde interne groep kan die groep de build testen. Externe tests vereisen een aparte stap bij Apple.

Om de Nederlandse teststappen in TestFlight te plaatsen, vul je alleen het buildnummer in bij **Vul alleen lege Nederlandse testinstructies in**. De workflow leest de genummerde regels bij de juiste versie uit [het testplan](docs/testflight-winter.md). Bestaande instructies blijven behouden. De controle en de instructies starten geen upload. Iedere workflowrun telt wel mee voor het volgende buildnummer.

## CI & lokaal ontwikkelen

Elke push naar `main` of pull request draait `.github/workflows/ios.yml`:
- **SkiCore & controles**: `npm ci`, `npm run build:core`, `npm run typecheck`, `npm test` (Vitest gouden tests) en `npm run lint:glass` (Liquid Glass-linter voor iOS 26).
- **SwiftUI-app testen & schermafdrukken**: genereert het Xcode-project met XcodeGen uit `apple/project.yml`, draait alle Swift-tests (`SkiCoreTests`, `TrackStatsTests`, `NewFeaturesTests`), maakt simulator-schermafdrukken (licht & donker) en draait de interactieve XCUITests (`SkikaartUITests`).
- Daarnaast kunnen de XCUITests los gestart worden in lichte of donkere modus via `.github/workflows/native-ui-tests.yml`.

### Lokaal uitvoeren

```bash
npm ci
npm run build:core   # bundelt shared/ + apple/core/entry.ts -> apple/Skikaart/Resources/SkiCore.js
npm run typecheck    # TypeScript-controle van shared/ en apple/core/
npm test             # Vitest gouden tests voor SkiCore
npm run lint:glass   # Liquid Glass-linter (0 errors, 0 warnings)
```

Alle Apple-builds op GitHub Actions gebruiken de runner `xcode-27`. De minimale systeemversies blijven iOS 26 en watchOS 26.

Op macOS met Xcode 27 en XcodeGen:
```bash
cd apple && xcodegen generate && open Skikaart.xcodeproj
```

De gedeelde rekencode in `shared/` komt uit de web-app (`node scripts/sync-shared.mjs <pad-naar-Ski-app>`); pas die daar aan en sync opnieuw.

## Bronnen

Kaartgegevens © OpenStreetMap-bijdragers (ODbL), pistes en liften via OpenSkiMap.org,
ondergrond van OpenFreeMap, hoogtes uit de Terrarium-hoogtetegels (AWS Open Data).
