// Gekopieerd uit Ski-app/src/types.ts — niet hier aanpassen, maar daar en opnieuw syncen.
import type { Feature, FeatureCollection, LineString, Point, Polygon } from "geojson";

/** Pistekleur-conventie van een skigebied: Europa, Noord-Amerika of Japan. */
export type RunConvention = "e" | "n" | "j";

export type Difficulty =
  | "novice"
  | "easy"
  | "intermediate"
  | "advanced"
  | "expert"
  | "freeride"
  | "extreme"
  | "other";

/** Eén regel uit public/data/ski-areas.json (zie scripts/build-ski-area-index.mjs). */
export interface SkiArea {
  id: string;
  n: string;
  c: string;
  r: string;
  l: string[];
  p: [number, number];
  b: [number, number, number, number];
  rc: RunConvention;
  km: number;
  runs: Partial<Record<Difficulty, [count: number, km: number]>>;
  lifts: number;
  lt: Record<string, number>;
  top?: number;
  bot?: number;
  w?: string;
}

export interface SkiAreaIndex {
  version: number;
  generated: string;
  attribution: string;
  areas: SkiArea[];
}

export type PisteType = "downhill" | "connection" | "snow_park" | "nordic" | "sled" | "skitour";

export interface RunProps {
  kind: "run";
  id: string;
  /** Segmenten met dezelfde naam/nummer en kleur horen bij één piste. */
  group: string;
  pisteType: PisteType;
  difficulty: Difficulty | "unknown";
  name: string;
  ref: string;
  /** Label op de kaart: nummer en/of naam. */
  label: string;
  isArea: boolean;
  groomed: string;
  lit: boolean;
  /** Ligt in de buurt maar hoort bij geen skigebied: wel op de kaart, niet in de lijsten. */
  outside?: boolean;
  /** Alleen in de samengevoegde kaartlaag (zie data/multiArea.ts). */
  area?: string;
  selKey?: string;
  color?: string;
}

export interface LiftProps {
  kind: "lift";
  id: string;
  liftType: string;
  name: string;
  ref: string;
  label: string;
  occupancy: number | null;
  capacity: number | null;
  /** Ritduur in minuten. */
  duration: number | null;
  heating: boolean;
  bubble: boolean;
  detachable: boolean;
  outside?: boolean;
  area?: string;
  selKey?: string;
}

export interface StationProps {
  kind: "station";
  id: string;
  name: string;
}

export type RunFeature = Feature<LineString | Polygon, RunProps>;
export type LiftFeature = Feature<LineString, LiftProps>;
export type StationFeature = Feature<Point, StationProps>;

export interface AreaData {
  /** "openskimap": vooraf berekend per gebied (precies de pistes van het gebied); "osm": live via Overpass. */
  source?: "openskimap" | "osm";
  runs: FeatureCollection<LineString | Polygon, RunProps>;
  lifts: FeatureCollection<LineString, LiftProps>;
  stations: FeatureCollection<Point, StationProps>;
}
