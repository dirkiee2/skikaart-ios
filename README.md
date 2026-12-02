# Skikaart voor iPhone

Native iPhone-app van de Skikaart, gebouwd met React Native (Expo) en MapLibre.
Pistes, liften en hoogteprofielen van ±4.000 skigebieden, ook offline voor eerder geopende gebieden.

De web-app staat op https://ski-app.skikaart.workers.dev; deze app gebruikt dezelfde
gegevens en dezelfde rekencode (map `shared/`).

## Wat de app kan

- Winterkaart met reliëf, pistes (in hun kleur) en liften van ±4.000 skigebieden wereldwijd;
  buurgebieden binnen 15 km staan mee op de kaart.
- Zoeken naar skigebieden, en binnen een gebied naar pistes (op nummer of naam), liften en plekken
  (hutten, restaurants, uitzichtpunten). Kleurfilter licht pistes van één kleur op.
- Per piste: lengte, hoogteverschil, steilste stuk, een hoogteprofiel om overheen te schuiven,
  en 3D met een vlucht over de piste (met internet).
- Routeplanner over pistes en liften, met voorkeur (snelste, tot rood, liever blauw, alleen blauw);
  de laatste keuze blijft bewaard.
- **Bewaar voor offline**: kaart, reliëf, pistes, plekken en hoogtes van een heel gebied.
- **Mijn skidag**: opnemen met GPS, ook met de telefoon in je zak (locatie op "Altijd"):
  afdalingen, kilometers, hoogtemeters, topsnelheid en gereden pistes, per dag bewaard.
- Familiegroep (zelfde groep als in de web-app): elkaar op de kaart, ontmoetingspunt, dagplanning.
  Tijdens het opnemen van je skidag gaat je plek ook op de achtergrond naar de familie en krijg
  je een melding bij nieuws in de groep.
- Waar ben ik?, ontmoetingspunt en plekken delen via WhatsApp of Berichten.

## Installeren op je iPhone via TestFlight (officieel, zonder Mac)

Met een betaald **Apple Developer Program**-account (€99/jaar) en een gratis **Expo**-account
(`expo.dev`, 15 gratis iOS-builds per maand) staat de app zonder kabel, zonder Ontwikkelaarsmodus
en zonder 7-dagen-verloop via Apple's officiële **TestFlight**-app op je iPhone (en bij je familie).

### Eenmalige voorbereiding
1. **Apple Developer Program:** meld je aan via de Apple Developer-app op je iPhone (als *Individual*,
   goedkeuring duurt meestal 24–48 uur).
2. **Expo-account:** maak een gratis account aan op https://expo.dev.
3. **TestFlight-app:** installeer **TestFlight** uit de App Store op je iPhone.
4. **Oude sideload opruimen (indien van toepassing):** verwijder een eerder via Sideloadly
   geïnstalleerde Skikaart-app van je iPhone.

### Eerste keer bouwen en uploaden (vanaf Windows)
1. Open een terminal in deze map (zorg dat Node.js 22 geïnstalleerd is) en voer uit:
   ```bash
   npx testflight
   ```
2. Log in bij Expo en daarna eenmalig officieel bij Apple (met 2FA). De wizard regelt automatisch
   je certificaten, provisioning profile, app-record in App Store Connect, bouwt de `.ipa` in de
   cloud en uploadt die naar **TestFlight**.
   - *Meldt Apple dat `nl.skikaart.app` niet beschikbaar is (bijv. door een eerder geblokkeerd
     account)?* Kies in de prompt of in `app.json` een andere `bundleIdentifier`, bijvoorbeeld
     `nl.skikaart.ios`.
3. Na ±5–10 minuten verwerkingstijd verschijnt **Skikaart** in de **TestFlight**-app op je iPhone.
   Tik op **Installeren** — elke build blijft **90 dagen** geldig.

