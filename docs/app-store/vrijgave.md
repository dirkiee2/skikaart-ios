# Skikaart voor de App Store

Stand van 19 december 2026 op `codex/skikaart-winter`. In [App Store Connect](https://appstoreconnect.apple.com/apps) staat een besloten concept. Er is niets ter beoordeling ingediend.

## Versie 2.19.0

- De kaart heeft een SOS-scherm met de nummers 112 en 140, een tijdstip en de nauwkeurigheid van een recente GPS-meting. Een meting vervalt na 30 seconden. Een terugpunt blijft op de iPhone per gebied bewaard.
- [133 Swift-tests in 25 suites](https://github.com/dirkiee2/skikaart-ios/actions/runs/50484294509) met Xcode 27.1 geslaagd, inclusief controle op de gekoppelde Watch-app. Ook de 20 lokale tests, TypeScript en de Liquid Glass-controle slaagden.
- De [bedieningstest op iOS 27.1](https://github.com/dirkiee2/skikaart-ios/actions/runs/50483953788) opende het noodscherm zonder bellen. Na bewaren en opnieuw starten stond Dalstation Isskogelbahn in de routeplanner. De test gebruikte een gesimuleerde locatie buiten Zillertal Arena en controleerde geen berekende terugroute.
- [Build 84](https://github.com/dirkiee2/skikaart-ios/actions/runs/50485259114) is ondertekend en [intern beschikbaar met Nederlandse instructies](https://github.com/dirkiee2/skikaart-ios/actions/runs/50486334976). Zie de [teststappen](../testflight-winter.md). Appicoon, App Group en vier privacymanifesten zijn gecontroleerd.

## Winkelversie in voorbereiding

| Onderdeel | Stand | Voor de indiening |
|---|---|---|
| iOS-versie | 2.19.0, handmatige vrijgave, geen gekoppelde build | Kies pas na de laatste toesteltest de definitieve build. Controleer het versienummer en zo nodig het copyright. |
| App-informatie | Nederlands, Navigatie en Sport, ondertitel en privacy-URL ingevuld | Controleer de [winkeltekst](metadata.md) na de laatste wijzigingen. |
| Versie-informatie | Promotietekst, beschrijving, trefwoorden, support-URL en copyright ingevuld | Controleer de twee webpagina’s en publiceer de goedgekeurde teksten op de bestaande adressen. |
| Schermafbeeldingen | [Acht iPhone- en twee Watch-beelden](https://github.com/dirkiee2/skikaart-ios/actions/runs/50486155819) verwerkt en gecontroleerd | Controleer de weergave en bronvermeldingen in App Store Connect. |
| App Review | Engelse testinstructies ingevuld. Contact ontbreekt | Vul voornaam, achternaam, e-mailadres en internationaal telefoonnummer in. Gebruik voor tests een fictieve groep. |
| Juridisch en winkel | Prijsregeling aanwezig. De API gaf HTTP 404 voor de Nederlandse prijs en beschikbaarheid. | Bevestig prijs en landen, overeenkomsten, EU-handelaarsstatus, rechten van derden, leeftijd, privacy en export. |
| TestFlight | Eén interne tester met automatische toegang | Geen extra testers uitgenodigd. Test de familiefuncties met twee toestellen. |

[Concept en categorieën](https://github.com/dirkiee2/skikaart-ios/actions/runs/50483705634) · [Controle bij Apple](https://github.com/dirkiee2/skikaart-ios/actions/runs/50486265908) · [Laatste controle](laatste-controle.md) · [Gegevensinventaris](gegevensinventaris.md)

## Selectie van de beelden

De [iPhone-opnamen](https://github.com/dirkiee2/skikaart-ios/actions/runs/50483466511/job/155770370777) komen van de iPhone 18 Pro Max-simulator met iOS 27.2. De Watch-stap in die eerste workflow miste de gegenereerde SkiCore-bundel. De herstelde [Watch-opnamen](https://github.com/dirkiee2/skikaart-ios/actions/runs/50484072923) zijn afzonderlijk gemaakt op een 46 mm-simulator met fictieve dagcijfers. De voorbeeldgegevens zijn alleen in de simulator beschikbaar.

De [volgorde en controlesommen](screens.json) horen bij de tien originele bestanden in het indieningspakket. Bewaar dit pakket omdat de GitHub-artefacten verlopen. Bij een nieuwe serie eerst de inhoud bekijken, dan de selectie aanpassen. De workflow voor afbeeldingen laat bestaande afwijkende afbeeldingen staan. Verwijder geen beelden voordat de vervangers gecontroleerd zijn.

## Planning voor de eindversie

1. **Eerst** de mogelijke risico’s rond blokkeren en filteren in familiegroepen oplossen. Controleer intussen de rechten op kaarten en weergegevens, de privacyantwoorden en de bereikbaarheid van support.
2. **Op de eindbuild** de toesteltest doen. Gebruik dezelfde iPhone en Watch als op vakantie, importeer een echte Garmin-activiteit en test de volledige offlinekaart van Zillertal Arena na een herstart.
3. **Vóór verzending** de [supportpagina](https://ski-app.skikaart.workers.dev/support) en het [privacybeleid](https://ski-app.skikaart.workers.dev/privacy) vergelijken met de bijgewerkte concepten in `web/`. Controleer ook de definitieve afbeeldingen en notities. Een nieuwe marketingversie vraagt om een gelijk versienummer in App Store Connect.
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
