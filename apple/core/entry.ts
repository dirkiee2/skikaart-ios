import { base64ToBytes } from "./polyfills";

import type { Position } from "geojson";
import {
  DEM_TILE_URL,
  DEM_ZOOM,
  decodeTerrarium,
  densify,
  distanceMeters,
  profileStats,
  type ProfileStats,
} from "../../shared/data/elevation";
import {
  filterLifts,
  filterRuns,
  groupRuns,
  listedLifts,
  listedRuns,
  midpoint,
  type AreaTest,
  type RunGroup,
} from "../../shared/data/groups";
import { areasInView, mergeAreaData, nearbyAreas } from "../../shared/data/multiArea";
import { offlineBbox, tileRange } from "../../shared/data/offline";
import { POI_KINDS, annotatePois, dedupePois, poisFromTile, searchPois, type Poi } from "../../shared/data/pois";
import {
  buildGraph,
  exceeds,
  findRoute,
  liftBottomEndpoint,
  runStartEndpoint,
  sampleEndHeights,
  summarizeRoute,
  type EndHeights,
  type Endpoint,
  type Graph,
  type MaxDifficulty,
  type RouteError,
  type RouteLeg,
  type RouteResult,
} from "../../shared/data/routing";
import {
  countryName,
  nearestArea,
  pointInShape,
  prepare,
  searchAreas,
  type AreaShape,
  type SearchableArea,
} from "../../shared/data/skiAreas";
import { difficultyHex, difficultyStyle, type MarkerShape, type PisteColor } from "../../shared/difficulty";
import { liftTypeLabel } from "../../shared/lifts";
import { frameAt, planFlight, type FlightKey } from "../../shared/map/flyPath";
import { skiLayers, worldAreaLayers } from "../../shared/map/skiLayers";
import { baseStyle } from "../../shared/map/style";
import type { LayerSpecification } from "../../shared/maplibre-types";
import { describeNear, leaveBy, parseShared, sharedLink, suggestedMeetTime, type Landmark, type Shared } from "../../shared/share";
import type { AreaData, Difficulty, LiftFeature, RunConvention, RunProps, SkiArea } from "../../shared/types";
import { count, distance, km, meters, minutes, percent } from "../../shared/ui/format";
import { areaPlace, colorName, composition, runKind } from "../../shared/ui/labels";
import { niceStep, profileSegments, steepRuns } from "../../shared/ui/profileShape";

export type SyncElevation = (lon: number, lat: number) => number;

export interface RunSummary {
  key: string;
  props: RunProps;
  length: number;
  midpoint: [number, number];
  color: PisteColor;
  colorHex: string;
  shape: MarkerShape;
  difficultyLabel: string;
  kindLabel: string;
}

export interface LiftSummary {
  id: string;
  props: LiftFeature["properties"];
  midpoint: [number, number];
  typeLabel: string;
}

export interface RoutePlanOutcome {
  ok: boolean;
  error?: RouteError;
  result?: RouteResult;
  legs?: RouteLeg[];
}

// Staat binnen één JSContext: grote GeoJSON blijft in JS, Swift ontvangt compacte resultaten.
let areas: SkiArea[] = [];
let areasById = new Map<string, SkiArea>();
let searchableAreas: SearchableArea[] = [];

let currentAreaId: string | null = null;
let currentData: AreaData | null = null;
let currentRc: RunConvention = "e";
let currentGroups = new Map<string, RunGroup>();
let currentRuns: RunGroup[] = [];
let currentLifts: LiftFeature[] = [];
let currentEndHeights: EndHeights | null = null;
let currentGraphs = new Map<MaxDifficulty, Graph>();
let currentLandmarks: Landmark[] | null = null;

function toRunSummary(g: RunGroup, rc: RunConvention): RunSummary {
  const st = difficultyStyle(g.props.difficulty, rc);
  const firstGeom = g.features[0]?.geometry;
  const mp = firstGeom ? midpoint(firstGeom) : [0, 0];
  return {
    key: g.key,
    props: g.props,
    length: g.length,
    midpoint: [mp[0], mp[1]],
    color: st.color,
    colorHex: difficultyHex(g.props.difficulty, rc),
    shape: st.shape,
    difficultyLabel: st.label,
    kindLabel: runKind(g.props, rc),
  };
}

