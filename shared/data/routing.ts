// Gekopieerd uit Ski-app/src/data/routing.ts — niet hier aanpassen, maar daar en opnieuw syncen.
import type { Position } from "geojson";
import { distanceMeters } from "./elevation";
import type { RunGroup } from "./groups";
import type { AreaData, Difficulty, LiftFeature, LiftProps, RunProps } from "../types";

/**
 * Routeplanner over pistes en liften. Pistes zijn eenrichtingsverkeer naar beneden, liften
 * van dal naar berg (cabinebanen ook terug). Waar stukken dicht bij elkaar liggen mag je
 * een klein stukje lopen of glijden. Zoekt de snelste route in tijd (Dijkstra).
 */

/** "easy-strict": alleen blauw; liever een lift naar beneden dan een zwaardere piste. */
export type MaxDifficulty = "easy" | "easy-strict" | "intermediate" | "all";

const RANK: Record<Difficulty | "unknown", number> = {
  novice: 0,
  easy: 1,
  intermediate: 2,
  unknown: 2,
  advanced: 3,
  expert: 4,
  freeride: 5,
  extreme: 6,
  other: 2,
};
const MAX_RANK: Record<MaxDifficulty, number> = { easy: 1, "easy-strict": 1, intermediate: 2, all: 4 };
/**
 * Voorkeur, geen verbod: een piste die zwaarder is dan je voorkeur telt bij het kiezen als
 * PENALTY^(aantal niveaus te zwaar) keer zo lang. Zo vind je altijd een route als die bestaat,
 * en neemt de app een zwaardere piste alleen als er geen redelijke makkelijkere weg is.
 */
const PENALTY = 4;
/**
 * Een lift naar beneden is de allerlaatste optie: deze extra "kosten" (≈ 11 dagen) zijn hoger
 * dan elke afdaling, ook een lange of zware. Alleen als er geen afdaling is, neemt de app hem.
 */
const DOWN_LIFT_COST = 1_000_000;
/** Ongeprepareerde skiroutes: nog liever niet dan een lift naar beneden (ook bij "Snelste", alleen geprepareerde pistes). */
const OFF_PISTE_COST = 2 * DOWN_LIFT_COST;
/** "Alleen blauw": elke zwaardere piste is erger dan een lift naar beneden (maar niet verboden, als laatste redmiddel). */
const TOO_HARD_STRICT_COST = 2 * DOWN_LIFT_COST;

/** Is deze moeilijkheid zwaarder dan de voorkeur? */
export function exceeds(d: Difficulty | "unknown", max: MaxDifficulty): boolean {
  return RANK[d] > MAX_RANK[max];
}

/** Gemiddelde snelheid (m/s) op de piste, inclusief bochten en even stilstaan. */
const SKI_SPEED: Record<string, number> = {
  novice: 5,
  easy: 7,
  intermediate: 8,
  advanced: 7,
  expert: 6,
  freeride: 5,
  extreme: 4,
  other: 6,
  unknown: 6,
};
/** Rijsnelheid (m/s) als de ritduur onbekend is. */
const LIFT_SPEED: Record<string, number> = {
  cable_car: 9,
  gondola: 5,
  mixed_lift: 5,
  funicular: 8,
  chair_lift: 2.5,
  drag_lift: 3,
  "t-bar": 3,
  "j-bar": 3,
  platter: 3,
  rope_tow: 2,
  magic_carpet: 1,
};
/** Liften die je ook naar beneden mag nemen. */
const TWO_WAY_LIFTS = new Set(["cable_car", "gondola", "mixed_lift", "funicular"]);
const LIFT_WAIT_S = 120;
const WALK_SPEED = 1; // m/s, in skischoenen
const RUN_LINK_M = 30; // pistes die elkaar (bijna) raken
const LIFT_LINK_M = 70; // van piste naar liftstation en terug
const SNAP_M = 400; // start/doel naar het netwerk

export type EdgeKind = "run" | "lift" | "walk";

