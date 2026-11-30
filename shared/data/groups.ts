// Gekopieerd uit Ski-app/src/data/groups.ts — niet hier aanpassen, maar daar en opnieuw syncen.
import { DIFFICULTY_ORDER, difficultyStyle, type PisteColor } from "../difficulty";
import { MAJOR_LIFT_TYPES } from "../lifts";
import type { LineString, Polygon, Position } from "geojson";
import type { AreaData, LiftFeature, RunConvention, RunFeature, RunProps } from "../types";
import { lineLength } from "./elevation";

export interface RunGroup {
  key: string;
  props: RunProps;
  features: RunFeature[];
  /** Horizontale lengte van alle lijnstukken samen, in meters. */
  length: number;
}

const LISTED_TYPES = new Set(["downhill", "snow_park"]);

/** Een representatief punt van een lijn of vlak (middelste punt of gemiddelde van de ring). */
export function midpoint(geometry: LineString | Polygon): Position {
  if (geometry.type === "LineString") return geometry.coordinates[Math.floor(geometry.coordinates.length / 2)];
  const ring = geometry.coordinates[0];
  const n = ring.length - 1 || 1;
  let x = 0;
  let y = 0;
  for (let i = 0; i < n; i++) {
    x += ring[i][0];
    y += ring[i][1];
  }
  return [x / n, y / n];
}

/** Hoort deze geometrie bij het gebied? Zonder bekende grens rekenen we alles mee. */
export type AreaTest = ((p: Position) => boolean) | null;

function refNumber(ref: string): number {
  const n = parseInt(ref, 10);
  return Number.isFinite(n) ? n : Infinity;
}

const collator = new Intl.Collator("nl", { numeric: true, sensitivity: "base" });

/** Alle segmenten van een piste bij elkaar (op groepssleutel). */
export function groupRuns(data: AreaData): Map<string, RunGroup> {
  const groups = new Map<string, RunGroup>();
  for (const f of data.runs.features) {
    const key = f.properties.group;
    let g = groups.get(key);
    if (!g) {
      g = { key, props: f.properties, features: [], length: 0 };
      groups.set(key, g);
    }
    g.features.push(f);
    if (f.geometry.type === "LineString") g.length += lineLength(f.geometry.coordinates);
  }
  return groups;
}

/** Pistes voor de lijst: afdalingen en funparks met naam of nummer in het gebied, op kleur en nummer. */
export function listedRuns(groups: Map<string, RunGroup>, inArea: AreaTest = null): RunGroup[] {
  const order = (d: string) => {
    const i = DIFFICULTY_ORDER.indexOf(d as never);
    return i === -1 ? 99 : i;
  };
  return [...groups.values()]
    .filter((g) => LISTED_TYPES.has(g.props.pisteType) && g.props.label && g.length > 0)
    .filter((g) => g.features.some((f) => !f.properties.outside && (!inArea || inArea(midpoint(f.geometry)))))
    .sort(
      (a, b) =>
        (a.props.pisteType === "snow_park" ? 1 : 0) - (b.props.pisteType === "snow_park" ? 1 : 0) ||
        order(a.props.difficulty) - order(b.props.difficulty) ||
        refNumber(a.props.ref) - refNumber(b.props.ref) ||
        collator.compare(a.props.label, b.props.label),
    );
}

const LIFT_ORDER = [...MAJOR_LIFT_TYPES, "drag_lift", "t-bar", "j-bar", "platter", "rope_tow", "magic_carpet"];

export function listedLifts(data: AreaData, inArea: AreaTest = null): LiftFeature[] {
  const order = (t: string) => {
    const i = LIFT_ORDER.indexOf(t);
    return i === -1 ? 99 : i;
  };
  return [...data.lifts.features]
    .filter((f) => f.properties.label && !f.properties.outside && (!inArea || inArea(midpoint(f.geometry))))
    .sort((a, b) => order(a.properties.liftType) - order(b.properties.liftType) || collator.compare(a.properties.label, b.properties.label));
}

