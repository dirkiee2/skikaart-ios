# Laatste controle voor indiening

## In App Store Connect

Open de iOS-versie van Skikaart in [App Store Connect](https://appstoreconnect.apple.com/apps). Controleer eerst of de versie overeenkomt met de definitieve TestFlight-build.

1. Vul bij App Review het contact met voornaam, achternaam, e-mailadres en internationaal telefoonnummer in. Gebruik een bereikbaar nummer tijdens de beoordeling. Aanmelden is niet vereist. Behoud de Engelse notities en stuur geen groepscode.
2. Controleer onder Prijzen en beschikbaarheid de prijs en verkooplanden. Bevestig dat de app beschikbaar is in de App Store-regio van de familie. De regio van het Apple-account bepaalt de winkel. De fysieke locatie van een skiër in Oostenrijk is hiervoor niet doorslaggevend.
3. Controleer onder Bedrijfsgegevens de overeenkomsten en EU-handelaarsstatus. Alleen de eigenaar kan de juiste juridische status bevestigen.
4. Controleer in App-informatie de rechten op materiaal van derden. De app toont kaarten, weer en andere externe gegevens. Verifieer licenties en bronvermeldingen, inclusief de voorwaarden van Open-Meteo voor het beoogde gebruik. Bevestig de verklaring alleen als alle vereiste rechten geregeld zijn.
5. Controleer de vragenlijst voor de leeftijdsclassificatie en verstuur de privacyantwoorden pas na de onderstaande controles.
6. Bekijk de iPhone- en Watch-beelden op normale grootte. Vervang beelden die niet meer bij de definitieve schermen passen. Controleer of contact, support en privacybeleid werken zonder aanmelden.
7. Selecteer de definitieve verwerkte build en houd handmatige vrijgave aan. Controleer de exportvragen voor die build en het privacyrapport van het Xcode-archief. De app gebruikt systeemversleuteling voor HTTPS. Verifieer ook de bibliotheken en het gebruik per land.
8. Bekijk de resterende waarschuwingen bij Apple. Controleer de release zelf voordat je de versie toevoegt aan de beoordeling en vervolgens indient. Controleer na goedkeuring het gewenste moment van vrijgave.

## Invuladvies voor de leeftijdsvragen

| Onderwerp | Advies voor deze versie |
|---|---|
| Door gebruikers gemaakte inhoud | Ja. Groepsnamen, afspraken, planningen en gedeelde plaatsen zijn zichtbaar binnen een besloten groep. |
| Berichten en chat | Ja. Er zijn vooraf ingestelde berichten en reacties. |
| Delen van locaties | Ja. Eenmalig of tijdens een opname, na een keuze van het lid. |
| Gezondheid en welzijn | Controleer de actuele vraagstelling. De app registreert lichaamsbeweging en toont sportstatistieken. Geen HealthKit of medische behandeling. |
| Sociale media | De app is bedoeld voor skiën en navigatie. Er is geen openbaar netwerk, feed of zoeken naar vreemden. |
| Medische informatie | Het SOS-scherm toont noodnummers en coördinaten. Het geeft geen diagnose of behandeladvies. |
| Ouderlijk toezicht en leeftijdscontrole | Er is geen ingebouwde leeftijdscontrole. Groepsbeheer is geen ouderlijk toezicht. |
| Advertenties, gokspellen en onbeperkte browser | Geen in deze versie. |

Apple berekent de leeftijdsclassificatie uit de antwoorden. Controleer vooral [richtlijn 1.2](https://developer.apple.com/app-store/review/guidelines/#user-generated-content) over ongewenste inhoud. Melden en het verwijderen van een lid door een beheerder zijn aanwezig. Test ook de blokkades en de woordenlijst op de definitieve versie. Een besloten groep garandeert geen vrijstelling. Test het supportproces en de beloofde reactie binnen 24 uur.

## Privacy en hulp

- Vergelijk [de inventaris](gegevensinventaris.md) met de uiteindelijke gegevensverwerking, waaronder supportmail, meldingen, eventuele logopslag bij Cloudflare en locatieverwerking door kaartdiensten. Controleer naast naam, precieze locatie, gebruikers-ID en gebruikersinhoud of contactgegevens of andere typen moeten worden toegevoegd.
- Vergelijk de [privacypagina](https://ski-app.skikaart.workers.dev/privacy) en [supportpagina](https://ski-app.skikaart.workers.dev/support) met de bestanden in de map web. Controleer de datum bij wijzigingen. Controleer de pagina's ook via Bewaard in de app.
- Controleer de toegankelijkheidsclaims met VoiceOver, grote tekst en verhoogd contrast. Vul alleen door tests bevestigde ondersteuning in.

## Laatste ronde op toestellen

- Werk een oudere build bij. Controleer favorieten, groepen, dagsporen, terugpunt en offline kaart na sluiten en opnieuw openen in vliegtuigstand.
- Test op twee iPhones met een fictieve groep. Controleer delen uit, eenmalig delen, verouderde posities, intrekken van deelname, uitnodigingscode vernieuwen, rapporteren zonder verzenden, verwijderen en verlaten.
- Test een wandeling met de iPhone vergrendeld, de gekoppelde Series 8 en een onderbroken verbinding. Vergelijk opnameduur, spoor en batterijgebruik. Controleer een echte Garmin-import en opnieuw importeren.
- Open SOS zonder een oproep te plaatsen. Controleer ook zonder toestemming en met beperkte nauwkeurigheid. Test nooit door een noodnummer te bellen.
- Controleer de terugroute met twee dalstations en met Alleen blauw. Een onbeschikbare route moet als zodanig gemeld worden. Controleer liftstatus ter plaatse.

## Twee punten voor de eindversie

### Groepsveiligheid

Vanaf versie 2.20 kan een lid iemand blokkeren. De server filtert nieuwe teksten met een woordenlijst. De lijst is beperkt en kan legitieme tekst weigeren of misbruik missen. Test de werking met de definitieve versie. Meld een lid vóór het blokkeren, want daarna verdwijnt de rij. Een blokkade geldt voor het huidige lidmaatschap. Vraag de beheerder zo nodig iemand te verwijderen en de uitnodiging te vernieuwen.

- Laat ook een gewoon lid blokkeren en de blokkade opheffen. Controleer op drie toestellen dat de derde persoon de groep kan blijven gebruiken. Test ook kaart, afspraak, reacties, snelle berichten, meldingen, Watch en eerder opgeslagen gegevens na een herstart.
- Controleer de zichtbaarheid van de eigen locatie voor een geblokkeerd lid op de server. Alleen lokaal verbergen beschermt een gedeelde positie niet. Leg de gevolgen uit voordat iemand opnieuw deelt.
- Beperk vrije invoer waar vaste keuzes volstaan. Controleer namen, afspraken, planningen en gedeelde tekst ook op de server, inclusief nieuwe invoer vanuit de webapp. Test onschuldige plaatsnamen en misbruik apart.
- Bevestig dat support een melding kan afhandelen zonder de groep te betreden. Vraag bij support nooit om een QR-code of toegangstoken. Gebruik uitsluitend een testgroep bij de controle. Werk na wijzigingen ook de reviewnotities en privacypagina bij.

### Locatie en veiligheid

Lees [richtlijn 5.1.5 over locatie](https://developer.apple.com/app-store/review/guidelines/#location-services). Controleer dat de nummers ook zonder GPS en zonder toestemming zichtbaar zijn en de systeemtelefoon alleen op uitdrukkelijk verzoek opent. De app is geen hulpdienst. Er is geen automatische alarmering of overdracht aan een meldkamer. Vermijd beloften over bereikbaarheid, redding of veilige routes. Beoordeel dit opnieuw als de functie verandert.
