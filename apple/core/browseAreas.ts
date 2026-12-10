// iOS-eigen keuze van de gebieden die bij vrij rondkijken (geen actief gebied) op de kaart komen.
// `shared/data/multiArea.ts#areasInView` neemt een gebied alleen mee als zijn middelpunt binnen drie keer
// het kaartbeeld ligt; ingezoomd op de rand van een groot gebied (Königsleiten in de Zillertal Arena)
// verdwenen daardoor alle pistes. De omtrekken in de index zijn te ruw om alleen daarop te gaan (die van
// KitzSki loopt over Königsleiten), dus komt alleen het gebied waar het midden van het beeld in ligt erbij.
import { areasInView } from "../../shared/data/multiArea";
import { nearestArea } from "../../shared/data/skiAreas";
import type { SkiArea } from "../../shared/types";

type Bbox = [number, number, number, number];

/**
 * Zoals `areasInView`, aangevuld met het gebied waar het midden van het kaartbeeld in ligt (volgens
 * `nearestArea`: binnen de omtrek, dichtstbijzijnde middelpunt). Dat gebied komt vooraan.
 */
export function browseAreasInView(areas: SkiArea[], view: Bbox, limit: number, exclude?: string): SkiArea[] {
  const base = areasInView(areas, view, limit, exclude);
  const home = nearestArea(areas, (view[0] + view[2]) / 2, (view[1] + view[3]) / 2);
  if (!home || !home.inside || home.area.id === exclude || base.some((a) => a.id === home.area.id)) {
    return base;
  }
  return [home.area, ...base].slice(0, limit);
}
