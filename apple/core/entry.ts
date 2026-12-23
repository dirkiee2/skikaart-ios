import { base64ToBytes } from "./polyfills";
import { VectorTile } from "@mapbox/vector-tile";
import { PbfReader } from "pbf";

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
import { mergeAreaData, nearbyAreas } from "../../shared/data/multiArea";
import { browseAreasInView } from "./browseAreas";
import { offlineBbox, tileRange } from "../../shared/data/offline";
import { POI_KINDS, annotatePois, dedupePois, poiDistanceMeters, poisFromTile, searchPois, type Poi } from "../../shared/data/pois";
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
  error?: RouteError | "missing-elevation" | "difficulty";
  result?: RouteResult;
  legs?: RouteLeg[];
}

// Staat binnen één JSContext: grote GeoJSON blijft in JS, Swift ontvangt compacte resultaten.
let areas: SkiArea[] = [];
let areasById = new Map<string, SkiArea>();
let searchableAreas: SearchableArea[] = [];

let currentAreaId: string | null = null;
let currentData: AreaData | null = null;
let primaryData: AreaData | null = null;
let currentRc: RunConvention = "e";
let currentGroups = new Map<string, RunGroup>();
let currentRuns: RunGroup[] = [];
let currentLifts: LiftFeature[] = [];
let currentEndHeights: EndHeights | null = null;
let currentLandmarks: Landmark[] | null = null;

// Geen profiel als er een hoogte ontbreekt. DEMStore geeft 0 terug voor een tegel die niet geladen is,
// en een half profiel toont anders duizenden meters hoogteverschil.
async function measuredProfile(lines: Position[][], elev: (lon: number, lat: number) => number, downhill: boolean) {
  let missing = false;
  const stats = await profileStats(lines, {
    elevation: async (lon, lat) => {
      const h = elev(lon, lat);
      if (!Number.isFinite(h) || h === 0) missing = true;
      return h;
    },
  }, { downhill });
  return missing ? null : stats;
}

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
  primaryData = listData;
  currentRc = rc;
  currentGroups = groupRuns(listData);
  const inArea: AreaTest = shape ? (p: Position) => pointInShape(shape, p[0], p[1]) : null;
  currentRuns = listedRuns(currentGroups, inArea);
  currentLifts = listedLifts(listData, inArea);
  currentEndHeights = null;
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

type NativePoi = Omit<Poi, "kind"> & { kind: string };

/** Pleksoorten die een rond icoontje op de kaart krijgen (moet gelijk lopen met `PoiMapIcons.kinds`). */
const SHOWN_PLACES = new Set([
  "restaurant",
  "hut",
  "cafe",
  "bar",
  "viewpoint",
  "peak",
  "toilets",
  "medical",
  "shelter",
  "parking",
  "shop",
  "info",
  "bus",
]);
/** Bergplekken die al bij overzichtszoom (11.2+) op de piste mogen verschijnen. */
const MOUNTAIN_PLACES = new Set(["restaurant", "hut", "cafe", "bar", "viewpoint", "toilets", "medical", "shelter"]);
const FOOD_PLACES = new Set(["restaurant", "hut", "cafe", "bar"]);

const PLACE_COLORS: Record<string, string> = {
  restaurant: "#b5541d",
  hut: "#b5541d",
  cafe: "#b5541d",
  bar: "#7a3e9d",
  viewpoint: "#2c4a70",
  peak: "#5b6b7c",
  toilets: "#1a66d1",
  medical: "#d8283a",
  shelter: "#54687d",
  parking: "#356396",
  shop: "#19877b",
  info: "#46698c",
  bus: "#4c63a6",
};