interface Edge {
  to: number;
  seconds: number;
  /** Waarop de route gekozen wordt: de tijd, plus straf voor te zware pistes. */
  cost: number;
  meters: number;
  kind: EdgeKind;
  /** Index in de lijst met pistes of liften (voor de stappenlijst). */
  feature: number;
  /** Lift naar beneden genomen. */
  down?: boolean;
}

interface Node {
  x: number;
  y: number;
  /** Lift- of pistenummer waar dit punt bij hoort ("r12" / "l3"). */
  owners: Set<string>;
}

export interface Graph {
  nodes: Node[];
  edges: Edge[][];
  runs: RunProps[];
  lifts: LiftProps[];
}

export interface Endpoint {
  label: string;
  lon: number;
  lat: number;
}

export interface RouteStep {
  kind: EdgeKind;
  /** Piste of lift van deze stap (niet bij lopen). */
  run?: RunProps;
  lift?: LiftProps;
  meters: number;
  seconds: number;
  /** Lift naar beneden genomen. */
  down?: boolean;
  /** Coördinaten van deze stap (een of meer lijnstukken), voor het uitlichten op de kaart. */
  coords?: Position[][];
}

export interface RouteResult {
  steps: RouteStep[];
  seconds: number;
  /** Lijnen per stap, voor de kaart. */
  lines: { kind: EdgeKind; coords: Position[]; difficulty?: string }[];
}

/** Hoogte van begin en eind van een lijn (voor de richting). */
export type EndHeights = (coords: Position[]) => { start: number; end: number };

/** Pistesoorten waar de routeplanner over mag (geen langlauf, toertochten of rodelbanen). */
export const ROUTABLE_PISTE_TYPES = new Set(["downhill", "connection", "snow_park"]);

/**
 * Meet de hoogte van begin en eind van elke piste en lift (voor de rijrichting in de graaf).
 * Lukt een meting niet, dan gaan pistes bergaf en liften bergop in tekenrichting.
 */
export async function sampleEndHeights(data: AreaData, elevation: (lon: number, lat: number) => Promise<number>): Promise<EndHeights> {
  const ends = new Map<Position[], { start: number; end: number }>();
  const runs = data.runs.features.filter(
    (f) => f.geometry.type === "LineString" && !f.properties.outside && ROUTABLE_PISTE_TYPES.has(f.properties.pisteType),
  );
  const lifts = data.lifts.features.filter((f) => !f.properties.outside && f.geometry.coordinates.length >= 2);
  const jobs: { coords: Position[]; fallback: { start: number; end: number } }[] = [
    ...runs.map((f) => ({ coords: f.geometry.coordinates as Position[], fallback: { start: 1, end: 0 } })),
    ...lifts.map((f) => ({ coords: f.geometry.coordinates as Position[], fallback: { start: 0, end: 1 } })),
  ];
  await Promise.allSettled(
    jobs.map(async ({ coords, fallback }) => {
      try {
        const [start, end] = await Promise.all([
          elevation(coords[0][0], coords[0][1]),
          elevation(coords[coords.length - 1][0], coords[coords.length - 1][1]),
        ]);
        ends.set(coords, { start, end });
      } catch {
        ends.set(coords, fallback);
      }
    }),
  );
  return (c) => ends.get(c) ?? { start: 0, end: 0 };
}

