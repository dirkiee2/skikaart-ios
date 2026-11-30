/**
 * Een skidag analyseren uit GPS-punten: afdalingen (bergaf), liftritten (bergop),
 * kilometers, hoogtemeters en topsnelheid. Puur rekenwerk, zonder app-code (getest in stats.test.ts).
 */

/** [tijd (ms), lengte, breedte, hoogte (m of null), snelheid (m/s of null), nauwkeurigheid (m of null)] */
export type TrackPoint = [t: number, lon: number, lat: number, alt: number | null, speed: number | null, acc: number | null];

export interface Segment {
  kind: "run" | "lift";
  /** Indexen in de (gefilterde) puntenlijst. */
  from: number;
  to: number;
  startT: number;
  endT: number;
  meters: number;
  /** Hoogteverschil (positief). */
  vertical: number;
  /** Hoogste snelheid in m/s (alleen bij afdalingen). */
  topSpeed: number;
}

export interface DayStats {
  points: TrackPoint[];
  runs: Segment[];
  lifts: Segment[];
  skiMeters: number;
  vertical: number;
  topSpeed: number;
  maxAlt: number | null;
  skiSeconds: number;
  startT: number | null;
  endT: number | null;
}

const R = 6_371_008.8;
const rad = Math.PI / 180;
export function meters(a: TrackPoint, b: TrackPoint): number {
  const x = (b[1] - a[1]) * rad * Math.cos(((a[2] + b[2]) / 2) * rad);
  const y = (b[2] - a[2]) * rad;
  return Math.hypot(x, y) * R;
}

/** Hoger dan dit (m/s, ±130 km/u) is een meetfout. */
const MAX_SPEED = 36;

export function analyzeDay(raw: TrackPoint[], heightsIn?: (number | null)[]): DayStats {
  // 1. Slechte metingen weg: onnauwkeurig, dubbel of onmogelijk snel.
  const pts: TrackPoint[] = [];
  const hs: number[] = [];
  raw.forEach((p, i) => {
    if (p[5] !== null && p[5] > 50) return;
    const h = heightsIn?.[i] ?? p[3];
    if (h === null || !Number.isFinite(h)) return;
    const prev = pts[pts.length - 1];
    if (prev) {
      const dt = (p[0] - prev[0]) / 1000;
      if (dt <= 0) return;
      if (meters(prev, p) / dt > MAX_SPEED * 1.5) return;
    }
    pts.push(p);
    hs.push(h);
  });
  const empty: DayStats = { points: pts, runs: [], lifts: [], skiMeters: 0, vertical: 0, topSpeed: 0, maxAlt: null, skiSeconds: 0, startT: pts[0]?.[0] ?? null, endT: pts[pts.length - 1]?.[0] ?? null };
  if (pts.length < 3) return empty;

  // 2. Hoogte gladstrijken (±20 s) en per punt de trend bepalen (over ±30 s).
  const smooth = hs.map((_, i) => {
    let sum = 0;
    let n = 0;
    for (let k = i; k >= 0 && pts[i][0] - pts[k][0] <= 20_000; k--) (sum += hs[k]), n++;
    for (let k = i + 1; k < pts.length && pts[k][0] - pts[i][0] <= 20_000; k++) (sum += hs[k]), n++;
    return sum / n;
  });
  const label: ("down" | "up" | "idle")[] = pts.map((_, i) => {
    let a = i;
    let b = i;
    while (a > 0 && pts[i][0] - pts[a - 1][0] <= 30_000) a--;
    while (b < pts.length - 1 && pts[b + 1][0] - pts[i][0] <= 30_000) b++;
    const dt = (pts[b][0] - pts[a][0]) / 1000;
    if (dt < 10) return "idle";
    const vz = (smooth[b] - smooth[a]) / dt;
    let dist = 0;
    for (let k = a; k < b; k++) dist += meters(pts[k], pts[k + 1]);
    const vh = dist / dt;
    if (vz < -0.25 && vh > 1.5) return "down";
    if (vz > 0.25) return "up";
    return "idle";
  });

  // 3. Aaneengesloten stukken; korte pauzes (tot 45 s) binnen een afdaling of liftrit horen erbij.
  const segments: Segment[] = [];
  let i = 0;
  while (i < pts.length) {
    if (label[i] === "idle") {
      i++;
      continue;
    }
    const kind = label[i];
    let j = i;
    let k = i + 1;
    while (k < pts.length) {
      if (label[k] === kind) j = k;
      else if (label[k] !== "idle" || pts[k][0] - pts[j][0] > 45_000) break;
      k++;
    }
    let dist = 0;
    let top = 0;
    for (let x = i; x < j; x++) {
      const d = meters(pts[x], pts[x + 1]);
      dist += d;
      const dt = (pts[x + 1][0] - pts[x][0]) / 1000;
      const v = pts[x + 1][4] !== null && pts[x + 1][4]! >= 0 ? pts[x + 1][4]! : dt > 0 ? d / dt : 0;
      if (v < MAX_SPEED) top = Math.max(top, v);
    }
    const vertical = Math.abs(smooth[j] - smooth[i]);
    const seg: Segment = { kind: kind === "down" ? "run" : "lift", from: i, to: j, startT: pts[i][0], endT: pts[j][0], meters: dist, vertical, topSpeed: kind === "down" ? top : 0 };
    if (seg.kind === "run" ? vertical >= 30 && dist >= 150 : vertical >= 40) segments.push(seg);
    i = j + 1;
  }

  const runs = segments.filter((s) => s.kind === "run");
  const lifts = segments.filter((s) => s.kind === "lift");
  return {
    points: pts,
    runs,
    lifts,
    skiMeters: runs.reduce((a, s) => a + s.meters, 0),
    vertical: runs.reduce((a, s) => a + s.vertical, 0),
    topSpeed: runs.reduce((a, s) => Math.max(a, s.topSpeed), 0),
    maxAlt: Math.max(...hs),
    skiSeconds: runs.reduce((a, s) => a + (s.endT - s.startT) / 1000, 0),
    startT: pts[0][0],
    endT: pts[pts.length - 1][0],
  };
}

/** "2 u 15 min", "45 min". */
export function duration(seconds: number): string {
  const m = Math.round(seconds / 60);
  if (m < 60) return `${m} min`;
  return `${Math.floor(m / 60)} u ${m % 60} min`;
}

export const kmh = (ms: number) => `${Math.round(ms * 3.6)} km/u`;
