# Skikaart voor de App Store

Stand van 20 december 2026 op `codex/skikaart-winter`. In [App Store Connect](https://appstoreconnect.apple.com/apps) staat een besloten concept met handmatige vrijgave. Er is niets ter beoordeling ingediend.

## Versie 2.22.0

- De [ondertekende build 108](https://github.com/dirkiee2/skikaart-ios/actions/runs/50631925273) is [geldig en intern beschikbaar](https://github.com/dirkiee2/skikaart-ios/actions/runs/50633141005) met [Nederlandse testinstructies](https://github.com/dirkiee2/skikaart-ios/actions/runs/50633197630). Niet-vrijgestelde encryptie staat uit. Geen externe uitnodigingen. De build is nog niet aan het winkelconcept gekoppeld.

- De winkelnaam is **Skikaart NL**, de naam op de iPhone **Skikaart**. Gratis voor accounts in Nederland en België. Handmatige vrijgave. De conceptversie is nog niet ingediend. Zie het [invulblad](formulieren.md) voor de resterende verklaringen.
- [25 leeftijdsantwoorden](https://github.com/dirkiee2/skikaart-ios/actions/runs/50629957669) zijn opgeslagen en teruggelezen. Apple toont 4+. [Prijs en regio’s](https://github.com/dirkiee2/skikaart-ios/actions/runs/50630279061) zijn vastgelegd. De controle bij Apple vond acht verwerkte iPhone-beelden en twee Watch-beelden. De beelden komen uit 2.19.
- [143 Swift-tests in 25 suites](https://github.com/dirkiee2/skikaart-ios/actions/runs/50630802925) op Xcode 27.1 geslaagd, inclusief controle van de Watch-koppeling, FIT-import, privacymanifesten en een lokale MapLibre-download. 24 lokale tests, TypeScript, de interfacecontrole en de controle op productieafhankelijkheden slaagden. [De donkere bedieningstest](https://github.com/dirkiee2/skikaart-ios/actions/runs/50629851224) opende de nieuwe bronvermelding vanuit Bewaard.
- De 3D-gebiedskaart gebruikt gebundelde software. Een lokale proef met een synthetische kaart in Chromium controleerde laden zonder externe scripts, ongeldige kaartgegevens en een time-out. Kaarttegels en de 3D-weergave van een afdaling hebben nog steeds internet nodig.
- Bij de gebiedslijst van 14 december behielden 4.050 van de 4.096 gebieden het bestaande zoomniveau. In 46 grote gebieden beperkt de app het detail van de offline ondergrond. Voor Zillertal Arena komt de raming op 475 vectortegels tot en met niveau 14. Dit is geen meting van de werkelijke downloadgrootte. De app telt ontvangen gegevens met een marge voor lopende aanvragen.
- Lokaal met 16 hoogtetegels en dezelfde gebiedsgegevens als de gebundelde reservekaart gaven vijf trajecten elk een route met Snelste en Alleen blauw. Tijden en pistekeuzes blijven schattingen. Controleer lokaal de borden en liftstatus.
- De [privacyverklaring](https://ski-app.skikaart.workers.dev/privacy) en [supportpagina](https://ski-app.skikaart.workers.dev/support) zijn na 182 geslaagde tests, de Worker-controle en de webbuild gepubliceerd. De livebestanden komen byte voor byte overeen met de twee bestanden in `web/`.
- De praktijkproef met twee iPhones, een vergrendelde opname, batterijverbruik, de Series 8 en een volledige offlinekaart in vliegtuigstand blijft nodig. Gebruik de [teststappen](../testflight-winter.md). Ga pas na de toesteltest en de persoonlijke verklaringen verder met de eindbuild.

## Versie 2.21.0

- De [ondertekende build 99](https://github.com/dirkiee2/skikaart-ios/actions/runs/50626574769) is met Xcode 27.1 gemaakt. [Interne TestFlight-toegang en Nederlandse instructies](https://github.com/dirkiee2/skikaart-ios/actions/runs/50627854607) zijn bevestigd. [Het besloten concept](https://github.com/dirkiee2/skikaart-ios/actions/runs/50626539686) is bijgewerkt naar 2.21.0 met behoud van contact en teksten. Vrijgave blijft handmatig.
- [141 Swift-tests in 25 suites](https://github.com/dirkiee2/skikaart-ios/actions/runs/50625670404), 21 lokale tests, TypeScript en de Liquid Glass-controle slaagden. Bij 50 snel opeenvolgende GPS-punten zonder bereik volgde één verzendpoging. De wachttijd na een fout loopt op van 5 tot maximaal 60 seconden. Een nieuwe meting is vereist voor een nieuwe poging. Energiebesparing verlengt de normale groepsverversing van 20 tot 40 seconden. Na een mislukte verversing wordt 60 seconden gewacht.
- Een losse GPS-aanvraag stopt na 12 seconden. De opname van de skidag gebruikt een eigen locatiebeheerder. Ongewijzigde groepsgegevens worden niet steeds opnieuw opgeslagen. De gebiedsindex opent lokaal en een recente index wordt zes uur hergebruikt.
- [De bedieningstest](https://github.com/dirkiee2/skikaart-ios/actions/runs/50625469011) opende de download van Zillertal Arena op de simulator. De lokale bestandscontrole zoekt het kaartpakket in de MapLibre-catalogus en controleert leesbaarheid van pistegegevens, plekken en hoogtetegels. Individuele basiskaarttegels zijn niet doorgelicht. De test met een klein kaartpakket vond ontbrekende gegevens na herstart. Een andere test herkende en herstelde een beschadigde hoogtetegel die nog in het geheugen stond.
- De lokale routeproef gebruikte 16 hoogtetegels en dezelfde export als de meegeleverde reservegegevens. Vijf trajecten leverden elk een route op met Snelste en Alleen blauw. Van Isskogelbahn naar Ebenfeld X-Press was de berekende tijd in beide gevallen 11 minuten. Dit is geen actuele informatie over sluitingen of liftstatus.

### Praktijktest van build 99

1. Download Zillertal Arena op wifi. Open Bewaard en kies het gebied. Tik op Controleer offlinekaart. Let op de vier onderdelen en herstel ontbrekende bestanden op wifi.
2. Sluit de app, zet de vliegtuigstand aan en zet ook wifi uit. Open de app opnieuw, controleer de bestanden en zoom in bij Gerlos. Bekijk piste 85 en het hoogteprofiel. Plan handmatig van de Isskogelbahn naar Ebenfeld X-Press.
3. Maak twee vergelijkbare wandelingen van minimaal 30 minuten met het scherm vergrendeld. Noteer batterijpercentage voor en na, temperatuur, duur, eventuele gaten in het spoor en de laatste meettijd. Gebruik dezelfde Watch en instellingen voor live delen. Vergelijk de normale stand en energiebesparing. Een simulator geeft geen betrouwbare meting van batterijduur.
4. Onderbreek tijdens een afzonderlijke wandeling kort de verbinding. Controleer op een tweede toestel of na herstel alleen de nieuwe positie wordt gedeeld. Controleer Ververs op de Series 8 en stop de opname. Gebruik een testgroep en controleer de deelvoorkeur.

## Versie 2.20.0

- De [familieserver](https://github.com/dirkiee2/Ski-app/commit/b3993bb) filtert nieuwe teksten en schermt leden wederzijds af. [182 tests en de webbuild](https://github.com/dirkiee2/Ski-app/actions/runs/50487232142) zijn geslaagd. Cloudflare heeft de versie gepubliceerd. Op de live server gaf een tijdelijke groep na blokkeren 2, 2 en 3 zichtbare leden en na deblokkeren drie keer 3. Alle drie de testleden hebben de groep weer verlaten. Er zijn geen echte posities gebruikt.
- Blokkeren geldt per lidmaatschap. Het is geen bescherming tegen iemand die met een andere identiteit opnieuw lid wordt. Reeds ontvangen gegevens kunnen zichtbaar blijven. De woordenlijst is een eerste filter. Controleer de afhandeling van meldingen en gebruik zo nodig de beheerdersfunctie om iemand te verwijderen en de uitnodiging te vernieuwen.
- De [privacyverklaring](https://ski-app.skikaart.workers.dev/privacy) en [supportpagina](https://ski-app.skikaart.workers.dev/support) zijn gepubliceerd. De inhoud van beide pagina’s is byte voor byte vergeleken met de bestanden in `web/`.
- [135 Swift-tests](https://github.com/dirkiee2/skikaart-ios/actions/runs/50487149422) met Xcode 27.1 geslaagd, inclusief de controle van de Watch-koppeling. Ook 21 lokale tests, TypeScript en de Liquid Glass-controle slaagden. De [bedieningstest in donkere modus](https://github.com/dirkiee2/skikaart-ios/actions/runs/50487334490) controleerde starten, stoppen vanaf de kaart, het sluiten van het dagspoor en het invoeren van gegevens in Familie. De bediening van Blokkeer op echte toestellen staat nog open.
- [Build 91](https://github.com/dirkiee2/skikaart-ios/actions/runs/50488181232) is [intern beschikbaar met Nederlandse instructies](https://github.com/dirkiee2/skikaart-ios/actions/runs/50490123574). Zie de [teststappen](../testflight-winter.md). Er zijn geen externe testers uitgenodigd.
- [Apple heeft de vier contactvelden en de reviewnotities bevestigd](https://github.com/dirkiee2/skikaart-ios/actions/runs/50488015736). [Controle winkelversie](https://github.com/dirkiee2/skikaart-ios/actions/runs/50490083676). Beschrijving en instructies zijn bijgewerkt. De acht iPhone- en twee Watch-beelden van 2.19 blijven bruikbaar voor de afgebeelde schermen. Controleer ze bij wijzigingen opnieuw.
- Controleer de [laatste stappen](laatste-controle.md), [winkelteksten](metadata.md) en [gegevensinventaris](gegevensinventaris.md). Prijs en landen zijn inmiddels bevestigd voor 2.22.0. Bevestig rechten van derden, privacy, leeftijd, overeenkomsten, handelaarsstatus en export. Selecteer de eindbuild na de toesteltest.

## Eerdere test van versie 2.19.0

De [bedieningstest](https://github.com/dirkiee2/skikaart-ios/actions/runs/50483953788) controleerde het SOS-scherm zonder bellen en het opgeslagen terugpunt van de Isskogelbahn na herstart. Gebruik voor de volledige terugroute een beginpunt in Zillertal Arena.

## Selectie van de beelden

De [iPhone-opnamen](https://github.com/dirkiee2/skikaart-ios/actions/runs/50483466511/job/155770370777) komen van de iPhone 18 Pro Max-simulator met iOS 27.2. De Watch-stap in die eerste workflow miste de gegenereerde SkiCore-bundel. De herstelde [Watch-opnamen](https://github.com/dirkiee2/skikaart-ios/actions/runs/50484072923) zijn afzonderlijk gemaakt op een 46 mm-simulator met fictieve dagcijfers. De voorbeeldgegevens zijn alleen in de simulator beschikbaar.

De [volgorde en controlesommen](screens.json) horen bij de tien originele bestanden in het indieningspakket. Bewaar dit pakket omdat de GitHub-artefacten verlopen. Bij een nieuwe serie eerst de inhoud bekijken, dan de selectie aanpassen. De workflow voor afbeeldingen laat bestaande afwijkende afbeeldingen staan. Verwijder geen beelden voordat de vervangers gecontroleerd zijn.

## Planning voor de eindversie

1. **Eerst** blokkeren en de tekstfilter op de toestellen controleren. Controleer intussen de rechten op kaarten en weergegevens, de privacyantwoorden en de bereikbaarheid van support.
2. **Op de eindbuild** de toesteltest doen. Gebruik dezelfde iPhone en Watch als op vakantie, importeer een echte Garmin-activiteit en test de volledige offlinekaart van Zillertal Arena na een herstart.
3. **Vóór verzending** de [supportpagina](https://ski-app.skikaart.workers.dev/support) en het [privacybeleid](https://ski-app.skikaart.workers.dev/privacy) vergelijken met de gepubliceerde bestanden in `web/`. Controleer ook de definitieve afbeeldingen en notities. Een nieuwe marketingversie vraagt om een gelijk versienummer in App Store Connect.
4. **Bij indiening** de juiste build selecteren, Apple-waarschuwingen oplossen en de handmatige vrijgave nogmaals controleren. Blijf tijdens de beoordeling bereikbaar. Blijf TestFlight gebruiken zolang de winkelversie nog niet beschikbaar is.

## Overstap op Xcode 27

De [ondertekende build 2.18.1 (77)](https://github.com/dirkiee2/skikaart-ios/actions/runs/49990867440) is met Xcode 27.1 gemaakt en [intern beschikbaar met Nederlandse teststappen](https://github.com/dirkiee2/skikaart-ios/actions/runs/49992925876). De minimumversies blijven iOS 26 en watchOS 26. Zie [de migratie en mogelijke volgende functies](../xcode-27.md).

- [130 Swift-tests](https://github.com/dirkiee2/skikaart-ios/actions/runs/49989111227) geslaagd. De Watch-app en koppeling met iPhone zijn aanwezig.
- [Bedieningstest](https://github.com/dirkiee2/skikaart-ios/actions/runs/49989249948) geslaagd op iOS 27.1 in donkere modus. De test opende het scherm voor de offlinekaart van Zillertal Arena. Controleer het downloaden en gebruik in vliegtuigstand op het toestel.
- [Elf schermafbeeldingen](https://github.com/dirkiee2/skikaart-ios/actions/runs/49989114518) op de iPhone 18 Pro Max-simulator. Afmetingen en alfakanaal zijn gecontroleerd. Beoordeel de inhoud en bronvermeldingen voor publicatie.

## Watch en familie op de berg

- [Build 68, versie 2.17.0](https://github.com/dirkiee2/skikaart-ios/actions/runs/49893458194) is intern beschikbaar met Nederlandse instructies. De [124 Swift-tests](https://github.com/dirkiee2/skikaart-ios/actions/runs/49887735580) omvatten ook het controleren van verouderde metingen, richting en de groepskeuze bij een snelbericht.
- [Build 72, versie 2.18.0](https://github.com/dirkiee2/skikaart-ios/actions/runs/49983320823) is intern beschikbaar. Voor deze versie slaagden [130 Swift-tests](https://github.com/dirkiee2/skikaart-ios/actions/runs/49889907241) en [een bedieningstest in donkere modus](https://github.com/dirkiee2/skikaart-ios/actions/runs/49889947207) met Xcode 26.6 (17F113) op macos-26-arm64. De bedieningstest controleerde routeplanning en omdraaien op een gesimuleerde iPhone 16e met iOS 26.2.
- De controle met SkiCore, de export van 14 december en 16 hoogtetegels leverde voor vijf trajecten in Zillertal Arena een route op met zowel ‘Snelste’ als ‘Alleen blauw’. Van Isskogelbahn naar het dalstation van Ebenfeld X-Press was de berekende tijd in beide gevallen circa 11 minuten.
- Volg op twee echte toestellen de [teststappen](../testflight-winter.md). Controleer vooral de trilling op de actieve Watch, het vervallen van afstanden, toestemming per afspraak en het ontvangen van de melding bij een meting binnen 200 meter. Test ook terwijl de iPhone vergrendeld een skidag opneemt.

## Herstelversie 2.16.1 (63)

- [TestFlight](https://github.com/dirkiee2/skikaart-ios/actions/runs/49882177289) bevestigt 2.16.1 (63) voor de interne groep met Nederlandse instructies.
- [121 Swift-tests](https://github.com/dirkiee2/skikaart-ios/actions/runs/49878069195) geslaagd. De nieuwe tests simuleren antwoorden op de achtergrond, dubbel tikken, time-outs en herstel na een fout bij ‘Ververs’. De precieze oorzaak op de Series 8 is onbevestigd. Er was geen gedeeld TestFlight-crashrapport voor build 54.
- De gebruiker heeft bevestigd dat de Watch-app weer werkt. Probeer bij elke nieuwe versie ‘Ververs’ met de iPhone actief, vergrendeld en tijdelijk onbereikbaar. Controleer ook opnieuw verbinden, starten en stoppen.

## Controles voor Apple Watch en Garmin

- [Versie 2.15.0 (50)](https://github.com/dirkiee2/skikaart-ios/actions/runs/49868982323) bevat de gekoppelde Watch-app. Alle [115 Swift-tests](https://github.com/dirkiee2/skikaart-ios/actions/runs/49866968453) slaagden, inclusief de controles op een vertraagde opdracht en een gewijzigde keuze voor live delen.
- [Versie 2.16.0 (54)](https://github.com/dirkiee2/skikaart-ios/actions/runs/49872394325) bevat ook FIT-import. Alle [118 Swift-tests](https://github.com/dirkiee2/skikaart-ios/actions/runs/49870574467) slaagden. Het [oefenbestand](../../apple/TestData/Skikaart-proefdag-2018-03-14.zip) bevat een fictief spoor van 14 maart 2018. Alleen gebruiken als die datum nog leeg is. Na tweemaal importeren en heropenen verwachten we één dag met 201 meetpunten, twee afdalingen en twee liftritten.
- Test op een echte Series 8 met watchOS 26, inclusief een vergrendelde iPhone, wegvallende verbinding en een afspraak die ondertussen op de iPhone wordt aangepast. Vergelijk ook een echte GPS-opname van Garmin Connect met het geïmporteerde spoor. De afstand en afdalingen worden door Skikaart berekend.
- Controleer voor indiening de vereiste Watch-schermafbeeldingen en werk het openbare privacybeleid bij met de nieuwe [concepttekst](privacybeleid.md).

## Controle van 2.14.0 (47)

- [Swift-tests](https://github.com/dirkiee2/skikaart-ios/actions/runs/49804776732) · 113 geslaagd. Bij een gesimuleerde skidag van acht uur bleven alle 28.801 punten na heropenen behouden. De test leverde de punten in groepen van 30 aan. Er waren 240 volledige blokken van 120 punten plus één los punt. Voor de statistieken gaf de planning bij één meting per seconde 1.441 updates op de achtergrond en 5.761 op de voorgrond.
- De MapLibre-test downloadde een klein pakket met lokale testtegels op de simulator. De test controleerde ook het behoud van de vorige kaart bij een onderbroken update en de melding na het verdwijnen van het pakket. Het volledige skigebied in vliegtuigstand moet nog op een iPhone worden getest.
- [Bedieningstest](https://github.com/dirkiee2/skikaart-ios/actions/runs/49801684335) · opname starten op Skidag en stoppen vanaf de kaart geslaagd.
- [Schermafbeeldingen](https://github.com/dirkiee2/skikaart-ios/actions/runs/49801973446) · acht geselecteerde beelden uit de iPhone 17 Pro Max-simulator met iOS 26, elk 1320 × 2868 pixels.
- [Ondertekende build](https://github.com/dirkiee2/skikaart-ios/actions/runs/49806254944) · appicoon, App Group en drie privacymanifesten aangetroffen. [Apple bevestigt](https://github.com/dirkiee2/skikaart-ios/actions/runs/49808007306) dat build 47 beschikbaar is voor interne tests met Nederlandse testinstructies.

## Op twee iPhones

- Test een wandeling met het scherm op slot. Controleer het batterijverbruik, de continuïteit van het spoor en de laatste meting. Vergelijk bij voorkeur dezelfde route en dezelfde instellingen. Een simulatie meet geen batterijverbruik op de berg.
- Controleer de kaart in vliegtuigstand na een herstart, ook na een onderbroken update. Test de blauwe 85, het hoogteprofiel en de route naar Filzsteinalm. Gebruik ter plaatse de borden voor actuele afsluitingen en lifttijden.
- Controleer vanaf de tweede telefoon of een snelbericht geen positie deelt. Zet live delen bewust aan en daarna weer uit. De laatste positie kan nog twaalf uur zichtbaar blijven. Controleer de tijd bij de stip.
- Volg alle teststappen uit `testflight-winter.md` voor de definitieve versie en controleer ook de leesbaarheid met grote tekst en in donker thema.

## Voor de eigenaar

- Controleer de App-privacyantwoorden met de [gegevensinventaris](gegevensinventaris.md), de voorwaarden van de leveranciers en het Xcode-privacyrapport. Bevestig de logbewaartermijn bij Cloudflare.
- Beoordeel bij de leeftijdsvragen de berichten en gedeelde inhoud in besloten groepen. Controleer de meldfunctie, het verwijderen van een lid en de toegezegde reactietijd van support.
- Controleer de prijs, beschikbaarheid, rechten op inhoud, exportvragen, overeenkomsten en EU-handelaarsstatus. Alleen de eigenaar kan de juiste bedrijfsgegevens en verklaringen bevestigen.
- Kies handmatige vrijgave als je het moment van publicatie zelf wilt bepalen. Controleer vlak voor een eventuele inzending de geselecteerde versie en alle waarschuwingen bij Apple.