/** Bouwt het netwerk. `heights` geeft per lijn de hoogte van begin- en eindpunt. */
export function buildGraph(data: AreaData, heights: EndHeights, max: MaxDifficulty = "all"): Graph {
  const nodes: Node[] = [];
  const edges: Edge[][] = [];
  const index = new Map<string, number>();
  const node = (p: Position, owner: string) => {
    const key = `${p[0].toFixed(5)},${p[1].toFixed(5)}`;
    let i = index.get(key);
    if (i === undefined) {
      i = nodes.length;
      index.set(key, i);
      nodes.push({ x: p[0], y: p[1], owners: new Set() });
      edges.push([]);
    }
    nodes[i].owners.add(owner);
    return i;
  };
  const add = (from: number, e: Edge) => edges[from].push(e);
  const runs: RunProps[] = [];
  const lifts: LiftProps[] = [];

  data.runs.features.forEach((f) => {
    const p = f.properties;
    if (f.geometry.type !== "LineString") return;
    if (!["downhill", "connection", "snow_park"].includes(p.pisteType)) return;
    const coords = f.geometry.coordinates;
    const ri = runs.length;
    runs.push(p);
    const { start, end } = heights(coords);
    const flat = Math.abs(start - end) < 8;
    // OSM tekent pistes meestal van boven naar beneden, maar niet altijd: de hoogte beslist.
    const forward = flat || start >= end;
    const backward = flat || start < end;
    const speed = p.pisteType === "connection" ? 4 : SKI_SPEED[p.difficulty] ?? 6;
    const over = p.pisteType === "connection" ? 0 : Math.max(0, RANK[p.difficulty] - MAX_RANK[max]);
    const factor = PENALTY ** Math.min(over, 6);
    const ids = coords.map((c) => node(c, `r${ri}`));
    for (let i = 1; i < ids.length; i++) {
      const meters = distanceMeters(coords[i - 1], coords[i]);
      // Vlakke stukken (traverses, verbindingen) kun je twee kanten op, maar langzamer.
      const seconds = meters / (flat ? Math.min(speed, 4) : speed);
      const offPiste = p.difficulty === "freeride" || p.difficulty === "extreme";
      const strict = max === "easy-strict" && over > 0;
      const cost = seconds * factor + (offPiste ? OFF_PISTE_COST : 0) + (strict ? TOO_HARD_STRICT_COST : 0);
      if (forward) add(ids[i - 1], { to: ids[i], seconds, cost, meters, kind: "run", feature: ri });
      if (backward) add(ids[i], { to: ids[i - 1], seconds, cost, meters, kind: "run", feature: ri });
    }
  });

  data.lifts.features.forEach((f) => {
    const p = f.properties;
    const coords = f.geometry.coordinates;
    if (coords.length < 2) return;
    const li = lifts.length;
    lifts.push(p);
    const { start, end } = heights(coords);
    const [bottom, top] = start <= end ? [coords[0], coords[coords.length - 1]] : [coords[coords.length - 1], coords[0]];
    let meters = 0;
    for (let i = 1; i < coords.length; i++) meters += distanceMeters(coords[i - 1], coords[i]);
    const ride = p.duration ? p.duration * 60 : meters / (LIFT_SPEED[p.liftType] ?? 3);
    const b = node(bottom, `l${li}`);
    const t = node(top, `l${li}`);
    const s = ride + LIFT_WAIT_S;
    add(b, { to: t, seconds: s, cost: s, meters, kind: "lift", feature: li });
    if (TWO_WAY_LIFTS.has(p.liftType)) add(t, { to: b, seconds: s, cost: s + DOWN_LIFT_COST, meters, kind: "lift", feature: li, down: true });
  });

  linkNearby(nodes, edges);
  return { nodes, edges, runs, lifts };
}

/** Overstappen: per punt naar het dichtstbijzijnde punt van elke andere piste/lift in de buurt. */
function linkNearby(nodes: Node[], edges: Edge[][]): void {
  const CELL = 0.001; // ~80-110 m
  const grid = new Map<string, number[]>();
  const key = (x: number, y: number) => `${Math.floor(x / CELL)}:${Math.floor(y / CELL)}`;
  nodes.forEach((n, i) => {
    const k = key(n.x, n.y);
    if (!grid.has(k)) grid.set(k, []);
    grid.get(k)!.push(i);
  });
  nodes.forEach((n, i) => {
    const isLift = [...n.owners].some((o) => o[0] === "l");
    const best = new Map<string, { j: number; d: number }>();
    const cx = Math.floor(n.x / CELL);
    const cy = Math.floor(n.y / CELL);
    for (let dx = -1; dx <= 1; dx++) {
      for (let dy = -1; dy <= 1; dy++) {
        for (const j of grid.get(`${cx + dx}:${cy + dy}`) ?? []) {
          if (j === i) continue;
          const m = nodes[j];
          if ([...m.owners].every((o) => n.owners.has(o))) continue; // zelfde piste/lift
          const otherLift = [...m.owners].some((o) => o[0] === "l");
          const limit = isLift || otherLift ? LIFT_LINK_M : RUN_LINK_M;
          const d = distanceMeters([n.x, n.y], [m.x, m.y]);
          if (d > limit) continue;
          for (const o of m.owners) {
            if (n.owners.has(o)) continue;
            const cur = best.get(o);
            if (!cur || d < cur.d) best.set(o, { j, d });
          }
        }
      }
    }
    for (const { j, d } of best.values()) {
      const sec = 5 + d / WALK_SPEED;
      edges[i].push({ to: j, seconds: sec, cost: sec, meters: d, kind: "walk", feature: -1 });
    }
  });
}

