# Skikaart voor iPhone

Native iPhone-app van de Skikaart, gebouwd met React Native (Expo) en MapLibre.
Pistes, liften en hoogteprofielen van ±4.000 skigebieden, ook offline voor eerder geopende gebieden.

De web-app staat op https://ski-app.dirkduijvenbode.workers.dev; deze app gebruikt dezelfde
gegevens en dezelfde rekencode (map `shared/`).

## Wat de app kan

- Winterkaart met reliëf, pistes (in hun kleur) en liften van ±4.000 skigebieden wereldwijd.
- Zoeken naar skigebieden, en binnen een gebied naar pistes (op nummer of naam), liften en plekken
  (hutten, restaurants, uitzichtpunten).
- Per piste: lengte, hoogteverschil, steilste stuk en een hoogteprofiel waar je overheen kunt schuiven.
- Routeplanner over pistes en liften, met voorkeur (snelste, tot rood, liever blauw, alleen blauw).
- Familiegroep (zelfde groep als in de web-app): elkaar op de kaart, ontmoetingspunt, dagplanning.
- Waar ben ik?, ontmoetingspunt en plekken delen via WhatsApp of Berichten.
- Eerder geopende gebieden en hoogtegegevens blijven op je telefoon: ook zonder bereik op de berg.

Nog niet in deze versie: meldingen van de familie (daarvoor eist Apple een betaald
ontwikkelaarsaccount), 3D-terrein en de vlucht over de piste (de kaartbibliotheek voor iOS
tekent nog geen 3D-terrein), en vooraf de hele kaart offline bewaren.

## Installeren op je iPhone (Windows, zonder Mac en zonder betaald Apple-account)

1. **Download de app:** ga naar het tabblad **Actions** van deze repo, open de bovenste groene
   run "iOS-app bouwen" en download onderaan **Skikaart-ipa** (een zip met `Skikaart.ipa`).
   Pak de zip uit.
2. **Installeer op Windows:**
   - **iTunes** en **iCloud** van de website van Apple (niet uit de Microsoft Store);
   - **Sideloadly** van sideloadly.io.
3. **Sluit je iPhone met een kabel aan** en tik op de iPhone op "Vertrouw deze computer".
4. **Open Sideloadly**, sleep `Skikaart.ipa` erin, vul je Apple ID in en klik op **Start**.
   Sideloadly ondertekent de app met je eigen (gratis) Apple ID.
5. **Op de iPhone:**
   - Instellingen › Privacy en beveiliging › **Ontwikkelaarsmodus** aan (de iPhone herstart);
   - Instellingen › Algemeen › VPN en apparaatbeheer › tik op je Apple ID › **Vertrouw**.
6. Open de **Skikaart**.

Met een gratis Apple ID werkt de app 7 dagen. Daarna herhaal je stap 4 met hetzelfde bestand.
Je kunt zo maximaal 3 eigen apps tegelijk op je telefoon hebben.

## Zelf bouwen

Elke push naar `main` bouwt de app op een Mac van GitHub (`.github/workflows/ios.yml`) en
maakt ook schermafdrukken in de iPhone-simulator (artifact **Schermafdrukken**).

Lokaal: `npm ci`, `npx tsc --noEmit`. De code in `shared/` komt uit de web-app
(`node scripts/sync-shared.mjs <pad-naar-Ski-app>`); pas die daar aan.

## Bronnen

Kaartgegevens © OpenStreetMap-bijdragers (ODbL), pistes en liften via OpenSkiMap.org,
ondergrond van OpenFreeMap, hoogtes uit de Terrarium-hoogtetegels (AWS Open Data).
