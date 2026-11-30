// Gekopieerd uit Ski-app/src/data/elevation.ts — niet hier aanpassen, maar daar en opnieuw syncen.
import type { Position } from "geojson";

/** Open hoogtemodel (Mapzen/AWS Terrain Tiles), Terrarium-codering. */
export const DEM_TILE_URL = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png";
/** Zoom 12 geeft ~25–35 m per pixel in de Alpen: genoeg voor piste-statistieken. */
export const DEM_ZOOM = 12;
const TILE = 256;

export function decodeTerrarium(r: number, g: number, b: number): number {
  return r * 256 + g + b / 256 - 32768;
}

export function rgbaToHeights(rgba: Uint8ClampedArray | Uint8Array): Float32Array {
  const out = new Float32Array(rgba.length / 4);
  for (let i = 0, j = 0; i < rgba.length; i += 4, j++) out[j] = decodeTerrarium(rgba[i], rgba[i + 1], rgba[i + 2]);
  return out;
}

export type TileLoader = (z: number, x: number, y: number) => Promise<Float32Array>;

export function lonLatToWorldPixel(lon: number, lat: number, z: number): [number, number] {
  const scale = TILE * 2 ** z;
  const x = ((lon + 180) / 360) * scale;
  const rad = (lat * Math.PI) / 180;
  const y = ((1 - Math.log(Math.tan(rad) + 1 / Math.cos(rad)) / Math.PI) / 2) * scale;
  return [x, y];
}

/** Leest hoogtes uit DEM-tegels, met een cache per tegel. */
export class DemSampler {
  private tiles = new Map<string, Promise<Float32Array>>();
  private loadTile: TileLoader;
  private zoom: number;

  constructor(loadTile: TileLoader, zoom = DEM_ZOOM) {
    this.loadTile = loadTile;
    this.zoom = zoom;
  }

  private tile(x: number, y: number): Promise<Float32Array> {
    const key = `${x}/${y}`;
    let t = this.tiles.get(key);
    if (!t) {
      t = this.loadTile(this.zoom, x, y);
      t.catch(() => this.tiles.delete(key));
      this.tiles.set(key, t);
    }
    return t;
  }

  /** Hoogte in meters (bilineair geïnterpoleerd binnen de tegel). */
  async elevation(lon: number, lat: number): Promise<number> {
    const [wx, wy] = lonLatToWorldPixel(lon, lat, this.zoom);
    const tx = Math.floor(wx / TILE);
    const ty = Math.floor(wy / TILE);
    const h = await this.tile(tx, ty);
    const px = Math.min(TILE - 1.001, Math.max(0, wx - tx * TILE - 0.5));
    const py = Math.min(TILE - 1.001, Math.max(0, wy - ty * TILE - 0.5));
    const x0 = Math.floor(px);
    const y0 = Math.floor(py);
    const fx = px - x0;
    const fy = py - y0;
    const at = (x: number, y: number) => h[y * TILE + x];
    const top = at(x0, y0) * (1 - fx) + at(x0 + 1, y0) * fx;
    const bottom = at(x0, y0 + 1) * (1 - fx) + at(x0 + 1, y0 + 1) * fx;
    return top * (1 - fy) + bottom * fy;
  }
}

const EARTH_RADIUS = 6_371_008.8;

export function distanceMeters(a: Position, b: Position): number {
  const toRad = Math.PI / 180;
  const dLat = (b[1] - a[1]) * toRad;
  const dLon = (b[0] - a[0]) * toRad;
  const s = Math.sin(dLat / 2) ** 2 + Math.cos(a[1] * toRad) * Math.cos(b[1] * toRad) * Math.sin(dLon / 2) ** 2;
  return 2 * EARTH_RADIUS * Math.asin(Math.min(1, Math.sqrt(s)));
}

export function lineLength(coords: Position[]): number {
  let d = 0;
  for (let i = 1; i < coords.length; i++) d += distanceMeters(coords[i - 1], coords[i]);
  return d;
}

/** Voegt tussenpunten toe zodat er hooguit `step` meter tussen punten zit. */
export function densify(coords: Position[], step: number): { points: Position[]; distances: number[] } {
  const points: Position[] = [];
  const distances: number[] = [];
  let total = 0;
  for (let i = 0; i < coords.length; i++) {
    if (i === 0) {
      points.push(coords[0]);
      distances.push(0);
      continue;
    }
    const a = coords[i - 1];
    const b = coords[i];
    const d = distanceMeters(a, b);
    const n = Math.max(1, Math.ceil(d / step));
    for (let k = 1; k <= n; k++) {
      const t = k / n;
      points.push([a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t]);
      distances.push(total + d * t);
    }
    total += d;
  }
  return { points, distances };
}

