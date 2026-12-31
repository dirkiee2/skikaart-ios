# Ontwerp: overzicht na elke afdaling op de Watch (2.27.0, alleen TestFlight)

**Waarom.** In de lift meteen zien hoe de afdaling ging, zonder je iPhone te pakken.

**Goedgekeurd op 31 december 2026.** Na elke afdaling een korte trilling en op het scherm Afdaling:

> **Piste 26** · rood
> 2,1 km · 412 m omlaag
> 58 km/u top · 34 gemiddeld
> 4:12 min · hartslag 128

**Regels**
- Herkent de app de piste niet zeker (minder dan 0,45, dezelfde grens als bij afvinken) of heeft die geen naam of nummer, dan staat er "Afdaling 5".
- Een afdaling is klaar als er een minuut geen afdaling meer is gemeten, als er anderhalve minuut niets is gemeten, of bij een pauze.
- Eén trilling per afdaling. Niet bij het openen van de app, niet als alleen de naam later komt en niet als de afdaling langer dan 5 minuten geleden is.
- Bij de trilling springt de Watch naar het overzicht, behalve als de knoppen in beeld staan.
- De hartslag is het gemiddelde tijdens deze afdaling en blijft op de Watch. Zonder training of met te weinig metingen staat er geen hartslag.
- Met de pols omlaag trilt de Watch alleen tijdens een training. Apple vraagt daarvoor ook de achtergrondinstelling voor geluid.
- De iPhone herkent de piste ook met het scherm uit, één keer per afdaling.

**Niet nu:** lijst met alle afdalingen van vandaag, App Store.

**Afgewogen.** Een melding vanaf de iPhone (komt niet door als je iPhone open is en verdwijnt daarna), een apart venster (moet je met handschoenen wegtikken), of het bestaande scherm Afdaling. Gekozen: het laatste.
