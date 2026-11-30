// Gekopieerd uit Ski-app/src/map/style.ts — niet hier aanpassen, maar daar en opnieuw syncen.
import type { StyleSpecification } from "../maplibre-types";

/**
 * Winterse ondergrond op OpenFreeMap-tegels (OpenMapTiles-schema): sneeuwwit terrein,
 * berijpt bos, reliëfschaduw en hoogtelijnen. Pistes en liften komen er bovenop.
 */
export const BASE = {
  snow: "#f2f5f8",
  ice: "#e3eef7",
  rock: "#e2e0dc",
  wood: "#c6d9cb",
  woodEdge: "#b3cbb9",
  water: "#9fc4e3",
  settlement: "#e8e5e1",
  building: "#d6d2cc",
  road: "#ffffff",
  roadCasing: "#c3c9d1",
  label: "#3e4a59",
  labelHalo: "rgba(242,245,248,0.9)",
  contour: "#8b9cb0",
  shadow: "#40536b",
} as const;

export const FONT_REGULAR = ["Noto Sans Regular"];
export const FONT_BOLD = ["Noto Sans Bold"];
export const FONT_ITALIC = ["Noto Sans Italic"];

export function baseStyle(contourTilesUrl: string, demTilesUrl: string): StyleSpecification {
  return {
    version: 8,
    glyphs: "https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf",
    sources: {
      openmaptiles: {
        type: "vector",
        url: "https://tiles.openfreemap.org/planet",
        attribution:
          '<a href="https://openfreemap.org" target="_blank">OpenFreeMap</a> © <a href="https://www.openmaptiles.org/" target="_blank">OpenMapTiles</a> © <a href="https://www.openstreetmap.org/copyright" target="_blank">OpenStreetMap</a>',
      },
      hillshade: {
        type: "raster-dem",
        tiles: [demTilesUrl],
        encoding: "terrarium",
        tileSize: 256,
        maxzoom: 13,
        attribution: '<a href="https://registry.opendata.aws/terrain-tiles/" target="_blank">Terrain Tiles</a>',
      },
      terrain: {
        type: "raster-dem",
        tiles: [demTilesUrl],
        encoding: "terrarium",
        tileSize: 256,
        maxzoom: 13,
      },
      contours: {
        type: "vector",
        tiles: [contourTilesUrl],
        maxzoom: 15,
      },
    },
    layers: [
      { id: "background", type: "background", paint: { "background-color": BASE.snow } },
      {
        id: "landcover-ice",
        type: "fill",
        source: "openmaptiles",
        "source-layer": "landcover",
        filter: ["==", ["get", "class"], "ice"],
        paint: { "fill-color": BASE.ice },
      },
      {
        id: "landcover-rock",
        type: "fill",
        source: "openmaptiles",
        "source-layer": "landcover",
        filter: ["match", ["get", "class"], ["rock", "sand"], true, false],
        paint: { "fill-color": BASE.rock, "fill-opacity": 0.8 },
      },
      {
        id: "landuse-settlement",
        type: "fill",
        source: "openmaptiles",
        "source-layer": "landuse",
        filter: ["match", ["get", "class"], ["residential", "suburb", "neighbourhood", "commercial", "retail", "industrial"], true, false],
        paint: { "fill-color": BASE.settlement, "fill-opacity": ["interpolate", ["linear"], ["zoom"], 9, 0.4, 13, 0.9] },
      },
      {
        id: "landcover-wood",
        type: "fill",
        source: "openmaptiles",
        "source-layer": "landcover",
        filter: ["==", ["get", "class"], "wood"],
        paint: { "fill-color": BASE.wood, "fill-outline-color": BASE.woodEdge, "fill-opacity": 0.85 },
      },
      {
        id: "hillshade",
        type: "hillshade",
        source: "hillshade",
        paint: {
          "hillshade-exaggeration": 0.5,
          "hillshade-shadow-color": BASE.shadow,
          "hillshade-highlight-color": "#ffffff",
          "hillshade-accent-color": "#6f8299",
          "hillshade-illumination-direction": 315,
        },
      },
      {
        id: "water",
        type: "fill",
        source: "openmaptiles",
        "source-layer": "water",
        filter: ["!=", ["get", "brunnel"], "tunnel"],
        paint: { "fill-color": BASE.water },
      },
      {
        id: "waterway",
        type: "line",
        source: "openmaptiles",
        "source-layer": "waterway",
        filter: ["!=", ["get", "brunnel"], "tunnel"],
        paint: { "line-color": BASE.water, "line-width": ["interpolate", ["linear"], ["zoom"], 10, 0.5, 15, 1.6] },
      },
      {
        id: "contour-lines",
        type: "line",
        source: "contours",
        "source-layer": "contours",
        minzoom: 11,
        paint: {
          "line-color": BASE.contour,
          "line-opacity": ["match", ["get", "level"], 1, 0.55, 0.28],
          "line-width": ["match", ["get", "level"], 1, 0.9, 0.5],
        },
      },
      {
        id: "roads-casing",
        type: "line",
        source: "openmaptiles",
        "source-layer": "transportation",
        filter: ["match", ["get", "class"], ["motorway", "trunk", "primary", "secondary", "tertiary", "minor"], true, false],
        layout: { "line-join": "round", "line-cap": "round" },
        paint: {
          "line-color": BASE.roadCasing,
          "line-width": ["interpolate", ["exponential", 1.5], ["zoom"], 8, 0.8, 12, 2.4, 16, 9],
        },
      },
      {
        id: "roads",
        type: "line",
        source: "openmaptiles",
        "source-layer": "transportation",
        filter: ["match", ["get", "class"], ["motorway", "trunk", "primary", "secondary", "tertiary", "minor"], true, false],
        layout: { "line-join": "round", "line-cap": "round" },
        paint: {
          "line-color": BASE.road,
          "line-width": ["interpolate", ["exponential", 1.5], ["zoom"], 8, 0.4, 12, 1.4, 16, 7],
        },
      },
      {
        id: "buildings",
        type: "fill",
        source: "openmaptiles",
        "source-layer": "building",
        minzoom: 14,
        paint: { "fill-color": BASE.building, "fill-outline-color": "#c4bfb8" },
      },
      {
        id: "contour-labels",
        type: "symbol",
        source: "contours",
        "source-layer": "contours",
        minzoom: 13,
        filter: [">", ["get", "level"], 0],
        layout: {
          "symbol-placement": "line",
          "text-field": ["concat", ["number-format", ["get", "ele"], {}], ""],
          "text-font": FONT_REGULAR,
          "text-size": 10,
          "text-max-angle": 30,
        },
        paint: { "text-color": "#7b8ca0", "text-halo-color": BASE.labelHalo, "text-halo-width": 1.2 },
      },
      {
        id: "peaks",
        type: "symbol",
        source: "openmaptiles",
        "source-layer": "mountain_peak",
        minzoom: 11,
        filter: ["all", ["has", "name"], ["<=", ["get", "rank"], 5]],
        layout: {
          "text-field": [
            "format",
            "▲ ",
            {},
            ["get", "name"],
            {},
            ["case", ["has", "ele"], ["concat", "\n", ["to-string", ["get", "ele"]], " m"], ""],
            { "font-scale": 0.85 },
          ],
          "text-font": FONT_ITALIC,
          "text-size": 11,
          "text-anchor": "top",
          "text-max-width": 8,
        },
        paint: { "text-color": "#56616e", "text-halo-color": BASE.labelHalo, "text-halo-width": 1.4 },
      },
      {
        id: "places",
        type: "symbol",
        source: "openmaptiles",
        "source-layer": "place",
        filter: ["match", ["get", "class"], ["city", "town", "village", "hamlet"], true, false],
        layout: {
          "text-field": ["get", "name"],
          "text-font": FONT_BOLD,
          "text-size": ["match", ["get", "class"], "city", 15, "town", 13, "village", 12, 11],
          "text-max-width": 8,
        },
        paint: { "text-color": BASE.label, "text-halo-color": BASE.labelHalo, "text-halo-width": 1.6 },
      },
    ],
  };
}
