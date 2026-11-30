// Gekopieerd uit Ski-app/src/data/multiArea.ts — niet hier aanpassen, maar daar en opnieuw syncen.
import { difficultyHex } from "../difficulty";
import type { AreaData, LiftFeature, RunFeature, SkiArea, StationFeature } from "../types";

/**
 * Voegt de pistes en liften van meerdere skigebieden samen tot één kaartlaag. Elk stuk
 * onthoudt bij welk gebied het hoort (`area`), krijgt een unieke selectiesleutel (`selKey`)
 * en de kleur volgens de conventie van zijn eigen gebied (`color`). Stukken die in meer
 * gebieden voorkomen (of losse stukken die bij elk buurgebied meekomen) tellen één keer;
 * het eerst genoemde gebied wint, dus geef het gekozen gebied als eerste mee.
 */
export function mergeAreaData(entries: { area: SkiArea; data: AreaData }[]): AreaData {
  const runs: RunFeature[] = [];
  const lifts: LiftFeature[] = [];
  const stations: StationFeature[] = [];
  const seen = new Set<string>();
  for (const { area, data } of entries) {
    for (const f of data.runs.features) {
      const key = `r${f.properties.id}`;
      if (seen.has(key)) continue;
      seen.add(key);
      runs.push({
        ...f,
        properties: {
          ...f.properties,
          area: area.id,
          selKey: `${area.id}|${f.properties.group}`,
          color: difficultyHex(f.properties.difficulty, area.rc),
        },
      });
    }
    for (const f of data.lifts.features) {
      const key = `l${f.properties.id}`;
      if (seen.has(key)) continue;
      seen.add(key);
      lifts.push({ ...f, properties: { ...f.properties, area: area.id, selKey: `${area.id}|${f.properties.id}` } });
    }
    for (const f of data.stations.features) {
      const key = `s${f.properties.id}`;
      if (seen.has(key)) continue;
      seen.add(key);
      stations.push({ ...f });
    }
  }
  // Numerieke id's zijn nodig voor MapLibre; ze moeten uniek zijn binnen de samengevoegde laag.
  runs.forEach((f, i) => (f.id = i + 1));
  lifts.forEach((f, i) => (f.id = i + 1));
  stations.forEach((f, i) => (f.id = i + 1));
  return {
    runs: { type: "FeatureCollection", features: runs },
    lifts: { type: "FeatureCollection", features: lifts },
    stations: { type: "FeatureCollection", features: stations },
  };
}

type Bbox = [number, number, number, number];

export function bboxIntersects(a: Bbox, b: Bbox): boolean {
  return a[0] <= b[2] && a[2] >= b[0] && a[1] <= b[3] && a[3] >= b[1];
}

export function expandBbox(b: Bbox, factor: number): Bbox {
  const dx = ((b[2] - b[0]) * (factor - 1)) / 2;
  const dy = ((b[3] - b[1]) * (factor - 1)) / 2;
  return [b[0] - dx, b[1] - dy, b[2] + dx, b[3] + dy];
}

const inBbox = ([x, y]: [number, number], b: Bbox) => x >= b[0] && x <= b[2] && y >= b[1] && y <= b[3];

/**
 * Skigebieden in beeld, grootste eerst. Het middelpunt moet in de buurt van het beeld liggen
 * (beeld x3): anders telt een reus als Dolomiti Superski overal in de Alpen mee.
 */
export function areasInView(areas: SkiArea[], view: Bbox, limit: number, exclude?: string): SkiArea[] {
  const near = expandBbox(view, 3);
  return areas
    .filter((a) => a.id !== exclude && bboxIntersects(a.b, view) && inBbox(a.p, near))
    .sort((a, b) => b.km - a.km)
    .slice(0, limit);
}

/** Gebieden in de buurt van een gekozen gebied (hooguit `maxKm` tussen de middelpunten), grootste eerst. */
export function nearbyAreas(areas: SkiArea[], of: SkiArea, limit: number, maxKm = 25): SkiArea[] {
  const cos = Math.cos((of.p[1] * Math.PI) / 180);
  const km = (a: SkiArea) => Math.hypot((a.p[0] - of.p[0]) * 111.32 * cos, (a.p[1] - of.p[1]) * 111.32);
  return areas
    .filter((a) => a.id !== of.id)
    .map((a) => ({ a, d: km(a) }))
    .filter((x) => x.d <= maxKm)
    .sort((x, y) => y.a.km - x.a.km)
    .slice(0, limit)
    .map((x) => x.a);
}