const norm = (s: string) =>
  s
    .toLowerCase()
    .replace(/ß/g, "ss")
    .replace(/ø/g, "o")
    .replace(/ł/g, "l")
    .replace(/æ/g, "ae")
    .replace(/œ/g, "oe")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[^\p{L}\p{N}]+/gu, " ")
    .trim();

const splitAlphaNum = (s: string) => s.replace(/(\d)([a-z])/g, "$1 $2").replace(/([a-z])(\d)/g, "$1 $2");

/** Score voor zoeken op nummer, naam of soort: exact nummer > nummer begint met > woord begint met > bevat. */
export function matchScore(ref: string, name: string, query: string, extra = ""): number {
  let q = norm(query);
  if (!q) return 0;
  q = q.replace(/^(?:piste|lift)\s+/, "");
  if (!q) return 0;
  const qc = q.replace(/\s+/g, "");

  const refParts = ref
    .split(/[;,/]+/)
    .map(norm)
    .filter(Boolean);
  const n = norm(name);
  const nc = n.replace(/\s+/g, "");
  const x = norm(extra);

  if (refParts.some((r) => r === q || r.replace(/\s+/g, "") === qc)) return 4;
  if (refParts.some((r) => r.startsWith(q) || r.replace(/\s+/g, "").startsWith(qc))) return 3;
  if (n && ` ${n}`.includes(` ${q}`)) return 2;
  if (n && (n.includes(q) || (qc.length >= 2 && nc.includes(qc)))) return 1;
  if (x && q.length >= 3 && ` ${x}`.includes(` ${q}`)) return 1;

  const terms = q.split(" ");
  if (terms.length > 1) {
    const refExpanded = refParts.map(splitAlphaNum).join(" ");
    const matchesRef = (t: string) =>
      refParts.some((r) => r.startsWith(t) || r.replace(/\s+/g, "").startsWith(t)) ||
      (!!refExpanded && ` ${refExpanded}`.includes(` ${t}`));
    const matchesTerm = (t: string) =>
      matchesRef(t) || (!!n && n.includes(t)) || (!!x && t.length >= 3 && ` ${x}`.includes(` ${t}`));
    if (terms.every(matchesTerm)) {
      const hasExactRef = terms.some((t) => refParts.some((r) => r === t || r.replace(/\s+/g, "") === t));
      if (hasExactRef) return 3;
      const allWordStart = terms.every(
        (t) => matchesRef(t) || (!!n && ` ${n}`.includes(` ${t}`)) || (!!x && t.length >= 3 && ` ${x}`.includes(` ${t}`)),
      );
      return allWordStart ? 2 : 1;
    }
  }
  return 0;
}

const COLOR_WORDS: Partial<Record<PisteColor, string>> = {
  green: "groen groene",
  blue: "blauw blauwe",
  red: "rood rode",
  black: "zwart zwarte",
  orange: "oranje skiroute off piste freeride",
};

function runExtra(g: RunGroup, rc: RunConvention = "e"): string {
  const parts: string[] = [];
  if (g.props.pisteType === "snow_park") parts.push("funpark snowpark park");
  const style = difficultyStyle(g.props.difficulty, rc);
  const cw = COLOR_WORDS[style.color];
  if (cw) parts.push(cw);
  if (style.color !== "grey") parts.push(style.label);
  return parts.join(" ");
}

export function filterRuns(runs: RunGroup[], query: string, rc?: RunConvention): RunGroup[] {
  const conv = rc ?? "e";
  return runs
    .map((g) => ({ g, s: matchScore(g.props.ref, g.props.name, query, runExtra(g, conv)) }))
    .filter((x) => x.s > 0)
    .sort((a, b) => b.s - a.s)
    .map((x) => x.g);
}

export function filterLifts(lifts: LiftFeature[], query: string): LiftFeature[] {
  return lifts
    .map((f) => ({ f, s: matchScore(f.properties.ref, f.properties.name, query) }))
    .filter((x) => x.s > 0)
    .sort((a, b) => b.s - a.s)
    .map((x) => x.f);
}
