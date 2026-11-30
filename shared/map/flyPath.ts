// Gekopieerd uit Ski-app/src/map/flyPath.ts — niet hier aanpassen, maar daar en opnieuw syncen.
import type { Position } from "geojson";

/** Hoeveel hoger het 3D-terrein getekend wordt dan in werkelijkheid. */
export const TERRAIN_EXAGGERATION = 1.3;

export interface FlightKey {
  /** Afstand langs de piste (m) waar dit beeld bij hoort. */
  dist: number;
  cam: [number, number];
  /** Hoogte van de camera in kaartmeters (dus mét overdrijving van het terrein). */
  camAlt: number;
  target: [number, number];
  targetAlt: number;
  /** Hoe ver vóór de stip de camera kijkt (m). */
  ahead: number;
}

interface Series {
  points: Position[];
  distances: number[];
}

const R = 6_371_008.8;
const toRad = Math.PI / 180;

/** Punt op `meters` afstand in kompasrichting `bearing` (graden). */
export function destination([lon, lat]: Position, bearing: number, meters: number): [number, number] {
  const d = meters / R;
  const b = bearing * toRad;
  const la1 = lat * toRad;
  const lo1 = lon * toRad;
  const la2 = Math.asin(Math.sin(la1) * Math.cos(d) + Math.cos(la1) * Math.sin(d) * Math.cos(b));
  const lo2 = lo1 + Math.atan2(Math.sin(b) * Math.sin(d) * Math.cos(la1), Math.cos(d) - Math.sin(la1) * Math.sin(la2));
  return [lo2 / toRad, la2 / toRad];
}

export function bearing(a: Position, b: Position): number {
  const y = Math.sin((b[0] - a[0]) * toRad) * Math.cos(b[1] * toRad);
  const x = Math.cos(a[1] * toRad) * Math.sin(b[1] * toRad) - Math.sin(a[1] * toRad) * Math.cos(b[1] * toRad) * Math.cos((b[0] - a[0]) * toRad);
  return (Math.atan2(y, x) / toRad + 360) % 360;
}

/** Punt op afstand `dist` langs de piste; vóór de start verlengen we de eerste richting naar achteren. */
export function pointAt(s: Series, dist: number): [number, number] {
  const total = s.distances[s.distances.length - 1];
  if (dist <= 0) {
    const ahead = pointAt(s, Math.min(total, 150));
    const start = s.points[0];
    return dist === 0 ? [start[0], start[1]] : destination(start, (bearing(start, ahead) + 180) % 360, -dist);
  }
  if (dist >= total) {
    const last = s.points[s.points.length - 1];
    return [last[0], last[1]];
  }
  let i = s.distances.findIndex((d) => d >= dist);
  if (i <= 0) i = 1;
  const f = (dist - s.distances[i - 1]) / Math.max(1e-6, s.distances[i] - s.distances[i - 1]);
  const a = s.points[i - 1];
  const b = s.points[i];
  return [a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f];
}

const lerp = (a: number, b: number, f: number) => a + (b - a) * f;

/** Verschil tussen twee kompasrichtingen, 0–180°. */
const angleBetween = (a: number, b: number) => Math.abs(((a - b + 540) % 360) - 180);

/**
 * Plant de vlucht: om de `step` meter een camerapositie achter en boven de skiër, gericht op
 * een punt vlak vóór hem. Zo staat de stip altijd midden in beeld, ook in bochten (een telefoon
 * in staande stand kijkt maar ±9° opzij). De camera blijft boven de eigen grond én zo hoog dat
 * de zichtlijn naar de stip over elk tussenliggend terrein (bergkam, bolling) heen gaat.
 */