function toLiftSummary(f: LiftFeature): LiftSummary {
  const mp = midpoint(f.geometry);
  return {
    id: f.properties.id,
    props: f.properties,
    midpoint: [mp[0], mp[1]],
    typeLabel: liftTypeLabel(f.properties.liftType, f.properties.occupancy),
  };
}

function setLoadedArea(areaId: string, data: AreaData, shape: AreaShape | null, rc: RunConvention, listData: AreaData = data) {
  currentAreaId = areaId;
  currentData = data;
  currentRc = rc;
  currentGroups = groupRuns(listData);
  const inArea: AreaTest = shape ? (p: Position) => pointInShape(shape, p[0], p[1]) : null;
  currentRuns = listedRuns(currentGroups, inArea);
  currentLifts = listedLifts(listData, inArea);
  currentEndHeights = null;
  currentGraphs = new Map();
  currentLandmarks = null;
  return {
    areaId,
    runCount: currentRuns.length,
    liftCount: currentLifts.length,
    stationCount: listData.stations.features.length,
  };
}

function boundsOf(lines: Position[][]): [number, number, number, number] | null {
  let w = 180;
  let s = 90;
  let e = -180;
  let n = -90;
  let any = false;
  for (const l of lines) {
    for (const [x, y] of l) {
      any = true;
      if (x < w) w = x;
      if (x > e) e = x;
      if (y < s) s = y;
      if (y > n) n = y;
    }
  }
  if (!any) return null;
  const padX = Math.max(0, 0.004 - (e - w)) / 2;
  const padY = Math.max(0, 0.0027 - (n - s)) / 2;
  return [w - padX, s - padY, e + padX, n + padY];
}

const EMPTY_FC = { type: "FeatureCollection", features: [] };
const SHOWN_PLACES = new Set(["restaurant", "hut", "cafe", "bar", "viewpoint", "peak", "toilets", "medical"]);
const PLACE_COLORS: Record<string, string> = {
  restaurant: "#b5541d",
  hut: "#b5541d",
  cafe: "#b5541d",
  bar: "#7a3e9d",
  viewpoint: "#2c4a70",
  peak: "#5b6b7c",
  toilets: "#1a66d1",
  medical: "#d8283a",
};

function nativeBaseStyleJson(): string {
  const style = baseStyle("", DEM_TILE_URL);
  const sources = { ...style.sources };
  delete sources.contours;
  return JSON.stringify({
    ...style,
    sources,
    layers: style.layers.filter((l) => !("source" in l) || l.source !== "contours"),
  });
}

/**
 * Volledige MapLibre-stijl voor iOS met alle lege GeoJSON-bronnen en lagen al in de juiste z-volgorde.
 * MapLibre Native parseert alle expressies, filters, halo's en clustering rechtstreeks in C++.
 */
