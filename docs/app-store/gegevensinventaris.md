# Gegevensinventaris Skikaart (Task 0)

Stand: 2026-12-08. Bronnen: deze repo (`apple/`) en de web-app-repo `dirkiee2/Ski-app` op commit `10723fc`
(`worker/groupLogic.ts`, `worker/index.ts`, `wrangler.jsonc`). Dit overzicht is de basis voor het privacymanifest (Task 1),
het privacybeleid (Task 2) en de App Store-privacylabels (Task 5). Alles is uit de broncode afgeleid; wat alleen
in de live omgeving te zien is, staat onder *Nog te bevestigen*.

## 1. Familiegroep (server: Cloudflare Worker + Durable Object per groep)

Elke groep is een eigen Durable Object op `ski-app.skikaart.workers.dev`. Alleen wie de groepscode heeft, kan meedoen.
Alleen leden met een geldig `lid-id.token` kunnen de groep lezen of schrijven. De server bewaart alleen een SHA-256-hash van het token.

| Gegeven | Bron in de app | Opgeslagen als | Zichtbaar voor | Bewaartermijn nu | Wist *Groep verlaten* het? | Apple-categorie |
|---|---|---|---|---|---|---|
| Naam (≤ 30 tekens) | `createGroup` / `joinGroup` | `members[].name` | alle leden | tot vertrek, of 30 dagen zonder activiteit | **ja** | Contactgegevens › *Naam* |
| Groepsnaam "Skivakantie van <naam>" | `FamilyModel.createGroup` | `group.name` | alle leden | tot de groep verdwijnt | **nee**, blijft staan zolang er leden zijn | *Naam* (zit in de groepsnaam) |
| Lid-ID en tokenhash | server bij meedoen | `members[].id`, `tokenHash` | id: alle leden (in `state`) | tot vertrek | **ja** | Identificatoren › *Gebruikers-ID* |
| Livepositie (lon/lat afgerond op 1e-5, nauwkeurigheid, tijd) | `sendPosition` tijdens skidag-opname, alleen als *Locatie delen* aan staat | `members[].pos` | alle leden | na 12 uur niet meer getoond; de opruimtimer (elke 6 uur) wist hem binnen ± 18 uur | **ja** | Locatie › *Precieze locatie* |
| Ontmoetingspunt (plaatsnaam, coördinaten, tijd, gebied, `by`) | `setMeet` | `meet` | alle leden | tot een lid het wist of vervangt, of de groep verdwijnt | **nee** | *Precieze locatie* + Gebruikersinhoud › *Overige gebruikersinhoud* |
| Gedeelde locatie met tekst (≤ 160 tekens) | `shareLocation` | `members[].pos` + gebeurtenis `"<naam>: <tekst>"` met coördinaten in `hash` | alle leden, ook als melding | positie: zie livepositie; gebeurtenis: laatste 30 gebeurtenissen | positie **ja**, gebeurtenis **nee** | *Precieze locatie* + *Overige gebruikersinhoud* |
| Planningsitems (label ≤ 60, soort, coördinaten, gebied, `by`) | `addPlan` | `plan[]` | alle leden | tot een lid het verwijdert, of de groep verdwijnt | **nee** | *Overige gebruikersinhoud* (+ locatie van een plek, niet van de gebruiker) |
| Gebeurtenissen ("<naam> doet mee", "<naam>: verzamelen om …", "<naam> zette … op de planning") | server bij meedoen/ontmoeten/delen/plannen | `events[]` (max 30) | via `/notifications` aan de andere leden | rollend: oudste valt weg na 30 nieuwere | **nee** | *Naam* / *Overige gebruikersinhoud* |
| Web-push-abonnement | alleen de web-app (`/push`); de iPhone-app gebruikt het niet | `members[].push` | niemand | tot vertrek | ja | n.v.t. voor de iOS-app |
| Hele groep | – | alle sleutels | – | 30 dagen zonder activiteit (`GROUP_TTL_MS`), of als het laatste lid vertrekt: `deleteAll()` | ja, bij het laatste lid | – |
| Serverlogs | `console.error` / `console.warn` bij fouten | Cloudflare Workers-logs | eigenaar | **nog te bevestigen** (Cloudflare-instelling) | – | – |