const EXTRA_KIND_LABELS: Record<string, string> = {
  place: "Buurtschap of gebiedsdeel",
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

/** Past een enkele basis- of skilaag aan naar het donkere alpiene nachtpalet met hoog contrast. */
function toDarkLayer(raw: Record<string, unknown>, runColorExpr: unknown): Record<string, unknown> {
  const id = String(raw.id ?? "");
  const paint = { ...((raw.paint as Record<string, unknown>) ?? {}) };

  const darkRunColor: unknown = [
    "match",
    runColorExpr,
    "#1f9a4b",
    "#29c765",
    "#1f6fd6",
    "#3d93ff",
    "#d8283a",
    "#ff475a",
    "#15191e",
    "#10141a",
    "#ea7a12",
    "#ff9633",
    "#8793a0",
    "#9db0c4",
    runColorExpr,
  ];
  const isBlackRun: unknown = ["==", runColorExpr, "#15191e"];

  switch (id) {
    case "background":
      paint["background-color"] = "#0f1722";
      break;
    case "landcover-ice":
      paint["fill-color"] = "#152336";
      break;
    case "landcover-rock":
      paint["fill-color"] = "#1a222d";
      paint["fill-opacity"] = 0.85;
      break;
    case "landuse-settlement":
      paint["fill-color"] = "#182230";
      break;
    case "landcover-wood":
      paint["fill-color"] = "#132623";
      paint["fill-outline-color"] = "#1c3631";
      paint["fill-opacity"] = 0.88;
      break;
    case "hillshade":
      paint["hillshade-exaggeration"] = 0.55;
      paint["hillshade-shadow-color"] = "#050a11";
      paint["hillshade-highlight-color"] = "#364d68";
      paint["hillshade-accent-color"] = "#1f3045";
      break;
    case "water":
      paint["fill-color"] = "#143456";
      break;
    case "waterway":
      paint["line-color"] = "#1c4a78";
      break;
    case "roads-casing":
      paint["line-color"] = "#090e16";
      break;
    case "roads":
      paint["line-color"] = "#2b394a";
      break;
    case "buildings":
      paint["fill-color"] = "#202b3a";
      paint["fill-outline-color"] = "#2e3d52";
      break;
    case "peaks":
      paint["text-color"] = "#a7bed6";
      paint["text-halo-color"] = "rgba(15,23,34,0.92)";
      paint["text-halo-width"] = 1.6;
      break;
    case "places":
      paint["text-color"] = "#dbe6f2";
      paint["text-halo-color"] = "rgba(15,23,34,0.92)";
      paint["text-halo-width"] = 1.8;
      break;
    case "run-areas":
      paint["fill-color"] = darkRunColor;
      paint["fill-opacity"] = 0.22;
      break;
    case "run-selected-glow":
      paint["line-color"] = ["case", isBlackRun, "#d2ddeb", darkRunColor];
      paint["line-opacity"] = 0.65;
      break;
    case "run-casing":
      // Zwarte pistes krijgen een lichte rand op de donkere kaart zodat ze altijd scherp afsteken.
      paint["line-color"] = ["case", isBlackRun, "#d2ddeb", "#090f17"];
      paint["line-opacity"] = 0.94;
      break;
    case "run-lines":
    case "run-lines-dashed":
    case "run-lines-tour":
      paint["line-color"] = darkRunColor;
      break;
    case "run-labels":
      paint["text-color"] = ["case", isBlackRun, "#f1f5f9", darkRunColor];
      paint["text-halo-color"] = "#090f17";
      paint["text-halo-width"] = 2.0;
      break;
    case "lift-casing":
      paint["line-color"] = "#090f17";
      paint["line-opacity"] = 0.92;
      break;
    case "lift-selected-glow":
      paint["line-color"] = "#94a3b8";
      paint["line-opacity"] = 0.55;
      break;
    case "lift-lines":
      paint["line-color"] = "#d0dae6";
      break;
    case "stations":
      paint["circle-color"] = "#111924";
      paint["circle-stroke-color"] = "#d0dae6";
      paint["circle-stroke-width"] = 1.7;
      break;
    case "lift-labels":
      paint["text-color"] = "#e2e8f0";
      paint["text-halo-color"] = "#090f17";
      paint["text-halo-width"] = 2.0;
      break;
    case "world-clusters":
      paint["circle-color"] = "#162335";
      paint["circle-stroke-color"] = "#7fb3f5";
      paint["circle-stroke-width"] = 1.7;
      break;
    case "world-cluster-count":
      paint["text-color"] = "#eff6ff";
      break;
    case "world-points":
      paint["circle-color"] = "#60a5fa";
      paint["circle-stroke-color"] = "#0b111a";
      paint["circle-stroke-width"] = 1.6;
      break;
    case "world-labels":
      paint["text-color"] = "#e4eef9";
      paint["text-halo-color"] = "#090f17";
      paint["text-halo-width"] = 1.8;
      break;
    default:
      break;
  }

  return { ...raw, paint };
}

/**
 * Volledige MapLibre-stijl voor iOS met alle lege GeoJSON-bronnen en lagen al in de juiste z-volgorde.
 * MapLibre Native parseert alle expressies, filters, halo's en clustering rechtstreeks in C++.
 */
function fullNativeMapStyleJson(rc: RunConvention, dark = false): string {
  const base = baseStyle("", DEM_TILE_URL);
  const sources: Record<string, unknown> = { ...base.sources };
  delete sources.contours;
  sources["world-areas"] = { type: "geojson", data: EMPTY_FC, cluster: true, clusterMaxZoom: 5, clusterRadius: 38 };
  sources["runs"] = { type: "geojson", data: EMPTY_FC };
  sources["skied-runs"] = { type: "geojson", data: EMPTY_FC };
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
  const runLineLayer = ski.find((l) => l.id === "run-lines") as { paint?: { "line-color"?: unknown } } | undefined;
  const runColorExpr = runLineLayer?.paint?.["line-color"] ?? "#1f6fd6";

  const isLabel = (l: LayerSpecification) => l.type === "symbol" && l.id !== "lift-direction";
  const underPeaks = ski.filter((l) => !isLabel(l));
  const overPeaks = ski.filter((l) => isLabel(l));

  const peaksIndex = baseLayers.findIndex((l) => l.id === "peaks");
  const combined: Record<string, unknown>[] = (
    peaksIndex >= 0
      ? [...baseLayers.slice(0, peaksIndex), ...underPeaks, ...baseLayers.slice(peaksIndex), ...overPeaks]
      : [...baseLayers, ...underPeaks, ...overPeaks]
  ) as unknown as Record<string, unknown>[];

  combined.push(...(worldAreaLayers() as unknown as Record<string, unknown>[]));

  const mergedLayers: unknown[] = dark ? combined.map((l) => toDarkLayer(l, runColorExpr)) : combined;

  // Subtiele groene gloed onder de pistes die de gebruiker al heeft geskied (#7, schakelbaar via Kaartlagen).
  const skiedRunsGlowLayer = {
    id: "skied-runs-glow",
    type: "line",
    source: "skied-runs",
    layout: { "line-cap": "round", "line-join": "round" },
    paint: {
      "line-color": dark ? "#34d399" : "#16a34a",
      "line-width": ["interpolate", ["linear"], ["zoom"], 10, 7, 13, 11, 16, 15],
      "line-opacity": dark ? 0.55 : 0.42,
      "line-blur": 2.5,
    },
  };
  const runCasingIdx = mergedLayers.findIndex((l) => (l as { id?: string }).id === "run-casing");
  if (runCasingIdx >= 0) {
    mergedLayers.splice(runCasingIdx, 0, skiedRunsGlowLayer);
  } else {
    mergedLayers.push(skiedRunsGlowLayer);
  }

  // Vullaag van de pistekiezer: de geselecteerde piste vult zich bergafwaarts (features komen van de app).
  sources["run-fill"] = { type: "geojson", data: EMPTY_FC };
  const runFillLayers = [
    {
      id: "run-fill-casing",
      type: "line",
      source: "run-fill",
      filter: ["!=", ["geometry-type"], "Point"],
      layout: { "line-cap": "round", "line-join": "round" },
      paint: {
        "line-color": dark ? "rgba(255,255,255,0.6)" : "#ffffff",
        "line-width": ["interpolate", ["linear"], ["zoom"], 12, 8, 16, 14],
      },
    },
    {
      id: "run-fill",
      type: "line",
      source: "run-fill",
      filter: ["!=", ["geometry-type"], "Point"],
      layout: { "line-cap": "round", "line-join": "round" },
      paint: {
        "line-color": ["get", "color"],
        "line-width": ["interpolate", ["linear"], ["zoom"], 12, 5, 16, 9],
      },
    },
    {
      id: "run-fill-points",
      type: "circle",
      source: "run-fill",
      filter: ["==", ["geometry-type"], "Point"],
      paint: {
        "circle-radius": ["match", ["get", "role"], "start", 6, 4.5],
        "circle-color": "#ffffff",
        "circle-stroke-color": dark ? "#090f17" : "#12263c",
        "circle-stroke-width": 2.5,
      },
    },
  ];
  // Direct onder de eerste labellaag na run-casing, zodat de vulling nooit over piek- of plaatsnamen valt.
  const afterCasing = mergedLayers.findIndex((l) => (l as { id?: string }).id === "run-casing") + 1;
  const firstLabelIdx = mergedLayers.findIndex(
    (l, i) => i >= afterCasing && (l as { type?: string }).type === "symbol",
  );
  if (firstLabelIdx >= 0) {
    mergedLayers.splice(firstLabelIdx, 0, ...runFillLayers);
  } else {
    mergedLayers.push(...runFillLayers);
  }

  const halo = dark ? "#090f17" : "#ffffff";
  const routeLineColor = dark
    ? [
        "match",
        ["get", "color"],
        "#232a33",
        "#e2e8f0",
        "#15191e",
        "#cbd5e1",
        "#1f6fd6",
        "#3d93ff",
        "#d8283a",
        "#ff475a",
        "#1f9a4b",
        "#29c765",
        "#ea7a12",
        "#ff9633",
        ["get", "color"],
      ]
    : ["get", "color"];

  mergedLayers.push(
    {
      // Bergplekken (hutten, restaurants, barren, uitzicht, wc, EHBO): al zichtbaar vanaf gebiedsoverzicht.
      id: "places-dots",
      type: "symbol",
      source: "places",
      minzoom: 10.5,
      filter: ["==", ["get", "tier"], 1],
      layout: {
        "icon-image": ["get", "icon"],
        "icon-size": ["interpolate", ["linear"], ["zoom"], 10.5, 0.56, 12.5, 0.78, 14.5, 0.96, 16, 1.05],
        "icon-allow-overlap": false,
        "icon-padding": 4,
        "symbol-sort-key": ["get", "priority"],
      },
    },
    {
      // Dal- en serviceplekken (dorpsrestaurants, parkeren, skiverhuur, info, skibus, toppen): bij inzoomen.
      id: "places-dots-detail",
      type: "symbol",
      source: "places",
      minzoom: 13.4,
      filter: ["==", ["get", "tier"], 2],
      layout: {
        "icon-image": ["get", "icon"],
        "icon-size": ["interpolate", ["linear"], ["zoom"], 13.4, 0.72, 15, 0.88, 16.5, 1.0],
        "icon-allow-overlap": false,
        "icon-padding": 2,
        "symbol-sort-key": ["get", "priority"],
      },
    },
    {
      id: "places-labels",
      type: "symbol",
      source: "places",
      minzoom: 13.8,
      filter: ["!=", ["get", "name"], ""],
      layout: {
        "text-field": ["get", "name"],
        "text-font": ["Noto Sans Regular"],
        "text-size": 11,
        "text-offset": [0, 1.35],
        "text-anchor": "top",
        "text-max-width": 8,
        "text-optional": true,
        "symbol-sort-key": ["get", "priority"],
      },
      paint: {
        "text-color": dark ? "#e2ebf5" : "#3e4a59",
        "text-halo-color": halo,
        "text-halo-width": dark ? 1.8 : 1.5,
      },
    },
    {
      id: "track-lift-casing",
      type: "line",
      source: "track",
      filter: ["==", ["get", "kind"], "lift"],
      layout: { "line-cap": "round", "line-join": "round" },
      paint: { "line-color": halo, "line-width": 5.5, "line-opacity": 0.9 },
    },
    {
      id: "track-lift",
      type: "line",
      source: "track",
      filter: ["==", ["get", "kind"], "lift"],
      layout: { "line-cap": "round", "line-join": "round" },
      paint: {
        "line-color": ["coalesce", ["get", "color"], dark ? "#cbd5e1" : "#334155"],
        "line-width": 3,
        "line-dasharray": [2.2, 1.8],
      },
    },
    {
      id: "track-casing",
      type: "line",
      source: "track",
      filter: ["all", ["!=", ["get", "kind"], "lift"], ["!=", ["geometry-type"], "Point"]],
      layout: { "line-cap": "round", "line-join": "round" },
      paint: {
        "line-color": halo,
        "line-width": ["coalesce", ["get", "casingWidth"], 7.5],
        "line-opacity": ["coalesce", ["get", "opacity"], 0.92],
      },
    },
    {
      id: "track-line",
      type: "line",
      source: "track",
      filter: ["all", ["!=", ["get", "kind"], "lift"], ["!=", ["geometry-type"], "Point"]],
      layout: { "line-cap": "round", "line-join": "round" },
      paint: {
        "line-color": ["coalesce", ["get", "color"], dark ? "#38bdf8" : "#007aff"],
        "line-width": ["coalesce", ["get", "width"], 4.5],
        "line-opacity": ["coalesce", ["get", "opacity"], 1],
      },
    },
    {
      id: "track-points",
      type: "circle",
      source: "track",
      filter: ["==", ["geometry-type"], "Point"],
      paint: {
        "circle-radius": ["coalesce", ["get", "radius"], 6],
        "circle-color": ["coalesce", ["get", "color"], "#22c55e"],
        "circle-stroke-color": halo,
        "circle-stroke-width": 2.5,
      },
    },
    {
      id: "route-casing",
      type: "line",
      source: "route-lines",
      layout: { "line-cap": "round", "line-join": "round" },
      paint: { "line-color": halo, "line-width": 10, "line-opacity": 0.95 },
    },
    {
      id: "route-line",
      type: "line",
      source: "route-lines",
      filter: ["!=", ["get", "kind"], "walk"],
      layout: { "line-cap": "round", "line-join": "round" },
      paint: { "line-color": routeLineColor, "line-width": ["case", ["get", "active"], 7, 5] },
    },
    {
      id: "route-walk",
      type: "line",
      source: "route-lines",
      filter: ["==", ["get", "kind"], "walk"],
      layout: { "line-cap": "round", "line-join": "round" },
      paint: { "line-color": dark ? "#94a3b8" : "#526478", "line-width": 4, "line-dasharray": [1, 1.6] },
    },
    {
      id: "route-points",
      type: "circle",
      source: "route-points",
      paint: { "circle-radius": 8, "circle-color": ["get", "color"], "circle-stroke-color": halo, "circle-stroke-width": 3 },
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
        "circle-stroke-color": halo,
        "circle-stroke-width": 3,
      },
    },
    {
      id: "family-meet",
      type: "circle",
      source: "family",
      filter: ["has", "meet"],
      paint: { "circle-radius": 10, "circle-color": dark ? "#ff475a" : "#d8283a", "circle-stroke-color": halo, "circle-stroke-width": 3 },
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
      paint: { "text-color": dark ? "#e4eef9" : "#1d3550", "text-halo-color": halo, "text-halo-width": 2 },
    },
    {
      id: "profile-cursor",
      type: "circle",
      source: "profile-cursor",
      paint: {
        "circle-radius": 7,
        "circle-color": dark ? "#60a5fa" : "#12263c",
        "circle-stroke-color": halo,
        "circle-stroke-width": 3,
      },
    },
  );

  return JSON.stringify({ ...base, sources, layers: mergedLayers });
}

