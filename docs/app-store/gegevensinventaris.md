# Gegevensinventaris Skikaart 2.23.0

Bijgewerkt op 24 december 2026 voor iOS 2.23.0 en watchOS 26 en [de familieserver](https://github.com/dirkiee2/Ski-app/tree/b3993bb/worker).
De controles hieronder gaan over het gedrag in de broncode, de automatische tests en de privacymanifesten van de ondertekende distributiebuild.

## 1. Familiegroep (server: Cloudflare Worker + Durable Object per groep)

Elke groep is een eigen Durable Object op `ski-app.skikaart.workers.dev`. Om mee te doen is de actuele uitnodigingscode nodig. Bij verwijdering van een lid vernieuwt de server de code. De beheerder kan dit ook handmatig doen.
Alleen leden met een geldig `lid-id.token` kunnen de groep lezen of schrijven. De server bewaart alleen een SHA-256-hash van het token.

| Gegeven | Bron in de app | Opgeslagen als | Zichtbaar voor | Bewaartermijn nu | Wist *Groep verlaten* het? | Apple-categorie |
|---|---|---|---|---|---|---|
| Naam (≤ 30 tekens) | `createGroup` / `joinGroup` | `members[].name` | alle leden | tot vertrek, of 30 dagen zonder activiteit | **ja** | Contactgegevens › *Naam* |
| Groepsnaam "Skivakantie van <naam>" | `FamilyModel.createGroup` | `group.name` | alle leden | tot de maker vertrekt of de groep verdwijnt | **ja**, bij de standaardnaam verdwijnt het naamdeel | *Naam* (zit in de groepsnaam) |
| Lid-ID en tokenhash | server bij meedoen | `members[].id`, `tokenHash` | id: alle leden (in `state`) | tot vertrek in het ledenoverzicht | **ja**, met de hieronder beschreven uitzondering | Identificatoren › *Gebruikers-ID* |
| Blokkades | Keuze van het lid | blocked als lijst van lid-ID’s | Alleen eigen blokkades, wederzijdse afscherming op de server | Tot deblokkeren of vertrek van een van beide leden | Ja | Gebruikers-ID, app-functionaliteit |
| Uitnodigingscode | groep aanmaken of code vernieuwen | groepscode met na vernieuwing een extra willekeurig deel | groepsleden en hun genodigden | tot vernieuwing of opheffing | bij verwijdering vernieuwd, bij vrijwillig vertrek ongewijzigd | groepsgegeven |
| Vertrekbevestiging | server na vertrek of verwijdering | `left[]` met lid-ID, tokenhash en tijd, zonder naam | server | maximaal 100 vermeldingen, na 30 dagen bij de volgende opruimronde gewist of bij het opheffen van de groep | blijft tijdelijk voor herhaalde wisverzoeken | Identificatoren › *Gebruikers-ID* |
| Livepositie (lon/lat afgerond op 1e-5, nauwkeurigheid, tijd) | `sendPosition` tijdens skidag-opname, alleen als *Locatie delen* aan staat | `members[].pos` | alle leden | na 12 uur niet meer getoond; de opruimtimer (elke 6 uur) wist hem binnen ± 18 uur | **ja** | Locatie › *Precieze locatie* |
| Ontmoetingspunt (plaatsnaam, coördinaten, tijd, gebied, `by`) | `setMeet` | `meet` | alle leden | tot een lid het wist of vervangt, of de groep verdwijnt | **ja** | *Precieze locatie* + Gebruikersinhoud › *Overige gebruikersinhoud* |
| Gedeelde locatie met tekst (≤ 160 tekens) | `shareLocation` | `members[].pos` + gebeurtenis `"<naam>: <tekst>"` met coördinaten in `hash` | alle leden, ook als melding | 12 uur opvraagbaar, daarna bij de volgende opruimronde gewist | **ja** | *Precieze locatie* + *Overige gebruikersinhoud* |
| Snelbericht | PUT quick | laatste keuze en tijd per lid | alle leden | 30 minuten zichtbaar, gewist bij eerstvolgende opruimronde of eerder bij intrekken | **ja** | Overige gebruikersinhoud |
| Toezegging | PUT respond | lid-ID bij de afspraak | alle leden | tot intrekking, wijziging of wissen van de afspraak | **ja** | Overige gebruikersinhoud |
| Planningsitems (label ≤ 60, soort, coördinaten, gebied, `by`) | `addPlan` | `plan[]` | alle leden | tot een lid het verwijdert, of de groep verdwijnt | **ja** | *Overige gebruikersinhoud* (+ locatie van een plek, niet van de gebruiker) |
| Gebeurtenissen ("<naam> doet mee", "<naam>: verzamelen om …", "<naam> zette … op de planning") | server bij meedoen/ontmoeten/delen/plannen | `events[]` (max 30) | via `/notifications` aan de andere leden | laatste 30 gebeurtenissen, met kortere termijnen voor locatiemeldingen en vervangen afspraken | **ja** | *Naam* / *Overige gebruikersinhoud* |
| Web-push-abonnement | alleen de web-app (`/push`); de iPhone-app gebruikt het niet | `members[].push` | niemand | tot vertrek | ja | n.v.t. voor de iOS-app |
| Hele groep | – | alle sleutels | – | 30 dagen zonder activiteit (`GROUP_TTL_MS`), of als het laatste lid vertrekt: `deleteAll()` | ja, bij het laatste lid | – |
| Serverlogs | Workers Logs van Cloudflare en `console.error` / `console.warn` bij fouten | verzoekgegevens zoals IP-adres, tijdstip en adres met groepscode, zonder inhoud van verzoeken | eigenaar | maximaal 7 dagen volgens de documentatie van Cloudflare. De stand in het dashboard is niet bekeken | nee, verloopt vanzelf | *Andere diagnostische gegevens*, *Gebruikers-ID* |

### Controle van de familiefunctie

- Live delen staat voor nieuwe leden uit. De app onthoudt de keuze per lid. *Waar ben ik?* toont de positie op het toestel. Alleen de aparte deelactie stuurt deze naar de groep.
- Na twaalf uur levert de server geen positie of bijbehorende locatiemelding meer. De opruimtaak draait elke zes uur. Een al afgeleverde melding kan op een toestel blijven staan.
- Bij vertrek verdwijnen naam, positie en eigen bijdragen. Een herhaald geldig verzoek krijgt een herkenbare bevestiging. De laatste vertrekker heft de groep op.
- De tests in `worker/groupLogic.test.ts` gebruiken een gesimuleerde klok en fictieve groepen. Ze controleren vertrek, herhaalde verzoeken, het vervallen van posities en meldingen, vervangen afspraken en nieuwe meldingen na vertrek van een lid. Ze testen ook beheer, uitnodigingen, toezeggingen en het vervallen van snelberichten.

## 2. Op de iPhone

Het laatste blok met GPS-punten staat tijdelijk in een lokaal bestand met de extensie `.pending`. Bij afronden en na een herstart voegt de app dit samen met het dagbestand. Bij verwijderen van de dag wist de app beide bestanden. De app hervat een opname na een herstart alleen op uitdrukkelijk verzoek.

Staat de skidag op pauze, dan bewaart en verstuurt de app geen posities. De iPhone vraagt nog wel een grove locatie op, uitsluitend in het geheugen, om één keer te kunnen melden dat je weer op pad gaat. Na anderhalf uur volgt een lokale herinnering. Beide meldingen vereisen toestemming en bevatten geen locatie.

| Gegeven | Opslag | Verzonden? |
|---|---|---|
| Skidagen en GPS-sporen, geïmporteerde `.fit`/`.gpx`/`.slopes` | `Documents/skikaart/` (`FileStore`) | nee, alleen als de gebruiker zelf iets deelt via het deelmenu (`ShareLink`: afbeelding met datum en dagcijfers of een link naar een plek of route, zonder GPS-spoor) |
| Favorieten, recent, laaginstellingen, weergave | `UserDefaults.standard` | nee |
| Terugpunt per skigebied | Lokale voorkeuren, naam en coördinaten | Alleen bij zelf gekozen delen van een route of plek |
| GPS-meting voor SOS | Werkgeheugen van de iPhone, maximaal 30 seconden zichtbaar | Alleen via het gekozen deelmenu. De app belt niet automatisch. |
| Snapshot van de lopende skidag voor widget/Live Activity | `UserDefaults(suiteName: "group.nl.skikaart.app")` | nee |
| Familiecredentials, laatste groepsstatus, deelvoorkeur | `family.json`, `family-state.json`, `family-prefs.json` | nee (alleen het token gaat als header naar de eigen server) |
| Offline kaartgebieden | MapLibre-offlinedatabase | nee |
| *Vraag de berg* | Apple Foundation Models op het toestel | nee |

De geschatte aankomsttijd, afstanden en controle op nabijheid worden op de iPhone berekend. De melding binnen 200 m vereist toestemming per afspraak en toestemming voor iOS-meldingen. Tijdens een achtergrondopname vraagt de app hiervoor hoogstens eenmaal per minuut extra de groepsstatus op. Een melding met naam kan in het Berichtencentrum blijven staan.

## Apple Gezondheid (alleen testversies vanaf 2.24.0)

Na toestemming leest de iPhone de hartslag en actieve calorieën tussen de eerste en laatste GPS-meting van een geopende skidag. De cijfers staan alleen in het werkgeheugen. Ze komen niet in het dagbestand, een reservekopie, de deelkaart, de widget, de Live Activity, de Watch of de familiegroep.

Met *Training op je Watch* (vanaf 2.25.0, standaard uit) houdt de Watch-app een training Alpineskiën bij zolang de iPhone opneemt. De Watch leest en toont dan de hartslag en watchOS bewaart de training met hartslag en calorieën in Gezondheid. De route gaat niet mee. De app verstuurt deze gegevens nergens heen. Gezondheid kan ze via iCloud synchroniseren als je dat zelf hebt aangezet. In een ontwikkelbuild vult de schermtest de simulator met fictieve metingen.

Vóór een openbare versie: privacybeleid, reviewnotities en de vragen over gezondheid bij Apple bijwerken.

## Apple Watch en FIT

De Watch ontvangt via WatchConnectivity de opnamestatus, deelvoorkeur en dagcijfers van de iPhone. Het laatste overzicht kan ook zonder verbinding op het horloge staan, met het tijdstip van de update. De afspraak van vandaag (ID, naam, tijd en toezegging) gaat alleen mee bij een rechtstreeks antwoord. Directe antwoorden kunnen ook namen van groepsleden, meetmomenten, afstanden, windrichtingen en een tijdelijke groepsidentificatie bevatten. Die informatie staat alleen in het werkgeheugen van de Watch-app. De Watch stuurt de keuze voor deelname of een snelbericht terug via de iPhone. Geen coördinaten of toegangstokens in de berichten. Vanaf 2.25.0 gaat ook de keuze voor een training mee. De Watch-app gebruikt HealthKit alleen als die aanstaat.

De lokale FIT-lezer verwerkt onder meer tijdstempels en de tijdzone van de activiteit voor de datum. De opgeslagen punten bevatten tijd, positie, hoogte, snelheid en nauwkeurigheid. De app koppelt niet met Garmin Connect en vraagt geen Garmin-inloggegevens.

## 3. Diensten van derden

| Dienst | Wat de app vraagt | Wat de dienst ziet | Gebruikerspositie? |
|---|---|---|---|
| OpenFreeMap (`tiles.openfreemap.org`) | kaarttegels en plaatsnamen | IP-adres, bekeken kaartgebied | nee |
| AWS S3 `elevation-tiles-prod` | hoogtetegels | IP-adres, bekeken gebied | nee |
| Open-Meteo (`api.open-meteo.com`) | weer voor het skigebied | IP-adres, coördinaten van het **skigebied** (`WeatherStore`, `area.p`) | nee |
| unpkg / jsDelivr | `maplibre-gl@5` voor de webweergave en oudere versies. De 3D-gebiedskaart gebruikt vanaf 2.22 lokaal gebundelde software | IP-adres | nee |
| MapLibre Native 7.1.0 (SDK) | – | geen telemetrie | nee volgens de SDK-documentatie |

Geen analytics, geen advertenties, geen tracking-SDK's, geen inlog.

## 4. Gevolgen voor Apple

- **Privacymanifest (app):** geen tracking, `NSPrivacyTrackingDomains` leeg. `UserDefaults` met redenen `CA92.1` en `1C8F.1`.
  Verzamelde typen: `PreciseLocation`, `Name`, `UserID`, `OtherUserContent`, `EmailsOrTextMessages`, `EmailAddress`, `CustomerSupport` en `OtherDiagnosticData`. Alle typen zijn gekoppeld aan de gebruiker,
  worden niet voor tracking gebruikt en hebben als doel `AppFunctionality`.
- **Privacymanifest (widget):** geen tracking, geen verzamelde gegevens. `UserDefaults` met reden `1C8F.1`.
- **Privacylabels in App Store Connect:** *Precieze locatie*, *Naam*, *Gebruikers-ID* en *Overige gebruikersinhoud*.
  Ook *E-mails of tekstberichten*, *E-mailadres*, *Klantenservice* en *Andere diagnostische gegevens*. Alle acht zijn gekoppeld aan de gebruiker, worden niet gebruikt om te volgen en dienen voor app-functionaliteit.
  Controleer de actuele voorwaarden van de kaart- en weerdiensten vóór indiening.

Bestandsdatums in de eigen container vallen onder C617.1. Open-Meteo kan technische logs met IP en coördinaten van het gekozen skigebied 90 dagen bewaren. We behandelen deze als gekoppeld omdat anonimisering vóór ontvangst niet is gegarandeerd. Zie [formulieren](formulieren.md).

[Ondertekende build 108](https://github.com/dirkiee2/skikaart-ios/actions/runs/50631925273) bevat vier manifesten zonder tracking. De app noemt acht soorten, Watch, widget en MapLibre elk nul. Het openbare privacylabel moet apart worden bevestigd.

Historisch. De [controle van de ondertekende IPA van build 91](https://github.com/dirkiee2/skikaart-ios/actions/runs/50488181232) vond vier manifesten. App, widget, Apple Watch en MapLibre verklaren alle vier geen tracking. Het manifest van de app noemt vier gegevenstypen, de andere drie noemen er nul. Het Xcode-privacyrapport en de feitelijke gegevensstromen blijven de basis voor de definitieve antwoorden.

## Nog te bevestigen

- De praktijktest met twee iPhones, inclusief opgehaalde meldingen na een onderbreking en de zichtbare gegevens na vertrek.
