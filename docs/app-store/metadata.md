# App Store-metadata Skikaart 2.23.1

Zie de [gegevensinventaris](gegevensinventaris.md) en het [privacybeleid](privacybeleid.md).
Controleer de contactgegevens, privacyverklaring en leeftijdsclassificatie vóór indiening in App Store Connect.

## App-informatie

| Veld | Waarde |
|---|---|
| Naam | Skikaart NL |
| Ondertitel | Pistekaart, route & skidag |
| Primaire categorie | Navigatie |
| Secundaire categorie | Sport |
| Privacybeleid-URL | https://ski-app.skikaart.workers.dev/privacy |
| Support-URL | https://ski-app.skikaart.workers.dev/support |
| Copyright | 2026 Dirk van Duijvenbode |
| Prijs | Gratis |
| Winkels | Nederland en België |

### Promotietekst

```
Bewaar je dalstation als terugpunt, plan de route naar de lunch en bekijk na afloop je afdalingen. Ook op je Apple Watch.
```

### Beschrijving

```
Vind je volgende afdaling, plan een route naar de lunch en bekijk na afloop je skidag. Skikaart toont pistes, liften en hutten in ongeveer 4.000 skigebieden wereldwijd.

ZOEKEN EN BEKIJKEN
• Zoek een skigebied, piste (op nummer of naam), lift of hut.
• Bekijk per piste de lengte, het hoogteverschil, het steilste stuk en een hoogteprofiel, of vlieg er in 3D overheen.
• Bekijk het bergweer op de top en in het dal.
• Vraag de berg welke rode pistes er zijn. Je iPhone zoekt het voor je op.

ROUTE PLANNEN
• Plan een route over pistes en liften, met je voorkeur voor moeilijkheid.
• Bewaar per gebied je eigen terugpunt, bijvoorbeeld het dalstation bij je parkeerplaats.
• Kies bijvoorbeeld Alleen blauw. Controleer actuele openingstijden en afsluitingen op de borden in het gebied.

OFFLINE OP DE BERG
• Download de kaart, pistes, liften en hoogtes vooraf op wifi. Bij grote gebieden kan de lijst met plekken beperkt zijn. Voor actuele groepsposities, nieuw weer en de 3D-kaart heb je internet nodig.

HULP OP DE BERG
• Tik op SOS voor je recente GPS-meting en de noodnummers voor de EU en de Oostenrijkse bergredding. De app alarmeert niemand automatisch. Een oproep vereist verbinding.
• GPS en routes zijn schattingen. Volg de aanwijzingen op de piste.

MIJN SKIDAG
• Neem je skidag op met GPS, ook als je telefoon in je zak zit.
• Bekijk je cijfers op je toegangsscherm en op ondersteunde iPhones in het Dynamic Island.
• Na een onderbreking kun je zelf kiezen of je de opname hervat.
• Na afloop een dagoverzicht met kaart, gereden pistes en liften, en een tijdlijn.
• Deel een afbeelding met je dagcijfers, zonder je GPS-spoor of locatie.
• Importeer eerdere dagen uit Garmin Connect (.fit of .zip), Slopes (.slopes) of een GPX-bestand.

APPLE WATCH
• Bekijk afstand, hoogtemeters en afdalingen op je pols. Je gekoppelde iPhone neemt het GPS-spoor op.
• Start met Skikaart open op de iPhone en stop vanaf je Watch. Bekijk snelheid, hoogte en de richting naar je afspraak. Geef aan of je komt of stuur een snelbericht. Hiervoor heb je watchOS 26 of hoger nodig.

FAMILIEGROEP
• Maak een besloten groep en nodig je familie uit met een QR-code of groepscode.
• Deel je positie één keer of zet live delen aan tijdens je opname. Live delen staat standaard uit.
• Spreek een ontmoetingspunt af, laat weten dat je eraan komt en maak samen een dagplanning.
• Bekijk afstanden en plan naar iemands laatst gemeten positie. Bij een afspraak zie je met een berekende route je geschatte aankomsttijd.
• Kies per afspraak of je een melding wilt als een deelnemer een recente positie binnen 200 meter deelt. Hiervoor zijn bereik en een geopende app of lopende opname nodig.
• Stuur een snelbericht zonder je locatie te delen. De beheerder kan uitnodigingscodes vernieuwen.
• Meld ongewenst gedrag of blokkeer een lid. Na verversen zien jullie elkaars bijdragen en gedeelde locaties niet meer. Een blokkade geldt voor het huidige lidmaatschap.
• Verlaat je de groep, dan wist de server je naam, positie en gedeelde inhoud. De server bewaart tijdelijk je lid-ID, de hash van je toegangstoken en het tijdstip om je vertrek te kunnen bevestigen.

Je hebt geen account nodig. Skikaart bevat geen advertenties en volgt je niet voor reclamedoeleinden.

Kaartgegevens © OpenStreetMap-bijdragers, pistes en liften via OpenSkiMap, ondergrond via OpenFreeMap.
```