/** Netwerkpunten binnen `SNAP_M` van een punt, dichtstbijzijnde eerst (hooguit `limit`). */
function nearbyNodes(g: Graph, p: Endpoint, limit = 40): { i: number; d: number }[] {
  const out: { i: number; d: number }[] = [];
  g.nodes.forEach((n, i) => {
    // Snelle voorselectie op graden voordat we echt rekenen (~0,005° ≈ 400-550 m).
    if (Math.abs(n.x - p.lon) > 0.008 || Math.abs(n.y - p.lat) > 0.005) return;
    const d = distanceMeters([p.lon, p.lat], [n.x, n.y]);
    if (d <= SNAP_M) out.push({ i, d });
  });
  return out.sort((a, b) => a.d - b.d).slice(0, limit);
}

class Heap {
  private items: [number, number][] = [];
  push(cost: number, node: number) {
    const a = this.items;
    a.push([cost, node]);
    let i = a.length - 1;
    while (i > 0) {
      const p = (i - 1) >> 1;
      if (a[p][0] <= a[i][0]) break;
      [a[p], a[i]] = [a[i], a[p]];
      i = p;
    }
  }
  pop(): [number, number] | undefined {
    const a = this.items;
    if (!a.length) return undefined;
    const top = a[0];
    const last = a.pop()!;
    if (a.length) {
      a[0] = last;
      let i = 0;
      for (;;) {
        const l = 2 * i + 1;
        const r = l + 1;
        let m = i;
        if (l < a.length && a[l][0] < a[m][0]) m = l;
        if (r < a.length && a[r][0] < a[m][0]) m = r;
        if (m === i) break;
        [a[m], a[i]] = [a[i], a[m]];
        i = m;
      }
    }
    return top;
  }
}

export type RouteError = "start-far" | "end-far" | "no-route";