function fullNativeMapStyleJson(rc: RunConvention): string {
  const base = baseStyle("", DEM_TILE_URL);
  const sources: Record<string, unknown> = { ...base.sources };
  delete sources.contours;
  sources["world-areas"] = { type: "geojson", data: EMPTY_FC, cluster: true, clusterMaxZoom: 5, clusterRadius: 38 };
  sources["runs"] = { type: "geojson", data: EMPTY_FC };
  sources["lifts"] = { type: "geojson", data: EMPTY_FC };
  sources["stations"] = { type: "geojson", data: EMPTY_FC };
  sources["places"] = { type: "geojson", data: EMPTY_FC };
  sources["track"] = { type: "geojson", data: EMPTY_FC };
  sources["route-lines"] = { type: "geojson", data: EMPTY_FC };
  sources["route-points"] = { type: "geojson", data: EMPTY_FC };
  sources["family"] = { type: "geojson", data: EMPTY_FC };
  sources["profile-cursor"] = { type: "geojson", data: EMPTY_FC };

  const baseLayers = base.layers.filter((l) => !("source" in l) || l.source !== "contours");
  const ski = skiLayers(rc);
  const isLabel = (l: LayerSpecification) => l.type === "symbol" && l.id !== "lift-direction";
  const underPeaks = ski.filter((l) => !isLabel(l));
  const overPeaks = ski.filter((l) => isLabel(l));

  const peaksIndex = baseLayers.findIndex((l) => l.id === "peaks");
  const mergedLayers: unknown[] =
    peaksIndex >= 0
      ? [...baseLayers.slice(0, peaksIndex), ...underPeaks, ...baseLayers.slice(peaksIndex), ...overPeaks]
      : [...baseLayers, ...underPeaks, ...overPeaks];

  mergedLayers.push(...worldAreaLayers());
  mergedLayers.push(
    {
      // Icoontjes per soort plek (de app registreert de afbeeldingen "poi-<soort>" uit SF Symbols).
      id: "places-dots",
      type: "symbol",
      source: "places",
      minzoom: 12,
      layout: {
        "icon-image": ["get", "icon"],
        "icon-size": ["interpolate", ["linear"], ["zoom"], 12, 0.62, 14, 0.85, 16, 1],
        "icon-allow-overlap": ["step", ["zoom"], false, 15, true],
        "icon-padding": 1,
        "symbol-sort-key": ["case", ["get", "food"], 0, 1],
      },
    },
    {
      id: "places-labels",
      type: "symbol",
      source: "places",
      minzoom: 14,
      layout: {
        "text-field": ["get", "name"],
        "text-font": ["Noto Sans Regular"],
        "text-size": 11,
        "text-offset": [0, 1.3],
        "text-anchor": "top",
        "text-max-width": 8,
        "text-optional": true,
      },
      paint: { "text-color": "#3e4a59", "text-halo-color": "#ffffff", "text-halo-width": 1.5 },
    },
    {
      id: "track-casing",
      type: "line",
      source: "track",
      layout: { "line-cap": "round", "line-join": "round" },
      paint: { "line-color": "#ffffff", "line-width": 6 },
    },
    {
      id: "track-line",
      type: "line",
      source: "track",
      layout: { "line-cap": "round", "line-join": "round" },
      paint: { "line-color": "#7a3e9d", "line-width": 3.5 },
    },
    {
      id: "route-casing",
      type: "line",
      source: "route-lines",
      layout: { "line-cap": "round", "line-join": "round" },
      paint: { "line-color": "#ffffff", "line-width": 10, "line-opacity": 0.95 },
    },
    {
      id: "route-line",
      type: "line",
      source: "route-lines",
      filter: ["!=", ["get", "kind"], "walk"],
      layout: { "line-cap": "round", "line-join": "round" },
      paint: { "line-color": ["get", "color"], "line-width": ["case", ["get", "active"], 7, 5] },
    },
    {
      id: "route-walk",
      type: "line",
      source: "route-lines",
      filter: ["==", ["get", "kind"], "walk"],
      layout: { "line-cap": "round", "line-join": "round" },
      paint: { "line-color": "#526478", "line-width": 4, "line-dasharray": [1, 1.6] },
    },
    {
      id: "route-points",
      type: "circle",
      source: "route-points",
      paint: { "circle-radius": 8, "circle-color": ["get", "color"], "circle-stroke-color": "#ffffff", "circle-stroke-width": 3 },
    },
    {
      id: "family-dots",
      type: "circle",
      source: "family",
      filter: ["!", ["has", "meet"]],
      paint: {
        "circle-radius": 9,
        "circle-color": ["get", "color"],
        "circle-opacity": ["case", ["get", "stale"], 0.45, 1],
        "circle-stroke-color": "#ffffff",
        "circle-stroke-width": 3,
      },
    },
    {
      id: "family-meet",
      type: "circle",
      source: "family",
      filter: ["has", "meet"],
      paint: { "circle-radius": 10, "circle-color": "#d8283a", "circle-stroke-color": "#ffffff", "circle-stroke-width": 3 },
    },
    {
      id: "family-labels",
      type: "symbol",
      source: "family",
      layout: {
        "text-field": ["get", "name"],
        "text-font": ["Noto Sans Bold"],
        "text-size": 13,
        "text-offset": [0, 1.4],
        "text-anchor": "top",
        "text-allow-overlap": true,
      },
      paint: { "text-color": "#1d3550", "text-halo-color": "#ffffff", "text-halo-width": 2 },
    },
    {
      id: "profile-cursor",
      type: "circle",
      source: "profile-cursor",
      paint: { "circle-radius": 7, "circle-color": "#12263c", "circle-stroke-color": "#ffffff", "circle-stroke-width": 3 },
    },
  );

  return JSON.stringify({ ...base, sources, layers: mergedLayers });
}