### Trefwoorden

```
ski,wintersport,skigebied,lift,snowboard,offline,hut,gps,familie,bergen,hoogteprofiel,afdaling
```

## Privacylabels (App-privacy)

Komt overeen met `PrivacyInfo.xcprivacy` en de inventaris. **Gegevens gebruikt om je te volgen:** geen.

| Categorie | Gekoppeld aan de gebruiker | Tracking | Doel |
|---|---|---|---|
| Locatie › Precieze locatie | ja | nee | App-functionaliteit |
| Contactgegevens › Naam | ja | nee | App-functionaliteit |
| Identificatoren › Gebruikers-ID | ja | nee | App-functionaliteit |
| Gebruikersinhoud › Overige gebruikersinhoud | ja | nee | App-functionaliteit |
| Gebruikersinhoud › E-mails of tekstberichten | ja | nee | App-functionaliteit |
| Contactgegevens › E-mailadres | ja | nee | App-functionaliteit |
| Gebruikersinhoud › Klantenservice | ja | nee | App-functionaliteit |
| Diagnostiek › Andere diagnostische gegevens | ja | nee | App-functionaliteit |

Controleer voor de definitieve verklaring ook de verwerking van supportmail, meldingen en eventuele serverlogs. Skidagen, GPS-sporen, favorieten, offline kaarten en *Vraag de berg* blijven op het toestel.
Kaartdiensten zien het IP-adres en het opgevraagde kaartgebied. Zie de inventaris onder Diensten van derden. Vergelijk de labels vóór het invullen met het Xcode-privacyrapport van de releasebuild.

## Leeftijdsclassificatie

- Geweld, seksuele inhoud, grof taalgebruik, drugs, gokken, horror, medische informatie: **Geen**.
- Onbeperkte webtoegang: **Nee**. De app biedt geen vrije browser.
- Berichten en locatie delen **ja**. Brede verspreiding van gebruikersinhoud volgens de leeftijdsvraag **nee**. De familiegroep is besloten en alleen te openen met een QR-code of groepscode. Leden zien
  elkaars naam, ontmoetingspunt, planningsitems en korte berichten bij een gedeelde plek (maximaal 160 tekens). Er is geen openbare inhoud.
- **Richtlijn 1.2 (besloten):** de server filtert nieuwe teksten met een woordenlijst. Elk lid kan een ander lid blokkeren of melden (e-mail aan support met groepscode en lid) en de beheerder kan een lid uit de groep verwijderen.
  Verwijderen wist ook alle bijdragen van dat lid. Een lid veeg je in *Familie › Wie is waar* naar links, of je houdt het lang ingedrukt.
  Support beoordeelt meldingen binnen 24 uur. Vermeld dit in de reviewnotities.

## Content Rights

Ja, de app toont inhoud van derden. De rechten en vereiste bronvermeldingen:

| Bron | Licentie | Bronvermelding in de app |
|---|---|---|
| OpenStreetMap (pistes, liften, plekken) | ODbL 1.0 | "Kaartgegevens © OpenStreetMap-bijdragers" (welkomstscherm, Bewaard › Over de Skikaart) |
| OpenSkiMap (verwerking van OSM-skidata) | ODbL (afgeleid van OSM) | "pistes en liften via OpenSkiMap" |
| OpenFreeMap (vectortegels) | OSM-data (ODbL), gratis te gebruiken met bronvermelding | "ondergrond via OpenFreeMap" |
| Terrarium-hoogtetegels (AWS Open Data) | open data, bronvermelding gevraagd | "hoogtes uit de Terrarium-hoogtetegels (AWS Open Data)" in Bewaard › Over de Skikaart |
| Open-Meteo (weer) | CC BY 4.0 | "Weer- en sneeuwgegevens via Open-Meteo" onder de weerkaart (`WeatherCardView`) |

