// Gekopieerd uit Ski-app/src/map/skiLayers.ts — niet hier aanpassen, maar daar en opnieuw syncen.
import type { ExpressionSpecification, GeoJSONSource, LayerSpecification, Map as MlMap } from "../maplibre-types";
import type { Feature, FeatureCollection, Point, Position } from "geojson";
import { PISTE_COLORS, difficultyColorExpression, type PisteColor } from "../difficulty";
import { MAJOR_LIFT_TYPES } from "../lifts";
import type { AreaData, RunConvention, SkiArea } from "../types";
import { FONT_BOLD, FONT_REGULAR } from "./style";

export const LIFT_COLOR = "#232a33";
const LIFT_ARROW = "lift-arrow";
const SELECTION_SOURCE = "selection-overlays";
const SELECTION_LAYERS = ["selection-arrows", "selection-endpoints", "selection-endpoint-labels"] as const;

/** Tekent een pijlpunt (wijst naar rechts = de richting van de lijn) als kaartafbeelding. */
function addLiftArrow(map: MlMap): void {
  if (map.hasImage(LIFT_ARROW)) return;
  const ratio = 2;
  const size = 14 * ratio;
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = size;
  const ctx = canvas.getContext("2d");
  if (!ctx) return;
  ctx.lineJoin = "round";
  ctx.beginPath();
  ctx.moveTo(size * 0.3, size * 0.2);
  ctx.lineTo(size * 0.8, size * 0.5);
  ctx.lineTo(size * 0.3, size * 0.8);
  ctx.closePath();
  ctx.lineWidth = 2.5 * ratio;
  ctx.strokeStyle = "#ffffff";
  ctx.stroke();
  ctx.fillStyle = LIFT_COLOR;
  ctx.fill();
  map.addImage(LIFT_ARROW, ctx.getImageData(0, 0, size, size), { pixelRatio: ratio });
}
const EMPTY: FeatureCollection = { type: "FeatureCollection", features: [] };
const NONE = "__none__";

const zoomWidth = (z12: number, z16: number): ExpressionSpecification => [
  "interpolate",
  ["exponential", 1.6],
  ["zoom"],
  11,
  z12 * 0.6,
  12,
  z12,
  16,
  z16,
];

/** Zoomafhankelijke breedte met een keuze per feature (zoom moet bovenaan de expressie staan). */
const zoomWidthIf = (cond: ExpressionSpecification, yes: [number, number], no: [number, number]): ExpressionSpecification => [
  "interpolate",
  ["exponential", 1.6],
  ["zoom"],
  11,
  ["case", cond, yes[0] * 0.6, no[0] * 0.6],
  12,
  ["case", cond, yes[0], no[0]],
  16,
  ["case", cond, yes[1], no[1]],
];

/** Lijnkleur per pistetype; afdalingen volgen de moeilijkheid. */
function runColor(convention: RunConvention): ExpressionSpecification {
  return [
    "match",
    ["get", "pisteType"],
    "nordic",
    "#6b4fa3",
    "sled",
    "#8a5a33",
    "skitour",
    PISTE_COLORS.orange,
    "snow_park",
    PISTE_COLORS.orange,
    "connection",
    ["case", ["==", ["get", "difficulty"], "unknown"], PISTE_COLORS.grey, ["coalesce", ["get", "color"], difficultyColorExpression(convention)]],
    // Elk gebied kleurt volgens zijn eigen conventie (Europa/Noord-Amerika/Japan).
    ["coalesce", ["get", "color"], difficultyColorExpression(convention)],
  ] as ExpressionSpecification;
}

const isLine: ExpressionSpecification = ["==", ["geometry-type"], "LineString"];
const isOffPiste: ExpressionSpecification = ["match", ["get", "difficulty"], ["freeride", "extreme"], true, false];
const isDashedType: ExpressionSpecification = ["match", ["get", "pisteType"], ["nordic", "connection"], true, false];
const isTour: ExpressionSpecification = ["==", ["get", "pisteType"], "skitour"];
const isMajorLift: ExpressionSpecification = ["match", ["get", "liftType"], MAJOR_LIFT_TYPES, true, false];