### Familie uitnodigen
- **Snelst (zonder App Store-keuring, tot 100 personen):** voeg familieleden toe in
  [App Store Connect](https://appstoreconnect.apple.com) onder *Gebruikers en toegang*, maak onder
  *TestFlight › Intern testen* een groep aan (met automatische distributie) en voeg ze toe.
- **Zonder App Store Connect-account (tot 10.000 personen):** maak een groep onder
  *TestFlight › Extern testen* en dien de eerste build van een versienummer eenmalig in voor de
  korte Beta App Review (~1 dag).

### Optioneel: vervolgupdates met 1 klik vanuit GitHub Actions
Na de eerste keer `npx testflight` kun je updates ook direct vanuit GitHub bouwen:
1. Zoek in App Store Connect onder *Mijn apps › Skikaart › App-informatie* je **Apple ID** (alleen
   cijfers) op en zet die in `eas.json` onder `submit.production.ios.ascAppId`. Commit en push
   samen met de door `npx testflight` toegevoegde `projectId` in `app.json`.
2. Maak op https://expo.dev/settings/access-tokens een token aan en sla die in GitHub op als
   secret `EXPO_TOKEN` (*Settings › Secrets and variables › Actions*).
3. Start daarna op elk moment **Actions › TestFlight uitbrengen › Run workflow**.

---

## Verouderd: installeren met Sideloadly (niet meer aanbevolen)

> **Waarschuwing:** sinds najaar 2026 blokkeert Apple regelmatig accounts die met Sideloadly
> ondertekenen. **Gebruik je eigen hoofd-Apple-account hier absoluut nooit voor.**

De GitHub Actions-workflow (`.github/workflows/ios.yml`) bouwt bij elke push nog wel een
ongetekende `Skikaart.ipa` (plus automatische simulator-schermafdrukken in artifact
**Schermafdrukken**). Gebruik die `.ipa` bij voorkeur niet met Sideloadly maar gebruik de
officiële TestFlight-route hierboven.

## Native SwiftUI-app (iOS 26+ Liquid Glass)

In [`apple/`](apple/) staat de volledige native SwiftUI-herschrijving voor **iOS 26.0+** (met echt Liquid Glass,
MapLibre Native iOS via SPM, Swift Charts-hoogteprofielen, `SkiCore` in Apple JavaScriptCore en ondersteuning voor
lichte én donkere modus).

- Elke push/PR draait automatisch de `native`-job in `.github/workflows/ios.yml` (Swift Testing gouden tests +
  `TrackStatsTests`, Release-simulatorbuild en schermafdrukken in artifact **Schermafdrukken-native**) én de
  Liquid Glass-linter (`python3 docs/liquid-glass/scripts/check_glass.py apple --target 26.0 --strict`).
- Zodra het betaalde Apple Developer-account actief is, kun je de native app met 1 klik naar TestFlight sturen via
  **Actions › Native SwiftUI naar TestFlight › Run workflow** (`.github/workflows/native-testflight.yml`).
  Voeg daarvoor eenmalig de vier GitHub-geheimen toe (*Settings › Secrets and variables › Actions*):
  `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (inhoud van het `.p8`-bestand) en `APPLE_TEAM_ID`.

## Zelf bouwen

Elke push naar `main` of PR draait typecheck, tests, `expo-doctor`, de Liquid Glass-linter en maakt schermafdrukken in
de iPhone-simulator (`.github/workflows/ios.yml`, artifacts **Schermafdrukken** en **Schermafdrukken-native**).

Lokaal: `npm ci`, `npm run build:core`, `npx tsc --noEmit`, `npm test`. De code in `shared/` komt uit de web-app
(`node scripts/sync-shared.mjs <pad-naar-Ski-app>`); pas die daar aan.

## Bronnen

Kaartgegevens © OpenStreetMap-bijdragers (ODbL), pistes en liften via OpenSkiMap.org,
ondergrond van OpenFreeMap, hoogtes uit de Terrarium-hoogtetegels (AWS Open Data).
