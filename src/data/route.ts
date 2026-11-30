import { buildGraph, findRoute, sampleEndHeights, summarizeRoute, type Endpoint, type Graph, type MaxDifficulty, type RouteLeg, type RouteResult } from "../../shared/data/routing";
import type { AreaData } from "../../shared/types";
import { elevationSampler } from "./dem";

const elevate = (lon: number, lat: number) => elevationSampler.elevation(lon, lat);
let cache: { data: AreaData; max: MaxDifficulty; graph: Graph } | null = null;
let heights: { data: AreaData; fn: Awaited<ReturnType<typeof sampleEndHeights>> } | null = null;

export type RouteOutcome =
  | { ok: true; result: RouteResult; legs: RouteLeg[] }
  | { ok: false; message: string };

/** Route over pistes en liften (zelfde planner als de web-app). */
export async function planRoute(data: AreaData, from: Endpoint, to: Endpoint, max: MaxDifficulty): Promise<RouteOutcome> {
  if (heights?.data !== data) heights = { data, fn: await sampleEndHeights(data, elevate) };
  if (cache?.data !== data || cache.max !== max) cache = { data, max, graph: buildGraph(data, heights.fn, max) };
  const r = findRoute(cache.graph, from, to);
  if (r === "start-far") return { ok: false, message: "Het beginpunt ligt te ver van de pistes en liften." };
  if (r === "end-far") return { ok: false, message: "De bestemming ligt te ver van de pistes en liften." };
  if (r === "no-route") return { ok: false, message: "Geen route gevonden over pistes en liften." };
  return { ok: true, result: r, legs: summarizeRoute(r.steps) };
}