export function skiLayers(convention: RunConvention): LayerSpecification[] {
  const color = runColor(convention);
  return [
    {
      id: "run-areas",
      type: "fill",
      source: "runs",
      filter: ["==", ["geometry-type"], "Polygon"],
      paint: { "fill-color": color, "fill-opacity": 0.13 },
    },
    {
      id: "run-selected-glow",
      type: "line",
      source: "runs",
      filter: ["==", ["get", "selKey"], NONE],
      layout: { "line-join": "round", "line-cap": "round" },
      paint: { "line-color": color, "line-width": zoomWidth(11, 24), "line-opacity": 0.55, "line-blur": 1.5 },
    },
    {
      // Toerskiroutes: dun en gestippeld, pas zichtbaar als je inzoomt.
      id: "run-lines-tour",
      type: "line",
      source: "runs",
      minzoom: 12.5,
      filter: ["all", isLine, isTour],
      layout: { "line-join": "round", "line-cap": "round" },
      paint: { "line-color": color, "line-width": 1.2, "line-opacity": 0.7, "line-dasharray": [0.5, 2] },
    },
    {
      id: "run-casing",
      type: "line",
      source: "runs",
      filter: ["all", isLine, ["!", isTour]],
      layout: { "line-join": "round", "line-cap": "round" },
      paint: { "line-color": "#ffffff", "line-width": zoomWidth(3.2, 8), "line-opacity": 0.9 },
    },
    {
      id: "run-lines",
      type: "line",
      source: "runs",
      filter: ["all", isLine, ["!", isTour], ["!", isOffPiste], ["!", isDashedType]],
      layout: { "line-join": "round", "line-cap": "round" },
      paint: { "line-color": color, "line-width": zoomWidth(1.6, 4.2) },
    },
    {
      id: "run-lines-dashed",
      type: "line",
      source: "runs",
      filter: ["all", isLine, ["!", isTour], ["any", isOffPiste, isDashedType]],
      layout: { "line-join": "round" },
      paint: {
        "line-color": color,
        "line-width": zoomWidthIf(["==", ["get", "pisteType"], "connection"], [1, 2.4], [1.6, 4.2]),
        "line-dasharray": [2, 1.4],
      },
    },
    {
      id: "lift-casing",
      type: "line",
      source: "lifts",
      layout: { "line-cap": "round" },
      paint: { "line-color": "#ffffff", "line-width": zoomWidthIf(isMajorLift, [3.6, 7], [2.8, 5.5]), "line-opacity": 0.95 },
    },
    {
      id: "lift-selected-glow",
      type: "line",
      source: "lifts",
      filter: ["==", ["get", "selKey"], NONE],
      layout: { "line-cap": "round" },
      paint: { "line-color": LIFT_COLOR, "line-width": zoomWidth(10, 22), "line-opacity": 0.45, "line-blur": 1 },
    },
    {
      id: "lift-lines",
      type: "line",
      source: "lifts",
      layout: { "line-cap": "round" },
      paint: {
        "line-color": LIFT_COLOR,
        "line-width": zoomWidthIf(isMajorLift, [1.8, 3.4], [1.1, 2.2]),
      },
    },
    {
      // Rijrichting: in OSM loopt een liftlijn van dal naar berg.
      id: "lift-direction",
      type: "symbol",
      source: "lifts",
      minzoom: 12.5,
      layout: {
        "symbol-placement": "line",
        "symbol-spacing": 105,
        "icon-image": LIFT_ARROW,
        "icon-size": ["interpolate", ["linear"], ["zoom"], 12.5, 0.7, 16, 1],
        "icon-rotation-alignment": "map",
        "icon-allow-overlap": true,
        "icon-ignore-placement": true,
      },
    },
    {
      id: "stations",
      type: "circle",
      source: "stations",
      minzoom: 13,
      paint: {
        "circle-radius": ["interpolate", ["linear"], ["zoom"], 13, 2.5, 16, 5],
        "circle-color": "#ffffff",
        "circle-stroke-color": LIFT_COLOR,
        "circle-stroke-width": 1.5,
      },
    },
    {
      id: "run-labels",
      type: "symbol",
      source: "runs",
      minzoom: 12.5,
      filter: ["all", isLine, ["!=", ["get", "label"], ""], ["match", ["get", "pisteType"], ["connection", "skitour"], false, true]],
      layout: {
        "symbol-placement": "line",
        "symbol-spacing": 220,
        "text-field": ["get", "label"],
        "text-font": FONT_BOLD,
        "text-size": ["interpolate", ["linear"], ["zoom"], 12.5, 10, 16, 13],
        "text-max-angle": 50,
        "text-padding": 3,
      },
      paint: {
        "text-color": color,
        "text-halo-color": "#ffffff",
        "text-halo-width": 1.8,
      },
    },
    {
      id: "lift-labels",
      type: "symbol",
      source: "lifts",
      minzoom: 13.5,
      filter: ["!=", ["get", "label"], ""],
      layout: {
        "symbol-placement": "line-center",
        "text-field": ["get", "label"],
        "text-font": FONT_REGULAR,
        "text-size": ["interpolate", ["linear"], ["zoom"], 13.5, 10.5, 16, 12.5],
        "text-offset": [0, -0.9],
        "text-max-angle": 40,
      },
      paint: { "text-color": LIFT_COLOR, "text-halo-color": "#ffffff", "text-halo-width": 1.8 },
    },
  ];
}

