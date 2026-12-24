# Hartslag en verbruik uit Apple Gezondheid

**Doel.** Bij een skidag de hartslag en actieve calorieën zien. Alleen voor de eigenaar in TestFlight, versie 2.24.0. De winkelversie blijft 2.23.0.

**Buiten de taak.** Trainingen wegschrijven, een training starten vanuit de Watch-app, hartslagzones, live hartslag, records en delen.

## Aanpakken

| Aanpak | Afweging |
|---|---|
| **Alleen lezen op de iPhone (gekozen)** | Werkt ook voor oudere en geïmporteerde dagen en met elke bron die naar Gezondheid schrijft. Zonder training op de Watch zijn er weinig metingen. |
| Training starten vanuit de Watch-app | Meet om de paar seconden en kan live. Kost batterij, vraagt extra rechten en kan dubbele trainingen geven. |
| Hartslag uit FIT-bestanden | Werkt alleen voor geïmporteerde Garmin-dagen. |

## Keuzes

- De code staat op `claude/apple-gezondheid` en gaat niet naar `main` zolang 2.23.0 loopt.
- De cijfers blijven in het geheugen. De map met skidagen gaat mee in de reservekopie, daarom komen ze niet in het dagbestand.
- iOS vertelt niet of lezen is geweigerd. Zonder metingen legt de app uit waar je de toegang controleert.
- iOS 27 vraagt of je de laatste 30 dagen of alles deelt. De app legt uit dat oudere skidagen alles nodig hebben.
- Het gemiddelde telt elk tijdvak van vijf minuten even zwaar, zodat een training met veel metingen de dag niet vertekent.
- De zwaarste afdaling verschijnt vanaf twee afdalingen met elk minstens drie halve minuten met metingen.
