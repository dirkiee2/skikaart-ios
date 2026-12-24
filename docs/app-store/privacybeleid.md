# Privacybeleid Skikaart

Geldig vanaf 24 december 2026

## Wie zijn wij

De Skikaart is een app van Dirk van Duijvenbode. Vragen over privacy stuur je naar dirkvanduijvenbode48@gmail.com.
Wij zijn verantwoordelijk voor de gegevens die de app naar onze eigen server stuurt (zie *Familiegroep*).

## Wat blijft op je iPhone

Deze gegevens blijven op je iPhone en sturen wij nergens naartoe:

- je GPS-sporen, ook als je ze uit FIT, GPX of Slopes importeert. Uit een FIT-bestand halen we alleen tijd, positie, hoogte, snelheid en GPS-nauwkeurigheid. Hartslag en serienummer bewaren we niet;
- je terugpunt per gebied, je favoriete skigebieden en plekken, recent bekeken gebieden en je kaartinstellingen;
- offline bewaarde kaartgebieden;
- de vragen die je stelt aan *Vraag de berg*. De app verwerkt die op je iPhone met lokale zoekregels en, waar beschikbaar, Apple Intelligence.

Je locatie gebruikt de app om je plek op de kaart te tonen en je skidag op te nemen. Na het starten van je skidag blijft de opname ook met een vergrendeld scherm actief. Deel je zelf iets via het deelmenu, bijvoorbeeld een link naar een plek, dan bepaal jij met wie.

Als je het SOS-scherm opent, toont de app alleen recente metingen. Je kunt zelf een meting delen. Het openen van het scherm start geen oproep en verstuurt geen positie naar hulpdiensten. Kies je voor bellen, dan handelt de telefoon de oproep af. Eventuele locatiedeling met de familie tijdens een opname blijft werken volgens je eerdere keuze.

## Apple Watch

Je iPhone maakt de opname. Als je Skikaart op een gekoppelde Apple Watch gebruikt, deelt de iPhone de opnamestatus, de instelling voor live delen, dagcijfers en het tijdstip van de laatste meting met dat horloge. Het GPS-spoor blijft op de iPhone. De Watch kan snelheid en hoogte tonen. Bij een directe verbinding kan het horloge ook de afspraak van vandaag, namen van groepsleden, meetmomenten, afstanden en windrichtingen tonen. Deze groepsgegevens worden op de Watch niet blijvend opgeslagen. Je kunt je reactie of een snelbericht via de iPhone doorgeven aan de familiegroep. De uitnodigingscode en de precieze coördinaten gaan niet naar het horloge.

## Familiegroep

De familiegroep is optioneel. Doe je mee, dan bewaart onze server (op Cloudflare) per groep:

- de naam die je opgeeft, je lid-ID en een onomkeerbare hash van je toegangscode (de code zelf staat alleen op je iPhone);
- je laatste positie wanneer je die één keer deelt of tijdens een skidag live delen aanzet. De server geeft de positie en de bijbehorende locatiemelding maximaal 12 uur door. De opruimtaak wist ze daarna binnen enkele uren. Een al ontvangen melding kan op een telefoon blijven staan;
- wat je zelf deelt: een ontmoetingspunt, planningsitems, een gedeelde plek met een kort bericht, en de meldingen daarover aan de andere leden.

Alleen leden van jouw groep zien deze gegevens. Om lid te worden heb je de actuele uitnodigingscode nodig. De beheerder kan die vernieuwen. Bij verwijdering van een lid verandert de code automatisch.

Een snelbericht deelt geen locatie. Alleen het laatste bericht per lid is maximaal 30 minuten zichtbaar. De opruimtaak wist het daarna binnen enkele uren. Je reactie op een afspraak blijft bij die afspraak tot je de reactie intrekt, de groep verlaat of iemand de afspraak vervangt of wist.
We gebruiken de gegevens alleen om de familiefunctie te laten werken. We verkopen ze niet en delen ze niet met anderen.

Cloudflare kan bij verzoeken aan onze server technische gegevens vastleggen, zoals je IP-adres, het tijdstip en het opgevraagde adres met de groepscode. Deze logs worden maximaal 7 dagen bewaard en gebruiken we alleen om storingen en misbruik te onderzoeken.

Je iPhone berekent afstanden uit locaties die al beschikbaar zijn. Met *Afstanden bijwerken* vraag je eenmalig je locatie op. Dit zet live delen niet aan. Een route naar een groepslid gebruikt diens laatste meting en is niet beschikbaar als deellink.