let currentConvention: RunConvention | null = null;
let currentColorFilter: PisteColor | null = null;

export const INTERACTIVE_LAYERS = [
  "run-lines",
  "run-lines-dashed",
  "run-lines-tour",
  "run-areas",
  "run-casing",
  "run-labels",
  "lift-lines",
  "lift-casing",
  "lift-labels",
  "stations",
];

/** Dimt pistes met een andere kleur op de kaart; `color === null` herstelt alle standaard opacities. */
export function setColorFilter(map: MlMap, color: PisteColor | null, convention: RunConvention): void {
  currentColorFilter = color;
  const isMatch: ExpressionSpecification | null = color ? ["==", runColor(convention), PISTE_COLORS[color]] : null;
  const opacity = (active: number, dim: number, fallback: number): number | ExpressionSpecification =>
    isMatch ? (["case", isMatch, active, dim] as ExpressionSpecification) : fallback;

  const updates: readonly [string, "line-opacity" | "fill-opacity" | "text-opacity", number | ExpressionSpecification][] = [
    ["run-lines", "line-opacity", opacity(1, 0.16, 1)],
    ["run-lines-dashed", "line-opacity", opacity(1, 0.16, 1)],
    ["run-lines-tour", "line-opacity", opacity(0.95, 0.12, 0.7)],
    ["run-areas", "fill-opacity", opacity(0.2, 0.04, 0.13)],
    ["run-casing", "line-opacity", opacity(0.95, 0.25, 0.9)],
    ["run-labels", "text-opacity", opacity(1, 0.18, 1)],
  ];
  for (const [id, prop, val] of updates) {
    if (map.getLayer(id)) map.setPaintProperty(id, prop, val);
  }
}

/** Zet (of vervangt) de piste- en liftlagen voor een gebied. */
export function showAreaData(map: MlMap, data: AreaData | null, convention: RunConvention): void {
  for (const [id, fc] of [
    ["runs", data?.runs ?? EMPTY],
    ["lifts", data?.lifts ?? EMPTY],
    ["stations", data?.stations ?? EMPTY],
  ] as const) {
    const src = map.getSource(id) as GeoJSONSource | undefined;
    if (src) src.setData(fc);
    else map.addSource(id, { type: "geojson", data: fc, promoteId: undefined });
  }
  addLiftArrow(map);
  // Lagen alleen opnieuw opbouwen als de kleurconventie verandert; anders volstaat setData.
  if (map.getLayer("run-lines") && currentConvention === convention) return;
  currentConvention = convention;
  const layers = skiLayers(convention);
  for (const layer of layers) if (map.getLayer(layer.id)) map.removeLayer(layer.id);
  // Lijnen onder de plaatsnamen; labels helemaal bovenop.
  for (const layer of layers) {
    const isLabel = layer.type === "symbol" && layer.id !== "lift-direction";
    map.addLayer(layer, isLabel ? undefined : "peaks");
  }
  if (currentColorFilter) setColorFilter(map, currentColorFilter, convention);
  for (const id of SELECTION_LAYERS) {
    if (map.getLayer(id)) map.moveLayer(id);
  }
}