function lonToTileX(lon: number, zoom: number): number {
  return Math.floor(((lon + 180) / 360) * (1 << zoom));
}

function latToTileY(lat: number, zoom: number): number {
  const rad = (lat * Math.PI) / 180;
  return Math.floor(((1 - Math.log(Math.tan(rad) + 1 / Math.cos(rad)) / Math.PI) / 2) * (1 << zoom));
}

function tileCenter(x: number, y: number, zoom: number): [number, number] {
  const n = 1 << zoom;
  const lon = ((x + 0.5) / n) * 360 - 180;
  const latRad = Math.atan(Math.sinh(Math.PI * (1 - (2 * (y + 0.5)) / n)));
  return [lon, (latRad * 180) / Math.PI];
}

/**
 * Berekent exact de vectortegels die pistes, liften en stations van het geopende gebied raken
 * (met ~250 m marge rondom voor dalparkeerplaatsen, skiverhuur en bars), gesorteerd vanuit het midden.
 */
function computeAreaPoiTiles(
  bbox: [number, number, number, number],
  centerLon: number,
  centerLat: number,
  zoom: number,
  maxTiles: number,
  areaData: AreaData | null,
): { tiles: [number, number, number][]; truncated: boolean } {
  const seen = new Map<string, [number, number, number]>();
  const addTile = (x: number, y: number) => {
    const k = `${x}/${y}`;
    if (!seen.has(k)) seen.set(k, [zoom, x, y]);
  };

  if (areaData && bbox.length === 4) {
    const padOuter = 0.005;
    const minLon = bbox[0] - padOuter;
    const minLat = bbox[1] - padOuter;
    const maxLon = bbox[2] + padOuter;
    const maxLat = bbox[3] + padOuter;
    const marginLon = 0.003;
    const marginLat = 0.0022;

    const touch = (lon: number, lat: number) => {
      if (lon < minLon || lon > maxLon || lat < minLat || lat > maxLat) return;
      const x0 = lonToTileX(lon - marginLon, zoom);
      const x1 = lonToTileX(lon + marginLon, zoom);
      const y0 = latToTileY(lat + marginLat, zoom);
      const y1 = latToTileY(lat - marginLat, zoom);
      for (let x = x0; x <= x1; x++) {
        for (let y = y0; y <= y1; y++) {
          addTile(x, y);
        }
      }
    };

    for (const f of areaData.runs.features) {
      const coords = f.geometry.type === "Polygon" ? f.geometry.coordinates[0] : f.geometry.coordinates;
      for (const [lon, lat] of coords) touch(lon, lat);
    }
    for (const f of areaData.lifts.features) {
      for (const [lon, lat] of f.geometry.coordinates) touch(lon, lat);
    }
    for (const f of areaData.stations.features) {
      const [lon, lat] = f.geometry.coordinates;
      touch(lon, lat);
    }
  }

  let list = seen.size > 0 ? [...seen.values()] : (tileRange(bbox, zoom) as [number, number, number][]);
  const cos = Math.cos((centerLat * Math.PI) / 180);
  list = list.sort((a, b) => {
    const [al, alat] = tileCenter(a[1], a[2], a[0]);
    const [bl, blat] = tileCenter(b[1], b[2], b[0]);
    const da = ((al - centerLon) * cos) ** 2 + (alat - centerLat) ** 2;
    const db = ((bl - centerLon) * cos) ** 2 + (blat - centerLat) ** 2;
    return da - db;
  });

  return { tiles: list.slice(0, maxTiles), truncated: list.length > maxTiles };
}