Dit is ook van toepassing op de schermafbeeldingen, omdat daar kaartinhoud op staat.

## Reviewnotities (Engels)

```
Skikaart is a ski map app. The Dutch button names are in quotes. No account is needed.

LOCATION DURING RECORDING
The app requests When In Use location access. Starting a ski day creates a background activity session to keep recording with the screen locked. Stop recording in Skidag. Location sharing with the family is optional and separate.

MEETINGS
In Familie, tap "Afstanden bijwerken" to request a one-time position. This does not enable sharing. For today’s meeting, "Route hierheen" shows an ETA after planning a valid route. "Meld binnen 200 m" optionally requests notification permission for local alerts about attending members with recently shared positions.

APPLE WATCH
The optional watchOS 26 companion displays figures recorded on the paired iPhone. First grant location permission on the iPhone. Open Skikaart on the iPhone and the Watch. Tap "Start skidag" on the Watch and confirm. The iPhone records the activity. Tap "Stop" on the Watch to end it. For the meeting made in step 4, tap "Ververs" on the Watch and scroll to "Ik kom eraan".

MAP AND SAFETY
Tap SOS on the map to inspect the numbers and the GPS readout. Do not call emergency services for testing. Opening this screen does not initiate a call or transmit a location. A fix expires after 30 seconds. In Zillertal Arena open a lift, tap "Bewaar als terugpunt", confirm and return to the area. Tap "Terug" to plan a route. Choose a starting point manually when testing away from the slopes.

HOW TO TEST
1. Map: tab "Zoeken" (Search), search "Zillertal Arena", open the ski area and tap a slope to see its elevation profile.
2. Ski day: tab "Skidag" > "Start skidag". Recording also works outside a ski area (walking is enough). Lock the phone to see the Live Activity. Stop to see the day summary.
3. Import: tab "Skidag" > "Importeer" accepts a GPS activity in FIT (also in ZIP), GPX or Slopes format. The app reads the track locally. No Garmin credentials are required.
4. Open "Familie", enter a fictional name (e.g. Alex) and tap "Nieuwe groep maken". This creates a private test group without an account or a pre-existing code.
   - To try a meeting point, search for "Zillertal Arena", open "Plekken", choose Filzsteinalm, tap "Ontmoetingspunt", choose a later time today and tap "Zet voor de familie". Return to "Familie" to view the meeting point.
   - Optional second device: tap "Toon QR-code" on the first phone. Scan the code on the second phone with Skikaart installed. Enter a different fictional name and tap "Doe mee".
   - Location sharing is OFF by default: "Deel mijn locatie met de familie" (Share my location) in the same screen.
   - "Groep verlaten" (Leave group) deletes the member's name, position, meeting points, plan items and messages from the server. A temporary record of the member ID, token hash and departure time allows the server to confirm repeated deletion requests. It is purged during the next cleanup after 30 days or when the group is deleted.
   - Swipe left on a member to report ("Meld", e-mail reviewed within 24 hours), block ("Blokkeer") or remove (admin only, invitation rotates). Blocking hides both memberships' contributions from each other after refresh. Undo under "Geblokkeerde leden". The server filters new text for abusive words and threats.
   - "Stuur snelbericht" shares a preset status for 30 minutes without sharing location. "Ik kom eraan" confirms attendance for the current meeting only.
   To share once, open an area, tap "Waar ben ik?" and then tap "Deel één keer met familie".
5. "Vraag de berg" (Ask the mountain) in "Zoeken" runs on-device with Apple Foundation Models on Apple Intelligence devices, and falls back to on-device keyword search on other devices.

PRIVACY
Privacy policy and support: tab "Bewaard" (Saved) > "Over de Skikaart" (About). No tracking, no ads, no analytics.
```

Controleer vóór indienen de stappen 1–5 op de definitieve TestFlight-build. Gebruik voor stap 5 ook een toestel zonder Apple Intelligence (`MountainLocalPlanner`).

## Nieuw in deze versie

```
Elke ochtend begint je skidag weer bij nul, ook als je de app 's nachts open laat staan. Je skidag van gisteren vind je terug bij je skidagen. Telde de app daardoor afdalingen dubbel, dan zet hij je aantallen eenmalig recht.
```
