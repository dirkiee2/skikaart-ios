# Ontwerp: Watch-app met meerdere schermen (2.26.0, alleen TestFlight)

**Waarom.** Snel zien hoe je skiet zonder je iPhone te pakken, met een paar grote cijfers per scherm zoals in Apples Training-app. Nu staat alles op één lang scherm.

**Goedgekeurd op 30 december 2026.** Je draait met de kroon van scherm naar scherm. Tijdens een opname staan de knoppen opzij.

| Scherm | Inhoud | Wanneer |
|---|---|---|
| Afdaling | teller, nummer, afstand, meters omlaag, snelheid nu, hartslag | tijdens een opname. In de lift de laatste afdaling met topsnelheid |
| Vandaag | afstand, afdalingen, meters omlaag, topsnelheid | altijd. Zonder opname staat hier Start skidag |
| Hoogte | hoogte nu en een lijn over de laatste 30 minuten | tijdens een opname, zodra er metingen zijn |
| Hartslag | nu, gemiddeld, hoogste, kcal | met Training op je Watch aan |
| Familie | afspraak, leden, snelbericht | in een groep of met een afspraak |
| Knoppen (opzij) | Pauze, Stop, training, Ververs | tijdens een opname |

**Regels**
- De iPhone blijft meten en sturen. De Watch meet alleen hartslag en verbruik.
- Met de pols omlaag blijven de cijfers gedimd staan. De snelheid nu valt dan weg, want die loopt achter.
- Zijn de cijfers ouder dan een minuut, dan staat erbij van hoe laat ze zijn.
- Geen GPS-spoor naar de Watch: alleen hoogtes per 40 seconden. Familiegegevens komen niet in de systeemcache.
- Hij past ook op kleine Watches en met grote tekst: een scherm dat niet past, scrolt.

**Niet nu:** hartslagzones, zelf schermen kiezen, meten zonder iPhone, App Store.

**Afgewogen.** Eén scherm met kopjes (blijft scrollen), alles naast elkaar vegen (met handschoenen lastig, geen aparte plek voor de knoppen), of verticaal met de kroon en knoppen opzij. Gekozen: het laatste.