**Afwijkingen die vóór de release opgelost moeten worden (input voor Task 3, stap 1):**
1. *Groep verlaten* (`Group.leave`) verwijdert alleen het ledenrecord. Het ontmoetingspunt en de planningsitems van het lid
   blijven staan, net als de gebeurtenissen met zijn naam, tekst en coördinaten. Ook een groepsnaam met zijn naam blijft staan. Andere leden zien die gegevens nog.
   Apple eist dat het wissen van een (gast)account ook de bijbehorende gegevens wist.
2. Een tweede `leave` met hetzelfde token geeft `401 "Niet (meer) lid van deze groep"`. Dat is niet te onderscheiden van een
   ongeldig token. Er is dus geen herkenbare bevestiging dat het lid al gewist is.
3. De tekst in `FamilyView` ("je laatste positie (hooguit 12 uur)") klopt voor wat leden zien, maar de opslag duurt tot ± 18 uur.
   Ook bewaart de groep meer dan "je naam, je laatste positie en wat jullie delen": de gebeurtenissen met je naam blijven na vertrek staan.

**Locatiedeling staat nu standaard aan** (`FamilyModel.shareLocation = true`). Zodra je in een groep zit en een skidag opneemt,
gaat je positie zonder aparte keuze naar de server. Task 3 maakt dit opt-in.

## 2. Op de iPhone (wordt niet verstuurd)

| Gegeven | Opslag | Verzonden? |
|---|---|---|
| Skidagen en GPS-sporen, geïmporteerde `.gpx`/`.slopes` | `Documents/skikaart/` (`FileStore`) | nee, alleen als de gebruiker zelf iets deelt via het deelmenu (`ShareLink`: tekst met link naar een plek of route, geen spoor) |
| Favorieten, recent, laaginstellingen, weergave | `UserDefaults.standard` | nee |
| Snapshot van de lopende skidag voor widget/Live Activity | `UserDefaults(suiteName: "group.nl.skikaart.app")` | nee |
| Familiecredentials, laatste groepsstatus, deelvoorkeur | `family.json`, `family-state.json`, `family-prefs.json` | nee (alleen het token gaat als header naar de eigen server) |
| Offline kaartgebieden | MapLibre-offlinedatabase | nee |
| *Vraag de berg* | Apple Foundation Models op het toestel | nee |

## 3. Diensten van derden

| Dienst | Wat de app vraagt | Wat de dienst ziet | Gebruikerspositie? |
|---|---|---|---|
| OpenFreeMap (`tiles.openfreemap.org`) | kaarttegels en plaatsnamen | IP-adres, bekeken kaartgebied | nee |
| AWS S3 `elevation-tiles-prod` | hoogtetegels | IP-adres, bekeken gebied | nee |
| Open-Meteo (`api.open-meteo.com`) | weer voor het skigebied | IP-adres, coördinaten van het **skigebied** (`WeatherStore`, `area.p`) | nee |
| unpkg / jsDelivr | `maplibre-gl@5` voor de 3D-weergave (WKWebView) | IP-adres | nee |
| MapLibre Native 7.1.0 (SDK) | – | geen telemetrie | nee; SDK-manifest controleren in Task 1 stap 2 |

Geen analytics, geen advertenties, geen tracking-SDK's, geen inlog.

## 4. Gevolgen voor Apple

- **Privacymanifest (app):** geen tracking, `NSPrivacyTrackingDomains` leeg. `UserDefaults` met redenen `CA92.1` en `1C8F.1`.
  Verzamelde typen: `PreciseLocation`, `Name`, `UserID` en `OtherUserContent`. Alle typen zijn gekoppeld aan de gebruiker,
  worden niet voor tracking gebruikt en hebben als doel `AppFunctionality`.
- **Privacymanifest (widget):** geen tracking, geen verzamelde gegevens. `UserDefaults` met reden `1C8F.1`.
- **Privacylabels in App Store Connect:** *Precieze locatie*, *Naam*, *Gebruikers-ID* en *Overige gebruikersinhoud*.
  Alle vier zijn gekoppeld aan de gebruiker, worden niet gebruikt om te volgen en dienen voor app-functionaliteit.
  De derden in §3 bewaren voor zover bekend niets langer dan nodig voor het verzoek. Bevestig dit bij Task 5.

## Nog te bevestigen

- Bewaartermijn van Cloudflare-logs voor de Worker (dashboard › Workers › ski-app › Logs).
- Of MapLibre 7.1.0 een eigen `PrivacyInfo.xcprivacy` meelevert. Controleer dat in het Xcode-privacyrapport (Task 6).
- Het servergedrag na de backendfix uit Task 3, met een test met twee leden.