function skiLayersBySourceJson(rc: RunConvention): string {
  type WithSource = LayerSpecification & { source?: string };
  const out: Record<string, LayerSpecification[]> = {};
  for (const layer of skiLayers(rc) as WithSource[]) {
    const src = layer.source ?? "runs";
    const { source: _s, ...rest } = layer;
    (out[src] ??= []).push(rest as LayerSpecification);
  }
  return JSON.stringify(out);
}

const asyncMethods: Record<string, (args: unknown[], elev: SyncElevation) => Promise<unknown>> = {
  async profileStatsForRun(args, elev) {
    const [runKey, downhill = true] = args as [string, boolean?];
    const g = currentGroups.get(runKey);
    if (!g) return null;
    const lines = g.features.map((f) => (f.geometry.type === "Polygon" ? f.geometry.coordinates[0] : f.geometry.coordinates));
    if (!lines.length) return null;
    return profileStats(lines, { elevation: async (lon, lat) => elev(lon, lat) }, { downhill: !!downhill });
  },

  async profileStatsForLift(args, elev) {
    const [liftId] = args as [string];
    const lift = currentLifts.find((f) => f.properties.id === liftId) ?? currentData?.lifts.features.find((f) => f.properties.id === liftId);
    if (!lift) return null;
    return profileStats([lift.geometry.coordinates], { elevation: async (lon, lat) => elev(lon, lat) }, { downhill: false });
  },

  async profileStatsForLines(args, elev) {
    const [lines, downhill = false] = args as [Position[][], boolean?];
    return profileStats(lines, { elevation: async (lon, lat) => elev(lon, lat) }, { downhill: !!downhill });
  },

  async runStartEndpoint(args, elev) {
    const [runKey] = args as [string];
    const g = currentGroups.get(runKey);
    if (!g) return null;
    return runStartEndpoint(g, async (lon, lat) => elev(lon, lat));
  },

  async liftBottomEndpoint(args, elev) {
    const [liftId] = args as [string];
    const lift = currentLifts.find((f) => f.properties.id === liftId) ?? currentData?.lifts.features.find((f) => f.properties.id === liftId);
    if (!lift) return null;
    return liftBottomEndpoint(lift, async (lon, lat) => elev(lon, lat));
  },

  async describeNearCurrentArea(args, elev) {
    const [lon, lat] = args as [number, number];
    if (!currentData) return null;
    if (!currentLandmarks) {
      if (!currentEndHeights) {
        currentEndHeights = await sampleEndHeights(currentData, async (x, y) => elev(x, y));
      }
      const marks: Landmark[] = [];
      for (const f of currentData.lifts.features) {
        const c = f.geometry.coordinates;
        if (c.length < 2) continue;
        const { start, end } = currentEndHeights(c);
        const label = f.properties.label || "de lift";
        const [bottom, top] = start <= end ? [c[0], c[c.length - 1]] : [c[c.length - 1], c[0]];
        marks.push({ kind: "bottom", label, lon: bottom[0], lat: bottom[1] }, { kind: "top", label, lon: top[0], lat: top[1] });
      }
      for (const f of currentData.runs.features) {
        if (f.geometry.type !== "LineString" || f.properties.outside || !(f.properties.name || f.properties.ref)) continue;
        const label = `${runKind(f.properties, currentRc)} ${f.properties.label}`;
        for (const p of densify(f.geometry.coordinates, 40).points) {
          marks.push({ kind: "run", label, lon: p[0], lat: p[1] });
        }
      }
      currentLandmarks = marks;
    }
    return describeNear(lon, lat, currentLandmarks);
  },

  async planRoute(args, elev): Promise<RoutePlanOutcome> {
    const [from, to, max = "all"] = args as [Endpoint, Endpoint, MaxDifficulty?];
    if (!currentData) return { ok: false, error: "no-route" };
    if (!currentEndHeights) {
      currentEndHeights = await sampleEndHeights(currentData, async (lon, lat) => elev(lon, lat));
    }
    let graph = currentGraphs.get(max);
    if (!graph) {
      graph = buildGraph(currentData, currentEndHeights, max);
      currentGraphs.set(max, graph);
    }
    const found = findRoute(graph, from, to);
    if (typeof found === "string") return { ok: false, error: found };
    return { ok: true, result: found, legs: summarizeRoute(found.steps) };
  },

  async planFlight(args, elev): Promise<FlightKey[]> {
    const [series] = args as [{ points: Position[]; distances: number[] }];
    return planFlight(series, async (lon, lat) => elev(lon, lat));
  },
};