const PLACE_CLASSES = new Set(["village", "hamlet", "suburb", "quarter", "neighbourhood", "isolated_dwelling", "locality"]);

/**
 * Extra plekken uit OpenMapTiles-vectortegels die `shared/data/pois.ts` overslaat:
 * bakkers, supermarkten, skiverhuur/outdoor-winkels, skischolen, skipaskassa's,
 * bezienswaardigheden en benoemde buurtschappen/gebiedsdelen (zoals Idalpe, Alp Trida, Plein Sud).
 */
function extractNativeTilePois(bytes: Uint8Array, z: number, x: number, y: number): NativePoi[] {
  const base: NativePoi[] = poisFromTile(bytes, z, x, y);
  const tile = new VectorTile(new PbfReader(bytes));
  const poiLayer = tile.layers.poi;
  for (let i = 0; i < (poiLayer?.length ?? 0); i++) {
    const f = poiLayer!.feature(i);
    if (f.type !== 1) continue;
    const p = f.properties as Record<string, string | number | boolean>;
    const cls = String(p.class ?? "");
    const sub = String(p.subclass ?? "");
    const name = String(p.name ?? "").trim();

    let extraKind: string | null = null;
    if (cls === "bakery" || sub === "bakery" || sub === "ice_cream") extraKind = "cafe";
    else if (sub === "biergarten") extraKind = "bar";
    else if (sub === "food_court") extraKind = "restaurant";
    else if (
      (cls === "shop" && (sub === "outdoor" || sub === "rental" || sub === "ski_rental" || sub === "convenience")) ||
      cls === "grocery" ||
      cls === "skiing"
    ) {
      extraKind = "shop";
    } else if (cls === "shop" && sub === "ticket") {
      extraKind = "info";
    } else if (cls === "attraction" && sub === "attraction" && name) {
      extraKind = "viewpoint";
    }

    if (!extraKind) continue;
    const [lon, lat] = (f.toGeoJSON(x, y, z).geometry as GeoJSON.Point).coordinates;
    const fallbackLabel = POI_KINDS[extraKind as keyof typeof POI_KINDS]?.label ?? "Plek";
    base.push({ id: `${extraKind}:x:${f.id ?? `${z}/${x}/${y}/${i}`}`, name: name || fallbackLabel, kind: extraKind, lon, lat });
  }

  const placeLayer = tile.layers.place;
  for (let i = 0; i < (placeLayer?.length ?? 0); i++) {
    const f = placeLayer!.feature(i);
    if (f.type !== 1) continue;
    const p = f.properties as Record<string, string | number>;
    const cls = String(p.class ?? "");
    const name = String(p.name ?? "").trim();
    if (!name || !PLACE_CLASSES.has(cls)) continue;
    const [lon, lat] = (f.toGeoJSON(x, y, z).geometry as GeoJSON.Point).coordinates;
    base.push({ id: `place:${f.id ?? `${z}/${x}/${y}/${i}`}`, name, kind: "place", lon, lat });
  }

  return base;
}

