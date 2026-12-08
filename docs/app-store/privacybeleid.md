<!--
Concept voor https://ski-app.skikaart.workers.dev/privacy (Task 2).
Publiceer pas als:
  1. de velden [IN TE VULLEN] zijn ingevuld;
  2. de backendfix uit Task 3 live staat. Dat is de fix waardoor *Groep verlaten* ook je ontmoetingspunten, planningsitems en meldingen wist.
Bron voor alle beweringen: docs/app-store/gegevensinventaris.md.
-->

# Privacybeleid Skikaart

Ingangsdatum: [IN TE VULLEN, bijv. de dag van publicatie]

## Wie zijn wij

De Skikaart is een app van [IN TE VULLEN: naam]. Vragen over privacy stuur je naar [IN TE VULLEN: e-mailadres].
Wij zijn verantwoordelijk voor de gegevens die de app naar onze eigen server stuurt (zie *Familiegroep*).

## Wat blijft op je iPhone

Deze gegevens blijven op je iPhone en sturen wij nergens naartoe:

- je skidagen en GPS-sporen, ook geïmporteerde `.gpx`- en `.slopes`-bestanden;
- je favoriete skigebieden en plekken, recent bekeken gebieden en je kaartinstellingen;
- offline bewaarde kaartgebieden;
- de vragen die je stelt aan *Vraag de berg*. Die worden op je iPhone verwerkt door Apple Intelligence.

Je locatie gebruikt de app om je plek op de kaart te tonen en je skidag op te nemen. Met de toestemming *Altijd* gaat de opname door
als je telefoon in je zak zit. Deel je zelf iets via het deelmenu, bijvoorbeeld een link naar een plek, dan bepaal jij met wie.

## Familiegroep

De familiegroep is optioneel. Doe je mee, dan bewaart onze server (op Cloudflare) per groep:

- de naam die je opgeeft, je lid-ID en een onomkeerbare hash van je toegangscode (de code zelf staat alleen op je iPhone);
- **alleen als je *Locatie delen* aanzet:** je laatste positie tijdens een skidag. De andere leden zien die positie hooguit 12 uur;
  daarna wordt hij binnen enkele uren gewist;
- wat je zelf deelt: een ontmoetingspunt, planningsitems, een gedeelde plek met een kort bericht, en de meldingen daarover aan de andere leden.

Alleen leden van jouw groep zien deze gegevens. Om lid te worden heb je de groepscode nodig.
We gebruiken de gegevens alleen om de familiefunctie te laten werken. We verkopen ze niet en delen ze niet met anderen.

**Wissen.** Met *Familie › Groep verlaten* wis je je naam, positie, ontmoetingspunten, planningsitems en meldingen van de server.
Vertrekt het laatste lid, dan wordt de hele groep gewist. Een groep die 30 dagen niet wordt gebruikt, wordt ook helemaal gewist.
*Locatie delen* kun je altijd uitzetten in het scherm *Familie*.

## Diensten van derden

Voor kaarten, hoogtes en weer haalt de app gegevens op bij:

- OpenFreeMap (kaarttegels en plaatsnamen);
- Amazon Web Services (hoogtetegels);
- Open-Meteo (weer voor het skigebied);
- unpkg en jsDelivr (software voor de 3D-weergave).

Deze diensten zien je IP-adres en welk kaartgebied of skigebied je bekijkt, maar niet je eigen locatie.
Kaartgegevens © OpenStreetMap-bijdragers, pistes en liften via OpenSkiMap.

## Geen tracking of advertenties

De Skikaart bevat geen advertenties, geen analysesoftware en geen tracking. Je hebt geen account nodig.

## Je rechten

Je hebt recht op inzage, correctie en verwijdering van je gegevens, en op bezwaar tegen het gebruik ervan. De snelste manier om je
familiegegevens te wissen is *Groep verlaten*. Lukt dat niet, mail dan [IN TE VULLEN: e-mailadres] met je groepscode. We reageren binnen
30 dagen. Ben je het niet met ons eens, dan kun je een klacht indienen bij de Autoriteit Persoonsgegevens.

## Wijzigingen

Verandert de app de manier waarop hij met gegevens omgaat, dan passen we dit beleid aan en vermelden we de nieuwe ingangsdatum bovenaan.