Per afspraak kun je een lokale melding aanzetten voor groepsleden die hebben toegezegd en een recente locatie delen binnen 200 meter. De melding kan hun naam op je toegangsscherm tonen. De keuze blijft alleen in het geheugen van de app en vervalt bij een nieuwe afspraak, bij vertrek uit de groep of uiterlijk 30 minuten na de afspraak. De controle gebruikt de bestaande groepsgegevens tijdens gebruik van de app of de opname van een skidag.

**Blokkeren.** Als je iemand blokkeert, bewaart de server het lid-ID van die persoon bij jouw lidmaatschap. Na verversen ontvangen jullie elkaars profiel, positie, berichten, afspraken en planning niet meer. Andere groepsleden blijven die bijdragen zien. Eerder ontvangen gegevens en meldingen kunnen op apparaten blijven staan. De server wist de blokkade bij deblokkeren, vertrek van een van beide leden of verwijdering van de groep. Na deblokkeren kunnen ook eerdere bijdragen weer zichtbaar worden. De blokkade geldt niet voor een nieuw lidmaatschap. De server controleert nieuwe teksten met een woordenlijst op beledigingen en bedreigingen. Dit filter kan fouten maken.

**Wissen.** Met *Familie › Groep verlaten* wis je je naam, positie, ontmoetingspunten, planningsitems en meldingen van de server.
Haalt de beheerder je uit de groep, dan worden je gegevens op dezelfde manier gewist.
Om een herhaald verzoek om te vertrekken te kunnen bevestigen, bewaren we alleen je lid-ID, de hash van je toegangstoken en het tijdstip van vertrek in een apart register. Na 30 dagen worden ze bij de eerstvolgende opruimronde gewist.
Vertrekt het laatste lid, dan wordt de hele groep gewist. Een groep die 30 dagen niet wordt gebruikt, wordt ook helemaal gewist.
*Locatie delen* kun je altijd uitzetten in het scherm *Familie*.

**Melden.** Gedraagt iemand in je groep zich ongewenst, veeg het lid dan in *Familie* naar links en kies *Meld*. De beheerder kan ook *Verwijder* kiezen.
Een melding gaat per e-mail naar ons, met de groepscode en het lid. We bekijken hem binnen 24 uur en kunnen het lid of zijn inhoud verwijderen.

Als je zelf een e-mail stuurt, ontvangen we je e-mailadres, de inhoud van je bericht en eventuele bijlagen. We gebruiken die om je vraag te beantwoorden of een melding te onderzoeken. Stuur geen uitnodigingscode of GPS-spoor mee. Voor inzage, correctie of verwijdering kun je ons mailen. Je kunt ook een klacht indienen bij de Autoriteit Persoonsgegevens.

## Diensten van derden

Voor kaarten, hoogtes en weer haalt de app gegevens op bij:

- OpenFreeMap (kaarttegels en plaatsnamen);
- Amazon Web Services (hoogtetegels);
- Open-Meteo (weer voor het skigebied);
- unpkg en jsDelivr (software voor de webweergave en oudere versies van de 3D-kaart).

Deze diensten zien je IP-adres. Uit de opgevraagde kaartdelen kan de aanbieder afleiden welk gebied je bekijkt. De app stuurt je GPS-spoor niet naar deze diensten.
Kaartgegevens © OpenStreetMap-bijdragers, pistes en liften via OpenSkiMap.

Vanaf iOS-versie 2.22 zit de software voor de 3D-gebiedskaart in de app. De kaarttegels en de 3D-weergave van een afdaling hebben nog steeds internet nodig. Voor het weer vraagt de app de coördinaten van het skigebied op. Open-Meteo kan het IP-adres en de opgevraagde coördinaten voor technisch onderhoud, foutopsporing en misbruikpreventie loggen. Volgens Open-Meteo koppelt het deze gegevens niet aan gebruikersidentiteiten en verwijdert het de logs na 90 dagen.

## Geen tracking of advertenties

De Skikaart bevat geen advertenties, geen analysesoftware en geen tracking. Je hebt geen account nodig.

## Je rechten

Je hebt recht op inzage, correctie en verwijdering van je gegevens, en op bezwaar tegen het gebruik ervan. De snelste manier om je
familiegegevens te wissen is *Groep verlaten*. Lukt dat niet, mail dan dirkvanduijvenbode48@gmail.com. Stuur geen uitnodigingscode of QR-code mee. We reageren binnen
30 dagen. Ben je het niet met ons eens, dan kun je een klacht indienen bij de Autoriteit Persoonsgegevens.

## Wijzigingen

Verandert de app de manier waarop hij met gegevens omgaat, dan passen we dit beleid aan en vermelden we de nieuwe ingangsdatum bovenaan.
