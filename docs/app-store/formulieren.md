# Skikaart 2.23.0 · Invulblad voor App Store Connect

## App-privacy

Open [App Store Connect](https://appstoreconnect.apple.com/apps) → Skikaart NL → App-privacy → Aan de slag of Wijzig. Kies **Ja, we verzamelen gegevens**. Reken ook optionele functies en dienstverleners mee. De antwoorden hieronder zijn een voorbereid concept. Apple neemt de antwoorden uit een privacymanifest niet automatisch over in de winkel.

Kies voor **iedere rij** uitsluitend *App-functionaliteit* (App Functionality), **gekoppeld aan de identiteit van de gebruiker** (Yes) en **gebruikt voor tracking** (No). Laat advertentiedoeleinden, analyses, personalisatie en andere doeleinden uit.

| Categorie | Selecteer | Waarom |
|---|---|---|
| Contact Info | Naam · Name | Zelfgekozen naam in een besloten groep |
| Contact Info | E-mailadres · Email Address | Afzender van een vrijwillige supportmail of melding |
| Location | Precieze locatie · Precise Location | Positie één keer of tijdens live delen |
| User Content | E-mails of tekstberichten · Emails or Text Messages | Privéberichten, reacties en tekst bij gedeelde plekken |
| User Content | Klantenservice · Customer Support | Hulpvragen en meldingen over een lid |
| User Content | Overige gebruikersinhoud · Other User Content | Groep, afspraken, planningen en gedeelde plekken |
| Identifiers | Gebruikers-ID · User ID | Lid-ID en lidmaatschap, ook bij blokkeren |
| Diagnostics | Andere diagnostische gegevens · Other Diagnostic Data | Technische logs van de weerdienst, waaronder IP en opgevraagd gebied |

Open-Meteo zegt de logs niet aan een identiteit te koppelen. Voor het label kiezen we voorzichtig voor gekoppeld omdat het IP-adres bij ontvangst niet aantoonbaar vooraf wordt geanonimiseerd. De weerlocatie is het gekozen gebied. De aanbieder krijgt geen GPS-spoor. We rekenen supportmail mee zonder op een uitzondering voor incidenteel contact te vertrouwen.

Laat de overige typen uit voor de beschreven configuratie. De iPhone bewaart skidagen en geïmporteerde sporen lokaal. De Watch toont gegevens via de gekoppelde iPhone. Geen HealthKit, advertentie-ID, externe advertenties of tracking. De privécontactgegevens voor App Review zijn geen gebruikersgegevens van de app.

**Vóór Publiceer** controleer bij Cloudflare → Workers & Pages → ski-app → Observability en eventuele Logpush-bestemmingen of aanvullende logs worden bewaard. Controleer met name IP, verzoekinhoud en bewaartermijn. Noteer ook hoe lang supportmail bewaard blijft. Bij aanvullende verwerking eerst beleid en labels bijwerken. Open daarna Voorvertoning en controleer acht typen en geen tracking. Gebruik het [privacybeleid](https://ski-app.skikaart.workers.dev/privacy). Laat de optionele Privacy Choices URL leeg bij gebrek aan een aparte beheerpagina.

## EU en rechten

- **Business → Agreements → Digital Services Act.** Uitgaande van een privéproject buiten beroep of onderneming, zonder inkomsten, advertenties, abonnementen of commerciële bedoeling past *I’m not a trader* waarschijnlijk. Bevestig dit zelf op grond van je feitelijke situatie. Bij een zakelijk doel kan dit anders liggen, ook voor een gratis app. Wijzig geen accountbrede verklaring voor andere apps zonder controle.
- **Overeenkomsten.** Controleer of het Apple Developer-lidmaatschap actief is en of Apple een overeenkomst ter acceptatie toont. Accepteer persoonlijk als de voorwaarden kloppen. Er zijn geen aankopen of betaalde functies ingericht.
- **App-informatie → Content Rights.** Kies na controle van de gebruiksrechten *Yes, it contains, shows, or accesses third-party content, and I have the necessary rights*. De kaarten, hoogtegegevens en weersverwachtingen zijn inhoud van derden. De keuze geldt ook voor schermafbeeldingen. Bevestig dit zelf.
- **Gebruiksvoorwaarden.** Standaard Apple EULA als er geen eigen licentieovereenkomst gewenst is. Er is geen eigen EULA opgesteld.
- **Toegankelijkheid.** Laat onbewezen claims leeg. Verklaar VoiceOver, grotere tekst en verhoogd contrast pas na een volledige toesteltest van de hoofdhandelingen.

## Bronnen bij de rechtenverklaring

- [OpenStreetMap](https://www.openstreetmap.org/copyright) en [OpenSkiData](https://openskidata.org/#license) leveren kaart- en skigegevens onder ODbL 1.0. Controleer naamsvermelding en beschikbaarheid van de bewerkte gegevens via de [gebiedslijst](https://ski-app.skikaart.workers.dev/data/ski-areas.json).
- [OpenFreeMap](https://openfreemap.org/) levert de ondergrond. Per door de gebruiker gestarte download gelden maximaal 3.000 tegels en 50 MB. Gebruik voor eigen tegelverzoeken maximaal vier gelijktijdige aanvragen en een herkenbare User-Agent. De ingebouwde MapLibre-downloader gebruikt de standaardinstellingen. Skikaart kiest het detail vooraf op geschatte grootte: hoogstens 28 MB en 2.500 vectortegels, naast 12 MB lettertypes. Het reliëf komt van AWS en telt niet mee. De app bewaakt de voortgang met marge. Reeds lopende verzoeken tellen pas mee na ontvangst.
- [Terrarium](https://github.com/tilezen/joerd/blob/master/docs/attribution.md) gebruikt meerdere hoogtebronnen. Bewaard → Bronnen en licenties bevat ook de naamsvermeldingen voor Oostenrijk en Europa en de licentieteksten van de gebundelde kaartsoftware.
- [Open-Meteo](https://open-meteo.com/en/terms) staat privégebruik zonder advertenties of abonnementen toe binnen de gratis limieten. Houd het verbruik onder 600 per minuut, 5.000 per uur en 10.000 per dag. Beoordeel dit opnieuw bij groei. Vermeld de bron, bewerking en CC BY 4.0.

## Al in het concept

- **Prijs en beschikbaarheid.** Gratis voor Nederlandse en Belgische App Store-accounts. Nieuwe regio’s staan uit. Een Nederlands of Belgisch account kan de app in Oostenrijk gebruiken. Een Oostenrijks winkelaccount kan hem daar niet downloaden.
- **App-informatie.** De winkelnaam is Skikaart NL. Op de iPhone heet de app Skikaart. Nederlands, Navigatie en Sport. Nederlandse beschrijving, trefwoorden, subtitel, promotietekst, copyright, [support](https://ski-app.skikaart.workers.dev/support) en privacy. Geen marketing-URL nodig. Acht iPhone- en twee Watch-beelden zijn verwerkt.
- **App Review.** Contact en Engelstalige instructies zijn aanwezig. Geen login, demoaccount of bijlage vereist voor de beschreven test. Blijf bereikbaar en behandel meldingen binnen de toegezegde 24 uur.
- **Leeftijd.** Ja voor berichten en locatie delen. Geen brede verspreiding van gebruikersinhoud volgens de [leeftijdsdefinitie](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions/). Geen openbare feed. Voor privéberichten blijven moderatie, melden en blokkeren relevant. Geen trainingsadvies of medische behandeling. Overige toepasselijke inhoudsvragen nee of geen. Geen Kids-categorie of handmatige leeftijdsverhoging voorgesteld. Apple geeft voor het huidige concept 4+ aan.
- **Export.** De app verklaart ITSAppUsesNonExemptEncryption = false. Bij de vraag naar niet-vrijgestelde encryptie is het antwoord nee. HTTP-verkeer naar externe diensten gebruikt HTTPS via het systeem. Bij een vraag naar eigen of aanvullend geïmplementeerde encryptie-algoritmen past *None of the algorithms mentioned above* zolang alleen systeemencryptie wordt gebruikt.
- **Vrijgave.** Handmatig. Selecteer na de toestelproef de definitieve verwerkte build en beoordeel Apple-waarschuwingen. Toevoegen aan beoordeling, indienen en na goedkeuring uitbrengen zijn afzonderlijke stappen.

[Apple over app-privacy](https://developer.apple.com/app-store/app-privacy-details/) · [Handelaarsstatus](https://developer.apple.com/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements/) · [Richtlijnen voor App Review](https://developer.apple.com/app-store/review/guidelines/)