/** Licht een piste (alle delen) of lift op; `key` is de `selKey` uit de samengevoegde laag. */
export function setSelection(map: MlMap, selection: { kind: "run" | "lift"; key: string } | null): void {
  if (!map.getLayer("run-selected-glow")) return;
  map.setFilter("run-selected-glow", ["==", ["get", "selKey"], selection?.kind === "run" ? selection.key : NONE]);
  map.setFilter("lift-selected-glow", ["==", ["get", "selKey"], selection?.kind === "lift" ? selection.key : NONE]);
}

export interface SelectionEndpoint {
  lon: number;
  lat: number;
  label: string;
  kind: "top" | "bottom";
}

/** Tekent begin-/eindpunten (Top/Dal/Berg) en optionele richtingpijltjes op een geselecteerde piste of lift. */
export function setSelectionEndpoints(
  map: MlMap,
  endpoints: SelectionEndpoint[],
  arrowLine?: Position[] | null,
): void {
  const hasLine = !!arrowLine && arrowLine.length >= 2;
  const existing = map.getSource(SELECTION_SOURCE) as GeoJSONSource | undefined;
  if (!endpoints.length && !hasLine) {
    if (existing) existing.setData(EMPTY);
    return;
  }

  const features: Feature[] = [];
  if (hasLine) {
    features.push({
      type: "Feature",
      geometry: { type: "LineString", coordinates: arrowLine },
      properties: { role: "arrow" },
    });
  }
  for (const ep of endpoints) {
    features.push({
      type: "Feature",
      geometry: { type: "Point", coordinates: [ep.lon, ep.lat] },
      properties: { role: "endpoint", kind: ep.kind, label: ep.label },
    });
  }
  const fc: FeatureCollection = { type: "FeatureCollection", features };

  addLiftArrow(map);
  if (existing) {
    existing.setData(fc);
  } else {
    map.addSource(SELECTION_SOURCE, { type: "geojson", data: fc });
  }

  if (!map.getLayer("selection-arrows")) {
    map.addLayer({
      id: "selection-arrows",
      type: "symbol",
      source: SELECTION_SOURCE,
      filter: ["==", ["geometry-type"], "LineString"],
      layout: {
        "symbol-placement": "line",
        "symbol-spacing": 75,
        "icon-image": LIFT_ARROW,
        "icon-size": ["interpolate", ["linear"], ["zoom"], 11, 0.7, 16, 1.05],
        "icon-rotation-alignment": "map",
        "icon-allow-overlap": true,
        "icon-ignore-placement": true,
      },
      paint: { "icon-opacity": 0.85 },
    });
  }
  if (!map.getLayer("selection-endpoints")) {
    map.addLayer({
      id: "selection-endpoints",
      type: "circle",
      source: SELECTION_SOURCE,
      filter: ["==", ["geometry-type"], "Point"],
      paint: {
        "circle-radius": 6.5,
        "circle-color": ["match", ["get", "kind"], "top", "#12263c", "bottom", "#1f9a4b", "#12263c"],
        "circle-stroke-color": "#ffffff",
        "circle-stroke-width": 2.5,
      },
    });
  }
  if (!map.getLayer("selection-endpoint-labels")) {
    map.addLayer({
      id: "selection-endpoint-labels",
      type: "symbol",
      source: SELECTION_SOURCE,
      filter: ["all", ["==", ["geometry-type"], "Point"], ["!=", ["get", "label"], ""]],
      layout: {
        "text-field": ["get", "label"],
        "text-font": FONT_BOLD,
        "text-size": 12,
        "text-offset": ["match", ["get", "kind"], "top", ["literal", [0, -1.15]], ["literal", [0, 1.15]]],
        "text-anchor": ["match", ["get", "kind"], "top", "bottom", "top"],
        "text-allow-overlap": true,
      },
      paint: {
        "text-color": ["match", ["get", "kind"], "top", "#12263c", "bottom", "#147037", "#12263c"],
        "text-halo-color": "#ffffff",
        "text-halo-width": 2.2,
      },
    });
  }
}