export const SkiCore = {
  // Gebiedenindex & zoeken
  loadAreas(areasJson: string): number {
    areas = JSON.parse(areasJson) as SkiArea[];
    areasById = new Map(areas.map((a) => [a.id, a]));
    searchableAreas = prepare(areas);
    return areas.length;
  },

  searchAreas(query: string, limit = 20): string {
    return JSON.stringify(searchAreas(searchableAreas, query, limit));
  },

  nearestArea(lon: number, lat: number): string {
    return JSON.stringify(nearestArea(areas, lon, lat));
  },

  nearbyAreas(areaId: string, limit = 6, maxKm = 25): string {
    const area = areasById.get(areaId);
    if (!area) return "[]";
    return JSON.stringify(nearbyAreas(areas, area, limit, maxKm));
  },

  areasInView(bboxJson: string, limit = 10, excludeId: string | null = null): string {
    const bbox = JSON.parse(bboxJson) as [number, number, number, number];
    return JSON.stringify(areasInView(areas, bbox, limit, excludeId ?? undefined));
  },

  pointInShape(shapeJson: string, lon: number, lat: number): boolean {
    const shape = JSON.parse(shapeJson) as AreaShape;
    return pointInShape(shape, lon, lat);
  },

  countryName(code: string): string {
    return countryName(code);
  },

  areaPlace(areaJson: string): string {
    return areaPlace(JSON.parse(areaJson) as SkiArea);
  },

  composition(areaJson: string): string {
    return JSON.stringify(composition(JSON.parse(areaJson) as SkiArea));
  },

  // Gebied laden & lijsten
  loadArea(areaId: string, dataJson: string, shapeJson: string | null, rc: RunConvention): string {
    const data = JSON.parse(dataJson) as AreaData;
    const shape = shapeJson ? (JSON.parse(shapeJson) as AreaShape) : null;
    return JSON.stringify(setLoadedArea(areaId, data, shape, rc));
  },

  loadMergedAreas(entriesJson: string, primaryAreaId: string, primaryShapeJson: string | null, rc: RunConvention): string {
    const entries = JSON.parse(entriesJson) as { area: SkiArea; data: AreaData }[];
    const merged = mergeAreaData(entries);
    const primary = entries.find((e) => e.area.id === primaryAreaId)?.data ?? merged;
    const shape = primaryShapeJson ? (JSON.parse(primaryShapeJson) as AreaShape) : null;
    const summary = setLoadedArea(primaryAreaId, merged, shape, rc, primary);
    return JSON.stringify({ summary, data: merged });
  },

  listedRuns(): string {
    return JSON.stringify(currentRuns.map((g) => toRunSummary(g, currentRc)));
  },

  listedLifts(): string {
    return JSON.stringify(currentLifts.map(toLiftSummary));
  },

  filterRuns(query: string): string {
    return JSON.stringify(filterRuns(currentRuns, query, currentRc).map((g) => toRunSummary(g, currentRc)));
  },

  filterLifts(query: string): string {
    return JSON.stringify(filterLifts(currentLifts, query).map(toLiftSummary));
  },

  runGroup(key: string): string {
    const g = currentGroups.get(key);
    if (!g) return "null";
    return JSON.stringify({ summary: toRunSummary(g, currentRc), features: g.features });
  },

  liftById(id: string): string {
    const f = currentData?.lifts.features.find((l) => l.properties.id === id);
    if (!f) return "null";
    return JSON.stringify({ summary: toLiftSummary(f), feature: f });
  },

  runMeta(key: string): string {
    const g = currentGroups.get(key);
    if (!g) return "null";
    const lines = g.features.map((f) => (f.geometry.type === "Polygon" ? f.geometry.coordinates[0] : f.geometry.coordinates));
    return JSON.stringify({ featureCount: g.features.length, bounds: boundsOf(lines) });
  },

  liftBounds(id: string): string {
    const f = currentLifts.find((l) => l.properties.id === id) ?? currentData?.lifts.features.find((l) => l.properties.id === id);
    if (!f) return "null";
    return JSON.stringify(boundsOf([f.geometry.coordinates]));
  },

  // Plekken (POIs)
  poisFromTileBase64(base64: string, z: number, x: number, y: number): string {
    return JSON.stringify(poisFromTile(base64ToBytes(base64), z, x, y));
  },

  dedupePois(poisJson: string): string {
    return JSON.stringify(dedupePois(JSON.parse(poisJson) as Poi[]));
  },

  annotatePois(poisJson: string, maxMeters = 150): string {
    const pois = JSON.parse(poisJson) as Poi[];
    const lines: { name: string; coords: [number, number][] }[] = [];
    if (currentData) {
      for (const f of currentData.runs.features) {
        if (f.geometry.type !== "LineString") continue;
        const p = f.properties;
        const label = p.label || p.name;
        if (!label) continue;
        lines.push({ name: label, coords: densify(f.geometry.coordinates, 50).points as [number, number][] });
      }
      for (const f of currentData.lifts.features) {
        const label = f.properties.label || f.properties.name;
        if (!label) continue;
        lines.push({ name: label, coords: densify(f.geometry.coordinates, 50).points as [number, number][] });
      }
    }
    return JSON.stringify(annotatePois(pois, lines, maxMeters));
  },

  searchPois(poisJson: string, query: string, limit = 40, fromLon: number | null = null, fromLat: number | null = null): string {
    const pois = JSON.parse(poisJson) as Poi[];
    const from: [number, number] | null = fromLon !== null && fromLat !== null ? [fromLon, fromLat] : null;
    return JSON.stringify(searchPois(pois, query, limit, from));
  },

  poiKindLabel(kind: string): string {
    return POI_KINDS[kind as keyof typeof POI_KINDS]?.label ?? "Plek";
  },

  // Kaartstijl & GeoJSON-bronnen voor MapLibre Native
  nativeBaseStyle(): string {
    return nativeBaseStyleJson();
  },

  fullNativeMapStyle(rc: RunConvention): string {
    return fullNativeMapStyleJson(rc);
  },

  clearLoadedArea(): void {
    currentAreaId = null;
    currentData = null;
    currentGroups = new Map();
    currentRuns = [];
    currentLifts = [];
    currentEndHeights = null;
    currentGraphs = new Map();
    currentLandmarks = null;
  },

  runsGeoJSON(): string {
    return JSON.stringify(currentData?.runs ?? EMPTY_FC);
  },

  liftsGeoJSON(): string {
    return JSON.stringify(currentData?.lifts ?? EMPTY_FC);
  },

  stationsGeoJSON(): string {
    return JSON.stringify(currentData?.stations ?? EMPTY_FC);
  },

  worldAreasGeoJSON(hiddenAreaId: string | null = null): string {
    return JSON.stringify({
      type: "FeatureCollection",
      features: areas
        .filter((a) => a.id !== hiddenAreaId)
        .map((a) => ({
          type: "Feature",
          geometry: { type: "Point", coordinates: a.p },
          properties: { id: a.id, name: a.n, km: a.km },
        })),
    });
  },

  /**
   * Kaartlagen (pistes, liften, stations) voor meerdere gebieden tegelijk, zonder de geladen
   * gebiedsstatus (lijsten, routeplanner) aan te raken. Het eerst genoemde gebied wint bij dubbele stukken.
   */
  mergedAreasGeoJSON(entriesJson: string): string {
    const entries = JSON.parse(entriesJson) as { area: SkiArea; data: AreaData }[];
    const merged = mergeAreaData(entries);
    return JSON.stringify({
      runs: JSON.stringify(merged.runs),
      lifts: JSON.stringify(merged.lifts),
      stations: JSON.stringify(merged.stations),
    });
  },

  placesGeoJSON(poisJson: string, areaId: string | null = null): string {
    const pois = JSON.parse(poisJson) as Poi[];
    return JSON.stringify({
      type: "FeatureCollection",
      features: pois
        .filter((p) => SHOWN_PLACES.has(p.kind))
        .map((p) => ({
          type: "Feature",
          geometry: { type: "Point", coordinates: [p.lon, p.lat] },
          properties: {
            id: p.id,
            name: p.name !== POI_KINDS[p.kind]?.label ? p.name : "",
            kind: p.kind,
            icon: `poi-${p.kind}`,
            area: areaId ?? "",
            color: PLACE_COLORS[p.kind] ?? "#526478",
            food: p.kind === "restaurant" || p.kind === "hut" || p.kind === "cafe" || p.kind === "bar",
          },
        })),
    });
  },

  routeGeoJSON(
    outcomeJson: string | null,
    activeLegIndex: number | null,
    fromJson: string | null,
    toJson: string | null,
    rc: RunConvention,
  ): string {
    const outcome = outcomeJson ? (JSON.parse(outcomeJson) as RoutePlanOutcome) : null;
    const from = fromJson ? (JSON.parse(fromJson) as Endpoint) : null;
    const to = toJson ? (JSON.parse(toJson) as Endpoint) : null;
    const activeCoords =
      activeLegIndex !== null && outcome?.ok && outcome.legs && outcome.legs[activeLegIndex]?.coords
        ? outcome.legs[activeLegIndex].coords!
        : [];
    const activeSet = new Set(activeCoords.map((pt) => JSON.stringify(pt[0])));

    const lineFeatures: unknown[] = [];
    if (outcome?.ok && outcome.result) {
      for (const l of outcome.result.lines) {
        const color =
          l.kind === "lift" ? "#232a33" : l.kind === "walk" ? "#526478" : difficultyHex((l.difficulty as Difficulty) ?? "unknown", rc);
        lineFeatures.push({
          type: "Feature",
          geometry: { type: "LineString", coordinates: l.coords },
          properties: { kind: l.kind, color, active: activeSet.has(JSON.stringify(l.coords[0])) },
        });
      }
    }

    const pointFeatures: unknown[] = [];
    if (from) {
      pointFeatures.push({ type: "Feature", geometry: { type: "Point", coordinates: [from.lon, from.lat] }, properties: { color: "#1f9a4b" } });
    }
    if (to) {
      pointFeatures.push({ type: "Feature", geometry: { type: "Point", coordinates: [to.lon, to.lat] }, properties: { color: "#d8283a" } });
    }

    return JSON.stringify({
      lines: JSON.stringify({ type: "FeatureCollection", features: lineFeatures }),
      points: JSON.stringify({ type: "FeatureCollection", features: pointFeatures }),
    });
  },

  skiLayersBySource(rc: RunConvention): string {
    return skiLayersBySourceJson(rc);
  },

  worldAreaLayers(): string {
    return JSON.stringify(worldAreaLayers());
  },

  tileRange(bboxJson: string, zoom: number): string {
    return JSON.stringify(tileRange(JSON.parse(bboxJson) as [number, number, number, number], zoom));
  },

  offlineBbox(pointsJson: string, fallbackJson: string, pad = 0.25): string {
    return JSON.stringify(
      offlineBbox(JSON.parse(pointsJson) as [number, number][], JSON.parse(fallbackJson) as [number, number, number, number], pad),
    );
  },

  demTileUrl(): string {
    return DEM_TILE_URL;
  },

  demZoom(): number {
    return DEM_ZOOM;
  },

  decodeTerrarium(r: number, g: number, b: number): number {
    return decodeTerrarium(r, g, b);
  },

  distanceMeters(lon1: number, lat1: number, lon2: number, lat2: number): number {
    return distanceMeters([lon1, lat1], [lon2, lat2]);
  },

  // Hoogteprofiel-hulpfuncties & vluchtinterpolatie
  niceStep(range: number): number {
    return niceStep(range);
  },

  profileSegments(n: number, breaksJson: string): string {
    return JSON.stringify(profileSegments(n, JSON.parse(breaksJson) as number[]));
  },

  steepRuns(seriesJson: string, i: number, j: number): string {
    const series = JSON.parse(seriesJson) as Pick<ProfileStats["series"], "distances" | "gradients">;
    return JSON.stringify(steepRuns(series, i, j));
  },

  steepRunsForSeries(seriesJson: string): string {
    const series = JSON.parse(seriesJson) as ProfileStats["series"];
    const out: { seg: number; c: number; i: number; j: number }[] = [];
    const segs = profileSegments(series.distances.length, series.breaks);
    segs.forEach(([i, j], segIdx) => {
      for (const r of steepRuns(series, i, j)) {
        out.push({ seg: segIdx, c: r.c, i: r.i, j: r.j });
      }
    });
    return JSON.stringify(out);
  },

  frameAt(keysJson: string, dist: number): string {
    return JSON.stringify(frameAt(JSON.parse(keysJson) as FlightKey[], dist));
  },

  // Moeilijkheid, liften, delen & opmaak
  difficultyStyle(difficulty: string, rc: RunConvention): string {
    const d = difficulty as RunProps["difficulty"];
    const st = difficultyStyle(d, rc);
    return JSON.stringify({ ...st, hex: difficultyHex(d, rc) });
  },

  exceedsDifficulty(difficulty: string, max: MaxDifficulty): boolean {
    if (difficulty === "unknown") return false;
    return exceeds(difficulty as Difficulty, max);
  },

  colorName(color: PisteColor, rc: RunConvention): string {
    return colorName(color, rc);
  },

  liftTypeLabel(type: string, occupancy: number | null = null): string {
    return liftTypeLabel(type, occupancy);
  },

  sharedLink(base: string, sharedJson: string): string {
    return sharedLink(base, JSON.parse(sharedJson) as Shared);
  },

  parseShared(hash: string): string {
    return JSON.stringify(parseShared(hash));
  },

  describeNear(lon: number, lat: number, marksJson: string): string {
    return JSON.stringify(describeNear(lon, lat, JSON.parse(marksJson) as Landmark[]));
  },

  suggestedMeetTime(timestampMs: number): string {
    return suggestedMeetTime(new Date(timestampMs));
  },

  leaveBy(meetTime: string, travelSeconds: number, timestampMs: number): string {
    return JSON.stringify(leaveBy(meetTime, travelSeconds, new Date(timestampMs)));
  },

  formatMeters(m: number): string {
    return meters(m);
  },
  formatDistance(m: number): string {
    return distance(m);
  },
  formatKm(v: number): string {
    return km(v);
  },
  formatPercent(p: number): string {
    return percent(p);
  },
  formatCount(n: number): string {
    return count(n);
  },
  formatMinutes(min: number): string {
    return minutes(min);
  },

  // Asynchrone brug voor functies met hoogtecallback (microtasks lopen direct af in JSC)
  callAsync(
    method: string,
    argsJson: string,
    elev: SyncElevation,
    onResolve: (json: string) => void,
    onReject: (message: string) => void,
  ): void {
    const fn = asyncMethods[method];
    if (!fn) {
      onReject(`Onbekende SkiCore async-methode: ${method}`);
      return;
    }
    let parsed: unknown[];
    try {
      parsed = JSON.parse(argsJson) as unknown[];
    } catch (err) {
      onReject(`Ongeldige argumenten voor ${method}: ${String(err)}`);
      return;
    }
    Promise.resolve()
      .then(() => fn(parsed, elev))
      .then(
        (res) => onResolve(JSON.stringify(res)),
        (err) => onReject(err instanceof Error ? `${err.name}: ${err.message}` : String(err)),
      );
  },
};

(globalThis as Record<string, unknown>).SkiCore = SkiCore;