/** Snelste route van `from` naar `to`, of de reden waarom die er niet is. */
export function findRoute(g: Graph, from: Endpoint, to: Endpoint): RouteResult | RouteError {
  // Niet alleen het dichtstbijzijnde punt: dat kan een los oefenliftje zijn waar je niet verder
  // komt. We starten vanaf alle punten in de buurt (met de looptijd erbij) en eindigen bij het
  // punt in de buurt van de bestemming dat de snelste totale route geeft.
  const sources = nearbyNodes(g, from);
  const targets = nearbyNodes(g, to);
  if (!sources.length) return "start-far";
  if (!targets.length) return "end-far";
  const walkTo = new Map(targets.map((t) => [t.i, t.d / WALK_SPEED]));
  const startD = new Map(sources.map((x) => [x.i, x.d]));
  const dist = new Float64Array(g.nodes.length).fill(Infinity);
  const prev = new Int32Array(g.nodes.length).fill(-1);
  const prevEdge: (Edge | null)[] = new Array(g.nodes.length).fill(null);
  const heap = new Heap();
  for (const x of sources) {
    dist[x.i] = x.d / WALK_SPEED;
    heap.push(dist[x.i], x.i);
  }
  let best = -1;
  let bestTotal = Infinity;
  for (let item = heap.pop(); item; item = heap.pop()) {
    const [d, u] = item;
    if (d > dist[u]) continue;
    if (d >= bestTotal) break;
    const w = walkTo.get(u);
    if (w !== undefined && d + w < bestTotal) {
      bestTotal = d + w;
      best = u;
    }
    for (const e of g.edges[u]) {
      const nd = d + e.cost;
      if (nd < dist[e.to]) {
        dist[e.to] = nd;
        prev[e.to] = u;
        prevEdge[e.to] = e;
        heap.push(nd, e.to);
      }
    }
  }
  if (best < 0) return "no-route";
  let first = best;
  while (prev[first] !== -1) first = prev[first];
  const s = { i: first, d: startD.get(first) ?? 0 };
  const t = { i: best, d: targets.find((x) => x.i === best)!.d };

  // Pad terug opbouwen en opeenvolgende stukken van dezelfde piste/lift samenvoegen.
  const path: { from: number; to: number; e: Edge }[] = [];
  for (let v = t.i; prev[v] !== -1; v = prev[v]) path.unshift({ from: prev[v], to: v, e: prevEdge[v]! });
  const steps: RouteStep[] = [];
  const lines: RouteResult["lines"] = [];
  const startWalk = s.d;
  if (startWalk > 30) {
    steps.push({
      kind: "walk",
      meters: startWalk,
      seconds: startWalk / WALK_SPEED,
      coords: [[[from.lon, from.lat], [g.nodes[s.i].x, g.nodes[s.i].y]]],
    });
  }
  for (const { from: u, to: v, e } of path) {
    const last = steps[steps.length - 1];
    const line = lines[lines.length - 1];
    const a: Position = [g.nodes[u].x, g.nodes[u].y];
    const b: Position = [g.nodes[v].x, g.nodes[v].y];
    const same = last && last.kind === e.kind && (e.kind === "walk" || (e.kind === "run" ? last.run === g.runs[e.feature] : last.lift === g.lifts[e.feature]));
    if (same && line) {
      last.meters += e.meters;
      last.seconds += e.seconds;
      line.coords.push(b);
      if (last.coords?.length) last.coords[last.coords.length - 1].push(b);
      continue;
    }
    const step: RouteStep = { kind: e.kind, meters: e.meters, seconds: e.seconds, coords: [[a, b]] };
    if (e.kind === "run") step.run = g.runs[e.feature];
    if (e.kind === "lift") {
      step.lift = g.lifts[e.feature];
      if (e.down) step.down = true;
    }
    steps.push(step);
    lines.push({ kind: e.kind, coords: [a, b], difficulty: step.run?.difficulty });
  }
  if (t.d > 30) {
    steps.push({
      kind: "walk",
      meters: t.d,
      seconds: t.d / WALK_SPEED,
      coords: [[[g.nodes[t.i].x, g.nodes[t.i].y], [to.lon, to.lat]]],
    });
  }
  // Korte loopjes tussen pistes zijn geen aparte stap waard.
  const merged = steps.filter((st) => st.kind !== "walk" || st.meters >= 30);
  const seconds = path.reduce((sum, p) => sum + p.e.seconds, 0) + (startWalk + t.d) / WALK_SPEED;
  return { steps: merged, seconds, lines };
}

/** Een stap zoals de gebruiker hem leest: lift nemen, een stuk skiën, of een eind lopen. */
export type RouteLeg =
  | { kind: "lift"; lift: LiftProps; seconds: number; meters: number; down: boolean; coords?: Position[][] }
  | { kind: "ski"; runs: RunProps[]; seconds: number; meters: number; hardest: Difficulty | "unknown"; coords?: Position[][] }
  | { kind: "walk"; seconds: number; meters: number; coords?: Position[][] };

/**
 * Vat de stappen samen: alle pistestukken tussen twee liften worden één "skie"-stap met de
 * belangrijkste pistes (met naam, of langer dan 80 m), loopjes korter dan 60 m vallen weg.
 */