export interface ProfileStats {
  /** Horizontale lengte in meters. */
  length: number;
  top: number;
  bottom: number;
  /** Hoogteverschil tussen hoogste en laagste punt. */
  vertical: number;
  /** Gemiddelde helling in procenten. */
  avgGradient: number;
  /** Steilste stuk (over ~60 m) in procenten. */
  maxGradient: number;
  /** Hoogte aan begin en eind van het eerste/laatste segment. */
  start: number;
  end: number;
  /** Deel van de lengte (procenten) dat steiler is dan 30%. */
  steepShare: number;
  series: ProfileSeries;
}

const STEP = 20;
const STEEP_WINDOW = 60;

export interface ProfileSeries {
  /** Punten langs de piste, van boven naar beneden (stukken achter elkaar gezet). */
  points: Position[];
  /** Afstand vanaf het begin, in meters. */
  distances: number[];
  heights: number[];
  /** Helling (procenten, absoluut) rond elk punt, over ~60 m. */
  gradients: number[];
  /** Index waar een nieuw, los deel van de piste begint (geen doorlopende lijn ernaartoe). */
  breaks: number[];
}

/** Helling rond elk punt over een venster van ~`window` meter. */
export function gradientsAlong(distances: number[], heights: number[], window = STEEP_WINDOW): number[] {
  const out: number[] = [];
  let lo = 0;
  let hi = 0;
  for (let i = 0; i < distances.length; i++) {
    while (distances[i] - distances[lo] > window / 2) lo++;
    while (hi < distances.length - 1 && distances[hi + 1] - distances[i] <= window / 2) hi++;
    const d = distances[hi] - distances[lo];
    out.push(d > 0 ? (Math.abs(heights[hi] - heights[lo]) / d) * 100 : 0);
  }
  return out;
}

interface ProfilePart {
  points: Position[];
  distances: number[];
  heights: number[];
}

/** Afstand (m) waarbinnen het eind van een stuk aansluit op een ander stuk. */
const JOIN = 40;
/** Een los extra stuk (niet verbonden met de hoofdlijn) telt pas mee vanaf deze lengte (m). */
const MIN_EXTRA = 150;

/**
 * Het hoogteprofiel van een piste die in de kaartdata uit losse stukken bestaat.
 * OpenStreetMap knipt een piste vaak in stukken die halverwege op elkaar aansluiten, met
 * parallelle varianten en losse snippers. Achter elkaar plakken geeft pieken en sprongen.
 * Daarom maken we er één netwerk van (stukken sluiten aan als een eindpunt binnen `JOIN` meter
 * van een ander stuk ligt) en volgen we per samenhangend deel de kortste weg van het hoogste
 * naar het laagste punt. Losse delen vanaf `MIN_EXTRA` meter komen er apart achter, hoogste eerst.
 */
export function profilePaths(parts: ProfilePart[]): ProfilePart[] {
  const pts: Position[] = [];
  const hs: number[] = [];
  const adj: { to: number; w: number }[][] = [];
  const ranges: [number, number][] = [];
  const link = (i: number, j: number, w: number) => {
    adj[i].push({ to: j, w });
    adj[j].push({ to: i, w });
  };
  for (const p of parts) {
    const first = pts.length;
    p.points.forEach((q, k) => {
      pts.push(q);
      hs.push(p.heights[k]);
      adj.push([]);
      if (k > 0) link(pts.length - 2, pts.length - 1, Math.max(1e-3, p.distances[k] - p.distances[k - 1]));
    });
    ranges.push([first, pts.length - 1]);
  }
  // Eindpunten verbinden met het dichtstbijzijnde punt van elk ander stuk.
  ranges.forEach(([a, b], pi) => {
    for (const end of [a, b]) {
      ranges.forEach(([c, d], qi) => {
        if (qi === pi) return;
        let best = -1;
        let bestD = JOIN;
        for (let k = c; k <= d; k++) {
          const dd = distanceMeters(pts[end], pts[k]);
          if (dd <= bestD) {
            bestD = dd;
            best = k;
          }
        }
        if (best >= 0) link(end, best, Math.max(1e-3, bestD));
      });
    }
  });
  // Samenhangende delen.
  const comp = new Array<number>(pts.length).fill(-1);
  const comps: number[][] = [];
  for (let i = 0; i < pts.length; i++) {
    if (comp[i] >= 0) continue;
    const members: number[] = [];
    const stack = [i];
    comp[i] = comps.length;
    while (stack.length) {
      const v = stack.pop()!;
      members.push(v);
      for (const e of adj[v]) if (comp[e.to] < 0) (comp[e.to] = comps.length), stack.push(e.to);
    }
    comps.push(members);
  }
  const paths = comps.map((members) => {
    let top = members[0];
    let bottom = members[0];
    for (const v of members) {
      if (hs[v] > hs[top]) top = v;
      if (hs[v] < hs[bottom]) bottom = v;
    }
    // Dijkstra van top naar dal (de delen zijn klein: een paar honderd punten).
    const dist = new Map<number, number>([[top, 0]]);
    const prev = new Map<number, number>();
    const done = new Set<number>();
    while (true) {
      let v = -1;
      let dv = Infinity;
      for (const [k, dk] of dist) if (!done.has(k) && dk < dv) (v = k), (dv = dk);
      if (v < 0 || v === bottom) break;
      done.add(v);
      for (const e of adj[v]) {
        const nd = dv + e.w;
        if (nd < (dist.get(e.to) ?? Infinity)) dist.set(e.to, nd), prev.set(e.to, v);
      }
    }
    const order = [bottom];
    while (order[order.length - 1] !== top) {
      const p = prev.get(order[order.length - 1]);
      if (p === undefined) break;
      order.push(p);
    }
    order.reverse();
    const out: ProfilePart = { points: [], distances: [], heights: [] };
    order.forEach((v, k) => {
      out.points.push(pts[v]);
      out.heights.push(hs[v]);
      out.distances.push(k ? out.distances[k - 1] + distanceMeters(pts[order[k - 1]], pts[v]) : 0);
    });
    return out;
  });
  const len = (p: ProfilePart) => p.distances[p.distances.length - 1] ?? 0;
  paths.sort((a, b) => len(b) - len(a));
  const kept = paths.filter((p, k) => k === 0 || len(p) >= MIN_EXTRA);
  return kept.sort((a, b) => b.heights[0] - a.heights[0]);
}