const normPoi = (s: string) =>
  s
    .toLowerCase()
    .replace(/ß/g, "ss")
    .replace(/ø/g, "o")
    .replace(/ł/g, "l")
    .replace(/æ/g, "ae")
    .replace(/œ/g, "oe")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/['’`´]/g, "")
    .replace(/[^\p{L}\p{N}]+/gu, " ")
    .trim();

const expandPoiUmlauts = (s: string) =>
  normPoi(s.normalize("NFC").toLowerCase().replace(/ä/g, "ae").replace(/ö/g, "oe").replace(/ü/g, "ue"));

/** Alpiene fonetische vereenvoudiging voor spelfouten zoals "taja" <-> "thaya" en "hoell" <-> "höll". */
const alpineFold = (s: string) =>
  normPoi(s)
    .replace(/ae/g, "a")
    .replace(/oe/g, "o")
    .replace(/ue/g, "u")
    .replace(/th/g, "t")
    .replace(/ph/g, "f")
    .replace(/ck/g, "k")
    .replace(/[yj]/g, "i");

function editDistanceAtMost1(a: string, b: string): boolean {
  const la = a.length;
  const lb = b.length;
  if (Math.abs(la - lb) > 1) return false;
  if (a === b) return true;
  let i = 0;
  const min = Math.min(la, lb);
  while (i < min && a.charCodeAt(i) === b.charCodeAt(i)) i++;
  if (la === lb) {
    let j = i + 1;
    while (j < la && a.charCodeAt(j) === b.charCodeAt(j)) j++;
    if (j === la) return true;
    if (i + 1 < la && a.charCodeAt(i) === b.charCodeAt(i + 1) && a.charCodeAt(i + 1) === b.charCodeAt(i)) {
      let k = i + 2;
      while (k < la && a.charCodeAt(k) === b.charCodeAt(k)) k++;
      return k === la;
    }
    return false;
  }
  const longer = la > lb ? a : b;
  const shorter = la > lb ? b : a;
  for (let j = i; j < shorter.length; j++) {
    if (longer.charCodeAt(j + 1) !== shorter.charCodeAt(j)) return false;
  }
  return true;
}

const EXTRA_KIND_WORDS: Record<string, string[]> = {
  cafe: ["bakker", "bakkerij", "boulangerie", "brood", "ijs"],
  shop: ["supermarkt", "spar", "boodschappen", "skischool", "skiles", "materiaal", "huur"],
  info: ["skipas", "kassa", "ticket", "pas"],
  place: ["dorp", "buurtschap", "gehucht", "gebiedsdeel"],
};

function searchNativePois(pois: NativePoi[], query: string, limit: number, from: [number, number] | null): NativePoi[] {
  const knownPois = pois.filter((p) => p.kind in POI_KINDS) as Poi[];
  const baseHits: NativePoi[] = searchPois(knownPois, query, limit, from);

  const q = normPoi(query);
  if (q.length < 2) return baseHits;

  const seen = new Set(baseHits.map((p) => p.id));
  const qExp = expandPoiUmlauts(query);
  const qFold = alpineFold(query);
  const qTerms = q.split(" ").filter(Boolean);
  const qFoldTerms = qFold.split(" ").filter(Boolean);

  const extraMatchedKinds = new Set<string>();
  for (const [kind, words] of Object.entries(EXTRA_KIND_WORDS)) {
    if (words.some((w) => (q.length >= 3 ? w.startsWith(q) : w === q))) {
      extraMatchedKinds.add(kind);
    }
  }

  const extras: { p: NativePoi; s: number; d: number }[] = [];
  for (const p of pois) {
    if (seen.has(p.id)) continue;
    const genericLabel = POI_KINDS[p.kind as keyof typeof POI_KINDS]?.label ?? EXTRA_KIND_LABELS[p.kind];
    const isGeneric = p.name === genericLabel;
    const n = isGeneric ? "" : normPoi(p.name);
    const nExp = isGeneric ? "" : expandPoiUmlauts(p.name);
    const nFold = isGeneric ? "" : alpineFold(p.name);

    let s = 0;
    // 1. Directe naamtreffers voor "place" (Idalpe, Samnaun, Plein Sud, ...) en umlaut-expansies (hoell -> höll).
    if (n) {
      if (n === q || nExp === qExp || n === qExp || nExp === q) s = 5;
      else if (n.startsWith(q) || nExp.startsWith(qExp)) s = 4;
      else if (` ${n}`.includes(` ${q}`) || ` ${nExp}`.includes(` ${qExp}`)) s = 3;
      else if (n.includes(q) || nExp.includes(qExp)) s = 2;
      else if (qTerms.length > 1 && qTerms.every((t) => n.includes(t) || nExp.includes(expandPoiUmlauts(t)))) s = 2;
    }

    // 2. Extra soortwoorden (supermarkt, bakker, skipas, skischool, dorp).
    if (s === 0 && extraMatchedKinds.has(p.kind)) {
      s = 2;
    }

    // 3. Alpiene fonetiek & lichte typfouttolerantie (bijv. "paznauner taja" -> "Paznauner Thaya", "idalpe" -> "Idalp-Panorama").
    if (s === 0 && nFold && qFold.length >= 3) {
      const nFoldWords = nFold.split(" ").filter(Boolean);
      if (nFold === qFold) s = 4;
      else if (nFold.startsWith(qFold) || ` ${nFold}`.includes(` ${qFold}`)) s = 3;
      else if (nFold.includes(qFold)) s = 2;
      else if (
        qFoldTerms.every(
          (t) =>
            nFold.includes(t) ||
            (t.length >= 4 && nFoldWords.some((w) => editDistanceAtMost1(t, w) || w.startsWith(t.slice(0, -1)))),
        )
      ) {
        s = 1;
      }
    }

    if (s > 0) {
      const d = from ? poiDistanceMeters(p, from) + (p.onSlope ? 0 : 400) : 0;
      extras.push({ p, s, d });
    }
  }

  if (extras.length === 0) return baseHits;

  const valley = (p: NativePoi) => (p.onSlope ? 0 : 1);
  extras.sort((a, b) => b.s - a.s || (from ? a.d - b.d : valley(a.p) - valley(b.p)) || a.p.name.localeCompare(b.p.name, "nl"));

  // Sterke exacte plek-treffers (bijv. "Idalpe") zetten we vooraan als ze beter matchen dan deeltreffers.
  const exactPlaces = extras.filter((x) => x.p.kind === "place" && x.s >= 4).map((x) => x.p);
  const restExtras = extras.filter((x) => !(x.p.kind === "place" && x.s >= 4)).map((x) => x.p);
  return [...exactPlaces, ...baseHits, ...restExtras].slice(0, limit);
}

export interface TrackSegmentInput {
  id: string;
  kind: "run" | "lift";
  coords: [number, number][];
}

export interface TrackSegmentMatch {
  segmentId: string;
  kind: "run" | "lift";
  key: string;
  name: string;
  ref: string;
  colorHex?: string;
  shape?: MarkerShape;
  difficultyLabel?: string;
  liftType?: string;
  typeLabel?: string;
  confidence: number;
  midpoint: [number, number];
  bounds: [number, number, number, number] | null;
}

function rawBboxOf(lines: Position[][]): [number, number, number, number] | null {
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
  return any ? [w, s, e, n] : null;
}

function bboxesOverlap(a: [number, number, number, number], b: [number, number, number, number], padLon: number, padLat: number): boolean {
  return a[0] - padLon <= b[2] && a[2] + padLon >= b[0] && a[1] - padLat <= b[3] && a[3] + padLat >= b[1];
}

function pointToSegmentMeters(
  px: number,
  py: number,
  ax: number,
  ay: number,
  bx: number,
  by: number,
  mLon: number,
  mLat: number,
): number {
  const vx = (bx - ax) * mLon;
  const vy = (by - ay) * mLat;
  const wx = (px - ax) * mLon;
  const wy = (py - ay) * mLat;
  const lenSq = vx * vx + vy * vy;
  if (lenSq <= 1e-6) return Math.hypot(wx, wy);
  const t = Math.max(0, Math.min(1, (wx * vx + wy * vy) / lenSq));
  return Math.hypot(wx - t * vx, wy - t * vy);
}

function minDistToLines(px: number, py: number, lines: Position[][], mLon: number, mLat: number): number {
  let best = Infinity;
  for (const line of lines) {
    for (let i = 0; i < line.length - 1; i++) {
      const a = line[i];
      const b = line[i + 1];
      const d = pointToSegmentMeters(px, py, a[0], a[1], b[0], b[1], mLon, mLat);
      if (d < best) best = d;
    }
    if (line.length === 1) {
      const d = Math.hypot((px - line[0][0]) * mLon, (py - line[0][1]) * mLat);
      if (d < best) best = d;
    }
  }
  return best;
}

/**
 * Koppelt opgenomen GPS-segmenten (afdalingen en liftritten) aan de meest waarschijnlijke
 * pistes en liften van een skigebied via punt-op-lijn-stemming binnen een lokale marge.
 */
function matchSegmentsAgainst(
  groups: Map<string, RunGroup>,
  lifts: LiftFeature[],
  rc: RunConvention,
  segments: TrackSegmentInput[],
): TrackSegmentMatch[] {
  if (segments.length === 0) return [];

  const runCandidates: { g: RunGroup; lines: Position[][]; bbox: [number, number, number, number] }[] = [];
  for (const g of groups.values()) {
    const lines = g.features.map((f) => (f.geometry.type === "Polygon" ? f.geometry.coordinates[0] : f.geometry.coordinates));
    const bbox = rawBboxOf(lines);
    if (bbox) runCandidates.push({ g, lines, bbox });
  }

  const liftCandidates: { f: LiftFeature; lines: Position[][]; bbox: [number, number, number, number] }[] = [];
  for (const f of lifts) {
    const lines = [f.geometry.coordinates];
    const bbox = rawBboxOf(lines);
    if (bbox) liftCandidates.push({ f, lines, bbox });
  }

  const out: TrackSegmentMatch[] = [];
  for (const seg of segments) {
    if (!seg.coords || seg.coords.length === 0) continue;
    const segBbox = rawBboxOf([seg.coords]);
    if (!segBbox) continue;
    const midLat = (segBbox[1] + segBbox[3]) / 2;
    const cosLat = Math.max(0.1, Math.cos((midLat * Math.PI) / 180));
    const mLat = 111_132.92;
    const mLon = 111_319.49 * cosLat;
    const padLat = 120 / mLat;
    const padLon = 120 / mLon;
    const minHits = seg.coords.length >= 3 ? 2 : 1;

    if (seg.kind === "run") {
      const maxMeters = 80;
      let best: { g: RunGroup; lines: Position[][]; hitRatio: number; avgDist: number; namedBonus: number } | null = null;
      for (const cand of runCandidates) {
        if (!bboxesOverlap(segBbox, cand.bbox, padLon, padLat)) continue;
        let hits = 0;
        let distSum = 0;
        for (const [lon, lat] of seg.coords) {
          const d = minDistToLines(lon, lat, cand.lines, mLon, mLat);
          if (d <= maxMeters) {
            hits++;
            distSum += d;
          }
        }
        if (hits < minHits) continue;
        const hitRatio = hits / seg.coords.length;
        if (hitRatio < 0.35) continue;
        const avgDist = distSum / hits;
        const namedBonus = cand.g.props.ref || cand.g.props.name ? 1 : 0;
        if (
          !best ||
          hitRatio > best.hitRatio + 0.08 ||
          (Math.abs(hitRatio - best.hitRatio) <= 0.08 &&
            (avgDist + (best.namedBonus - namedBonus) * 8 < best.avgDist))
        ) {
          best = { g: cand.g, lines: cand.lines, hitRatio, avgDist, namedBonus };
        }
      }
      if (best) {
        const summary = toRunSummary(best.g, rc);
        const displayName = summary.props.name || (summary.props.ref ? `Piste ${summary.props.ref}` : summary.kindLabel);
        const confidence = Math.max(0.35, Math.min(1, best.hitRatio * (1 - best.avgDist / (maxMeters * 2.5))));
        out.push({
          segmentId: seg.id,
          kind: "run",
          key: summary.key,
          name: displayName,
          ref: summary.props.ref || summary.props.label,
          colorHex: summary.colorHex,
          shape: summary.shape,
          difficultyLabel: summary.difficultyLabel,
          confidence: Math.round(confidence * 100) / 100,
          midpoint: summary.midpoint,
          bounds: boundsOf(best.lines),
        });
      }
    } else {
      const maxMeters = 70;
      let best: { f: LiftFeature; lines: Position[][]; hitRatio: number; avgDist: number } | null = null;
      for (const cand of liftCandidates) {
        if (!bboxesOverlap(segBbox, cand.bbox, padLon, padLat)) continue;
        let hits = 0;
        let distSum = 0;
        for (const [lon, lat] of seg.coords) {
          const d = minDistToLines(lon, lat, cand.lines, mLon, mLat);
          if (d <= maxMeters) {
            hits++;
            distSum += d;
          }
        }
        if (hits < minHits) continue;
        const hitRatio = hits / seg.coords.length;
        if (hitRatio < 0.35) continue;
        const avgDist = distSum / hits;
        if (!best || hitRatio > best.hitRatio + 0.08 || (Math.abs(hitRatio - best.hitRatio) <= 0.08 && avgDist < best.avgDist)) {
          best = { f: cand.f, lines: cand.lines, hitRatio, avgDist };
        }
      }
      if (best) {
        const summary = toLiftSummary(best.f);
        const displayName = summary.props.name || summary.props.label || summary.typeLabel;
        const confidence = Math.max(0.35, Math.min(1, best.hitRatio * (1 - best.avgDist / (maxMeters * 2.5))));
        out.push({
          segmentId: seg.id,
          kind: "lift",
          key: summary.id,
          name: displayName,
          ref: summary.props.ref,
          liftType: summary.props.liftType,
          typeLabel: summary.typeLabel,
          confidence: Math.round(confidence * 100) / 100,
          midpoint: summary.midpoint,
          bounds: boundsOf(best.lines),
        });
      }
    }
  }
  return out;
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
    return measuredProfile(lines, elev, !!downhill);
  },

  async profileStatsForLift(args, elev) {
    const [liftId] = args as [string];
    const lift = currentLifts.find((f) => f.properties.id === liftId) ?? currentData?.lifts.features.find((f) => f.properties.id === liftId);
    if (!lift) return null;
    return measuredProfile([lift.geometry.coordinates], elev, false);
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
    // Filter vóór het koppelen van knooppunten, ook voor gedeelde routes en Vraag de berg.
    // Hoogtes kunnen intussen zijn aangevuld. Hergebruik geen graaf met ontbrekende tegels.
    let missing = false;
    const heights = new Map<Position[], { start: number; end: number }>();
    const measured = (coords: Position[]) => {
      if (coords.length < 2) return false;
      const a = coords[0], b = coords[coords.length - 1];
      const start = elev(a[0], a[1]), end = elev(b[0], b[1]);
      // DEMStore geeft momenteel 0 terug als een tegel ontbreekt.
      if (![start, end].every(h => Number.isFinite(h) && h !== 0)) {
        missing = true;
        return false;
      }
      heights.set(coords, { start, end });
      return true;
    };
    const runs = currentData.runs.features.filter(({ properties: p, geometry: g }) => {
      if (p.outside || g.type !== "LineString" || !["downhill", "connection"].includes(p.pisteType)) return false;
      if (["freeride", "extreme"].includes(p.difficulty)) return false;
      if (max === "easy-strict" && !["novice", "easy"].includes(p.difficulty)) return false;
      if (max === "intermediate" && !["novice", "easy", "intermediate"].includes(p.difficulty)) return false;
      return measured(g.coordinates);
    });
    const lifts = currentData.lifts.features.filter(f => !f.properties.outside && measured(f.geometry.coordinates));
    const data = { ...currentData, runs: { ...currentData.runs, features: runs }, lifts: { ...currentData.lifts, features: lifts } };
    const graph = buildGraph(data, coords => heights.get(coords)!, max);
    const found = findRoute(graph, from, to);
    if (typeof found === "string") {
      if (missing) return { ok: false, error: "missing-elevation" };
      if (max === "easy-strict" || max === "intermediate") return { ok: false, error: "difficulty" };
      return { ok: false, error: found };
    }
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
    return JSON.stringify(browseAreasInView(areas, bbox, limit, excludeId ?? undefined));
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

  // De lijst bevat alleen benoemde pistes. De kaart toont ook stukken zonder naam of nummer.
  colorBounds(areaId: string, color: string): string {
    if (areaId !== currentAreaId || !primaryData) return "null";
    const lines: Position[][] = [];
    for (const { properties, geometry } of primaryData.runs.features) {
      if (properties.outside || difficultyHex(properties.difficulty, currentRc) !== color) continue;
      lines.push(geometry.type === "Polygon" ? geometry.coordinates[0] : geometry.coordinates);
    }
    return JSON.stringify(boundsOf(lines));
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
    return JSON.stringify(extractNativeTilePois(base64ToBytes(base64), z, x, y));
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
    const pois = JSON.parse(poisJson) as NativePoi[];
    const from: [number, number] | null = fromLon !== null && fromLat !== null ? [fromLon, fromLat] : null;
    return JSON.stringify(searchNativePois(pois, query, limit, from));
  },

  poiKindLabel(kind: string): string {
    return POI_KINDS[kind as keyof typeof POI_KINDS]?.label ?? EXTRA_KIND_LABELS[kind] ?? "Plek";
  },

  areaPoiTiles(bboxJson: string, centerLon: number, centerLat: number, zoom = 14, maxTiles = 160, areaJSON = ""): string {
    const bbox = JSON.parse(bboxJson) as [number, number, number, number];
    // Vanuit Bewaard kan de kaart van een ander gebied openstaan.
    const data = areaJSON ? JSON.parse(areaJSON) as AreaData : primaryData;
    return JSON.stringify(computeAreaPoiTiles(bbox, centerLon, centerLat, zoom, maxTiles, data));
  },

  // Kaartstijl & GeoJSON-bronnen voor MapLibre Native
  nativeBaseStyle(): string {
    return nativeBaseStyleJson();
  },

  fullNativeMapStyle(rc: RunConvention, dark = false): string {
    return fullNativeMapStyleJson(rc, !!dark);
  },

  clearLoadedArea(): void {
    currentAreaId = null;
    currentData = null;
    currentGroups = new Map();
    currentRuns = [];
    currentLifts = [];
    currentEndHeights = null;
    currentLandmarks = null;
  },

  runsGeoJSON(): string {
    return JSON.stringify(currentData?.runs ?? EMPTY_FC);
  },

  skiedRunsGeoJSON(keysJson: string): string {
    const keys = JSON.parse(keysJson) as string[];
    if (!keys.length || currentGroups.size === 0) return JSON.stringify(EMPTY_FC);
    const features: unknown[] = [];
    for (const k of keys) {
      const g = currentGroups.get(k);
      if (!g) continue;
      for (const f of g.features) {
        if (f.geometry.type === "LineString") {
          features.push({ type: "Feature", geometry: f.geometry, properties: { key: k } });
        } else if (f.geometry.type === "Polygon" && f.geometry.coordinates[0]?.length >= 2) {
          features.push({
            type: "Feature",
            geometry: { type: "LineString", coordinates: f.geometry.coordinates[0] },
            properties: { key: k },
          });
        }
      }
    }
    return JSON.stringify({ type: "FeatureCollection", features });
  },

  matchTrackSegments(segmentsJson: string): string {
    if (!currentData) return "[]";
    const segments = JSON.parse(segmentsJson) as TrackSegmentInput[];
    return JSON.stringify(matchSegmentsAgainst(currentGroups, currentData.lifts.features, currentRc, segments));
  },

  matchTrackSegmentsWithAreaData(areaDataJson: string, rc: RunConvention, segmentsJson: string): string {
    const data = JSON.parse(areaDataJson) as AreaData;
    const segments = JSON.parse(segmentsJson) as TrackSegmentInput[];
    const groups = groupRuns(data);
    return JSON.stringify(matchSegmentsAgainst(groups, data.lifts.features, rc, segments));
  },

  /** Sleutels van de pistes in de lijst van een gebied, zonder het geladen gebied te wijzigen. */
  runKeysWithAreaData(areaDataJson: string, shapeJson: string | null): string {
    const shape = shapeJson ? (JSON.parse(shapeJson) as AreaShape) : null;
    const inArea: AreaTest = shape ? (p: Position) => pointInShape(shape, p[0], p[1]) : null;
    return JSON.stringify(listedRuns(groupRuns(JSON.parse(areaDataJson) as AreaData), inArea).map((g) => g.key));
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
    const pois = JSON.parse(poisJson) as NativePoi[];
    return JSON.stringify({
      type: "FeatureCollection",
      features: pois
        .filter((p) => SHOWN_PLACES.has(p.kind))
        .map((p) => {
          const defaultLabel = POI_KINDS[p.kind as keyof typeof POI_KINDS]?.label;
          const displayName = p.name !== defaultLabel ? p.name : "";
          const isFood = FOOD_PLACES.has(p.kind);
          const isMountain = MOUNTAIN_PLACES.has(p.kind) && p.onSlope !== false;
          const tier = isMountain ? 1 : 2;
          let priority = 4;
          if (isMountain) {
            priority = isFood ? (displayName ? 0 : 2) : 1;
          } else if (isFood || p.kind === "medical" || p.kind === "toilets") {
            priority = 2;
          } else if (p.kind === "parking" || p.kind === "shop" || p.kind === "viewpoint") {
            priority = 3;
          }
          return {
            type: "Feature",
            geometry: { type: "Point", coordinates: [p.lon, p.lat] },
            properties: {
              id: p.id,
              name: displayName,
              kind: p.kind,
              icon: `poi-${p.kind}`,
              area: areaId ?? "",
              color: PLACE_COLORS[p.kind] ?? "#526478",
              food: isFood,
              tier,
              priority,
            },
          };
        }),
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