/** Verbergt de stippen van alle reeds geladen gebieden (hun pistes staan al op de kaart). */
export function hideWorldAreas(map: MlMap, ids: string[]): void {
  const unique = [...new Set(ids.filter(Boolean))];
  const filter: ExpressionSpecification = unique.length
    ? ["all", ["!", ["has", "point_count"]], ["!", ["in", ["get", "id"], ["literal", unique]]]]
    : ["!", ["has", "point_count"]];
  if (map.getLayer("world-points")) map.setFilter("world-points", filter);
  if (map.getLayer("world-labels")) map.setFilter("world-labels", filter);
}

/** Verbergt de stip van het gekozen gebied (de pistes zelf staan dan al op de kaart). */
export function hideWorldArea(map: MlMap, id: string | null): void {
  hideWorldAreas(map, id ? [id] : []);
}

/** Wereldkaart: elk skigebied als stip (gegroepeerd bij ver uitzoomen). */
/** Lagen voor de skigebieden van de wereld (punten, clusters en namen) op bron "world-areas". */
export function worldAreaLayers(): LayerSpecification[] {
  return [
    {
      id: "world-clusters",
      type: "circle",
      source: "world-areas",
      filter: ["has", "point_count"],
      maxzoom: 11,
      paint: {
        "circle-color": "#ffffff",
        "circle-stroke-color": "#1d3550",
        "circle-stroke-width": 1.5,
        "circle-radius": ["interpolate", ["linear"], ["get", "point_count"], 2, 11, 100, 18, 600, 26],
        "circle-opacity": 0.95,
      },
    },
    {
      id: "world-cluster-count",
      type: "symbol",
      source: "world-areas",
      filter: ["has", "point_count"],
      maxzoom: 11,
      layout: { "text-field": ["get", "point_count_abbreviated"], "text-font": FONT_BOLD, "text-size": 11 },
      paint: { "text-color": "#1d3550" },
    },
    {
      id: "world-points",
      type: "circle",
      source: "world-areas",
      filter: ["!", ["has", "point_count"]],
      maxzoom: 13,
      paint: {
        "circle-color": "#1d3550",
        "circle-stroke-color": "#ffffff",
        "circle-stroke-width": 1.5,
        "circle-radius": ["interpolate", ["linear"], ["get", "km"], 1, 4, 50, 6, 200, 9],
      },
    },
    {
      id: "world-labels",
      type: "symbol",
      source: "world-areas",
      filter: ["!", ["has", "point_count"]],
      minzoom: 6.5,
      maxzoom: 13,
      layout: {
        "text-field": ["get", "name"],
        "text-font": FONT_BOLD,
        "text-size": 12,
        "text-offset": [0, 1.1],
        "text-anchor": "top",
        "text-max-width": 9,
        "symbol-sort-key": ["-", 0, ["get", "km"]],
      },
      paint: { "text-color": "#1d3550", "text-halo-color": "#ffffff", "text-halo-width": 1.6 },
    },
  ];
}

export function addWorldAreas(map: MlMap, areas: SkiArea[]): void {
  const fc: FeatureCollection<Point> = {
    type: "FeatureCollection",
    features: areas.map((a, i) => ({
      type: "Feature",
      id: i,
      geometry: { type: "Point", coordinates: a.p },
      properties: { id: a.id, name: a.n, km: a.km },
    })),
  };
  map.addSource("world-areas", { type: "geojson", data: fc, cluster: true, clusterMaxZoom: 5, clusterRadius: 38 });
  for (const layer of worldAreaLayers()) map.addLayer(layer);
}