/**
 * Statistieken en hoogteprofiel voor één of meer lijnstukken (bijv. alle delen van een piste).
 * `downhill`: zet elk stuk van hoog naar laag en de stukken op volgorde vanaf de top.
 */
export async function profileStats(
  lines: Position[][],
  sampler: Pick<DemSampler, "elevation">,
  { downhill = false }: { downhill?: boolean } = {},
): Promise<ProfileStats | null> {
  const parts: { points: Position[]; distances: number[]; heights: number[] }[] = [];
  for (const line of lines) {
    if (line.length < 2) continue;
    const { points, distances } = densify(line, STEP);
    const heights = await Promise.all(points.map((p) => sampler.elevation(p[0], p[1])));
    parts.push({ points, distances, heights });
  }
  if (!parts.length) return null;
  const start = parts[0].heights[0];
  const end = parts[parts.length - 1].heights[parts[parts.length - 1].heights.length - 1];
  if (downhill) {
    for (const p of parts) {
      if (p.heights[0] < p.heights[p.heights.length - 1]) {
        const total = p.distances[p.distances.length - 1];
        p.points.reverse();
        p.heights.reverse();
        p.distances = p.distances.map((d) => total - d).reverse();
      }
    }
  }
  const chains = downhill ? profilePaths(parts) : parts;
  const series: ProfileSeries = { points: [], distances: [], heights: [], gradients: [], breaks: [] };
  let offset = 0;
  let maxGradient = 0;
  for (const joined of chains) {
    if (series.points.length) series.breaks.push(series.points.length);
    const p = joined;
    const grads = gradientsAlong(p.distances, p.heights);
    for (let i = 0; i < p.points.length; i++) {
      series.points.push(p.points[i]);
      series.distances.push(offset + p.distances[i]);
      series.heights.push(p.heights[i]);
      series.gradients.push(grads[i]);
    }
    offset += p.distances[p.distances.length - 1];
    let j = 0;
    for (let i = 0; i < p.points.length; i++) {
      while (j < p.points.length && p.distances[j] - p.distances[i] < STEEP_WINDOW) j++;
      if (j >= p.points.length) break;
      const g = Math.abs(p.heights[j] - p.heights[i]) / (p.distances[j] - p.distances[i]);
      if (g > maxGradient) maxGradient = g;
    }
  }
  const length = offset;
  const top = Math.max(...series.heights);
  const bottom = Math.min(...series.heights);
  if (length === 0 || !Number.isFinite(top)) return null;
  const vertical = top - bottom;
  let steep = 0;
  for (let i = 1; i < series.distances.length; i++) {
    if (series.gradients[i] >= 30) steep += series.distances[i] - series.distances[i - 1];
  }
  return {
    length,
    top,
    bottom,
    vertical,
    avgGradient: (vertical / length) * 100,
    maxGradient: Math.max(maxGradient * 100, (vertical / length) * 100),
    start,
    end,
    steepShare: (steep / length) * 100,
    series,
  };
}