export function summarizeRoute(steps: RouteStep[]): RouteLeg[] {
  const legs: RouteLeg[] = [];
  for (const s of steps) {
    if (s.kind === "lift" && s.lift) {
      const leg: Extract<RouteLeg, { kind: "lift" }> = { kind: "lift", lift: s.lift, seconds: s.seconds, meters: s.meters, down: !!s.down };
      if (s.coords?.length) leg.coords = s.coords.map((c) => [...c]);
      legs.push(leg);
      continue;
    }
    if (s.kind === "walk" && s.meters >= 60) {
      const leg: Extract<RouteLeg, { kind: "walk" }> = { kind: "walk", seconds: s.seconds, meters: s.meters };
      if (s.coords?.length) leg.coords = s.coords.map((c) => [...c]);
      legs.push(leg);
      continue;
    }
    // Pistestuk (of kort loopje): bij de lopende skie-stap optellen.
    let last = legs[legs.length - 1];
    if (!last || last.kind !== "ski") {
      last = { kind: "ski", runs: [], seconds: 0, meters: 0, hardest: "novice" };
      legs.push(last);
    }
    last.seconds += s.seconds;
    last.meters += s.meters;
    if (s.kind === "run") {
      if (s.coords?.length) {
        if (!last.coords) last.coords = [];
        last.coords.push(...s.coords.map((c) => [...c]));
      }
      if (s.run) {
        const r = s.run;
        if (RANK[r.difficulty] > RANK[last.hardest] && r.pisteType !== "connection") last.hardest = r.difficulty;
        const named = !!(r.name || r.ref);
        if ((named || s.meters >= 80) && !last.runs.includes(r) && !last.runs.some((x) => named && x.label === r.label)) last.runs.push(r);
      }
    }
  }
  // Een skie-stap van een paar tientallen meters (instappen bij een lift) is geen stap waard.
  return legs.filter((l) => l.kind !== "ski" || l.meters >= 100 || legs.length === 1);
}

type Elevation = (lon: number, lat: number) => Promise<number>;

/** Beginpunt van een piste: het hoogste uiteinde van haar lijnstukken (bovenaan instappen). */
export async function runStartEndpoint(g: RunGroup, elevation: Elevation): Promise<Endpoint | null> {
  let best: { p: Position; h: number } | null = null;
  let fallback: Position | null = null;
  for (const f of g.features) {
    if (f.geometry.type !== "LineString" || !f.geometry.coordinates.length) continue;
    const c = f.geometry.coordinates;
    fallback ??= c[0];
    for (const p of [c[0], c[c.length - 1]]) {
      try {
        const h = await elevation(p[0], p[1]);
        if (!best || h > best.h) best = { p, h };
      } catch {
        /* hoogtetegel ontbreekt offline: gebruik eerste coördinaat */
      }
    }
  }
  if (!best && !fallback) {
    const poly = g.features.find((f) => f.geometry.type === "Polygon");
    if (poly?.geometry.type === "Polygon") fallback = poly.geometry.coordinates[0]?.[0] ?? null;
  }
  const pt = best?.p ?? fallback;
  const base = g.props.name || (g.props.ref ? `Piste ${g.props.ref}` : "Piste");
  return pt ? { label: `Begin van ${base}`, lon: pt[0], lat: pt[1] } : null;
}

/** Instappunt van een lift: het laagste uiteinde (het dalstation). */
export async function liftBottomEndpoint(l: LiftFeature, elevation: Elevation): Promise<Endpoint | null> {
  const c = l.geometry.coordinates;
  if (!c.length) return null;
  let p = c[0];
  try {
    const [h0, h1] = await Promise.all([elevation(c[0][0], c[0][1]), elevation(c[c.length - 1][0], c[c.length - 1][1])]);
    p = h0 <= h1 ? c[0] : c[c.length - 1];
  } catch {
    /* hoogtetegel ontbreekt offline: gebruik eerste coördinaat */
  }
  const base = l.properties.label || "Lift";
  return { label: `Dalstation ${base}`, lon: p[0], lat: p[1] };
}