export async function planFlight(
  s: Series,
  groundHeight: (lon: number, lat: number) => Promise<number>,
  { back = 450, ahead = 30, clearance = 140, step = 40, exaggeration = TERRAIN_EXAGGERATION, samples = 14, margin = 30, smooth = 200, maxSide = 3 } = {},
): Promise<FlightKey[]> {
  const total = s.distances[s.distances.length - 1];
  const keys: FlightKey[] = [];
  const h = async (p: [number, number]) => (await groundHeight(p[0], p[1])) * exaggeration;
  for (let dist = 0; ; dist = Math.min(total, dist + step)) {
    // Gemiddelde van punten rond de plek achter de skiër: vloeiender door de bochten.
    const behind: [number, number][] = [];
    for (let o = -smooth; o <= smooth; o += smooth / 4) behind.push(pointAt(s, Math.min(dist, dist - back + o)));
    const cam: [number, number] = [behind.reduce((a, p) => a + p[0], 0) / behind.length, behind.reduce((a, p) => a + p[1], 0) / behind.length];
    // Kijk iets vóór de stip, maar nooit zo ver opzij dat de stip uit beeld raakt (haarspeldbochten).
    const dot = pointAt(s, dist);
    let target = dot;
    let used = 0;
    for (const a of [ahead, ahead / 2, ahead / 4]) {
      const t = pointAt(s, Math.min(total, dist + a));
      if (angleBetween(bearing(cam, dot), bearing(cam, t)) <= maxSide) {
        target = t;
        used = a;
        break;
      }
    }
    const targetAlt = await h(target);
    let camAlt = Math.max(await h(cam), targetAlt) + clearance;
    // Zichtlijn: op elk tussenpunt moet de lijn camera→doel minstens `margin` m boven het terrein lopen.
    // Het laatste stuk vlak bij de stip slaan we over: daar ligt de piste zelf.
    for (let k = 1; k <= samples; k++) {
      const f = (0.9 * k) / samples;
      const terrain = await h([lerp(cam[0], target[0], f), lerp(cam[1], target[1], f)]);
      const needed = (terrain + margin - targetAlt * f) / (1 - f);
      if (needed > camAlt) camAlt = needed;
    }
    keys.push({ dist, cam, camAlt, target, targetAlt, ahead: used });
    if (dist >= total) break;
  }
  // Hoogte glad maken: eerst het maximum in de buurt (nooit lager dan nodig), dan middelen.
  const needed = keys.map((k) => k.camAlt);
  const maxed = needed.map((_, i) => Math.max(...needed.slice(Math.max(0, i - 2), i + 3)));
  keys.forEach((k, i) => {
    const win = maxed.slice(Math.max(0, i - 2), i + 3);
    k.camAlt = Math.max(win.reduce((a, b) => a + b, 0) / win.length, needed[i]);
  });
  return keys;
}

/**
 * Camera en doel op afstand `dist`, tussen twee geplande punten in. Met de piste erbij ligt het
 * doel precies op de piste (niet op een rechte lijn tussen twee geplande doelen), zodat de stip
 * ook in een bocht tussen twee planpunten midden in beeld blijft.
 */
export function frameAt(keys: FlightKey[], dist: number, s?: Series): FlightKey {
  let i = keys.findIndex((k) => k.dist >= dist);
  if (i < 0) return keys[keys.length - 1];
  if (i === 0) return keys[0];
  const a = keys[i - 1];
  const b = keys[i];
  const f = (dist - a.dist) / Math.max(1e-6, b.dist - a.dist);
  return {
    dist,
    cam: [lerp(a.cam[0], b.cam[0], f), lerp(a.cam[1], b.cam[1], f)],
    camAlt: lerp(a.camAlt, b.camAlt, f),
    target: s
      ? pointAt(s, Math.min(s.distances[s.distances.length - 1], dist + lerp(a.ahead, b.ahead, f)))
      : [lerp(a.target[0], b.target[0], f), lerp(a.target[1], b.target[1], f)],
    targetAlt: lerp(a.targetAlt, b.targetAlt, f),
    ahead: lerp(a.ahead, b.ahead, f),
  };
}
