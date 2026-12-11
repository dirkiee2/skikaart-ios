# Pistekiezer: kaartjes op nabijheid

## Waarom

De pistekiezer zette de kaartjes in de volgorde van de Pistes-tab (soort, dan pistenummer). Wie een piste
aantikt, wil met vegen snel de pistes eromheen bekijken en zo door het gebied gaan. De kaartjes naast de
aangetikte piste moeten dus de dichtstbijzijnde pistes zijn.

## Keuze

Drie volgordes overwogen:

1. Aangetikte piste vooraan, de rest op afstand. Simpel, maar de kaart springt heen en weer rond het punt.
2. **Gekozen:** aangetikte piste in het midden, pistes ten westen links en ten oosten rechts, elk oplopend op
   afstand. Vegen gaat dezelfde kant op als de kaart en de directe buren zijn de dichtstbijzijnde pistes.
3. Een route: elke volgende piste is de dichtstbijzijnde bij de vorige. Vloeiend, maar minder voorspelbaar.

## Ontwerp

- Positie van een piste: `RunSummary.midpoint` (lengte, breedte), dat er al is. Afstand: platte benadering
  met de lengtegraad geschaald op `cos(breedte)` van de aangetikte piste. Dat is genoeg voor één skigebied.
- West/oost op het verschil in lengtegraad ten opzichte van de aangetikte piste; precies gelijk telt als oost.
- Volgorde: `[verste west … dichtste west, aangetikt, dichtste oost … verste oost]`. Gelijke afstand: de
  volgorde van de Pistes-tab beslist.
- Kleur- en geskied-filter werken als voorheen: alleen gefilterde pistes, plus de aangetikte piste als die
  buiten het filter valt (dan met filtermelding).
- Piste zonder positie: achteraan. Aangetikte piste zonder positie: vooraan, de rest in de Pistes-tab-volgorde.
- Een tik op een piste op de kaart bouwt de volgorde opnieuw op rond die piste, ook als de kiezer al open
  is. Vegen, een tik op een kaartje en terugkomen uit de pistedetails houden de volgorde vast.

Eigen keuzes (bij te sturen): de platte afstandsbenadering, oost bij gelijke lengtegraad, en opnieuw opbouwen
bij een kaarttik terwijl de kiezer open is.

## Aanvulling: pistes als vlak

Van de pistes staat een deel in de kaartgegevens als vlak (omtrek) in plaats van als lijn; in de Zillertal Arena
19 van de 105. Die kregen alleen een gloed: geen dimmen van de rest, geen label. Nu krijgen ze dezelfde
behandeling als lijnen, zonder de volkleurende lijn (die zou rond de omtrek lopen): de andere pistes dimmen
en het label met lijntje staat bij het hoogste punt van de omtrek. Kaartjes, label en details tonen bij een
vlak dat hoogste punt als starthoogte; het eerste punt van de omtrek is willekeurig.
