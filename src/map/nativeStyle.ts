import type { LayerSpecification, StyleSpecification } from "@maplibre/maplibre-gl-style-spec";
import { DEM_TILE_URL } from "../../shared/data/elevation";
import { baseStyle } from "../../shared/map/style";
import { skiLayers, worldAreaLayers } from "../../shared/map/skiLayers";
import type { RunConvention } from "../../shared/types";

/**
 * De winterondergrond van de web-app. Hoogtelijnen tekent de web-app met een eigen
 * tegelgenerator in de browser; die bestaat niet op iOS, dus die laag laten we hier weg.
 */
export function nativeBaseStyle(): StyleSpecification {
  const style = baseStyle("", DEM_TILE_URL);
  const sources = { ...style.sources };
  delete sources.contours;
  return {
    ...style,
    sources,
    layers: style.layers.filter((l) => !("source" in l) || l.source !== "contours"),
  };
}

type WithSource = LayerSpecification & { source?: string };

/** Lagen per bron (runs, lifts, stations), zonder de `source`-sleutel: die geeft de bron zelf. */
export function skiLayersBySource(rc: RunConvention): Record<string, LayerSpecification[]> {
  const out: Record<string, LayerSpecification[]> = {};
  for (const layer of skiLayers(rc) as WithSource[]) {
    const src = layer.source ?? "runs";
    const { source: _s, ...rest } = layer;
    (out[src] ??= []).push(rest as LayerSpecification);
  }
  return out;
}

export function worldLayers(): LayerSpecification[] {
  return (worldAreaLayers() as WithSource[]).map(({ source: _s, ...rest }) => rest as LayerSpecification);
}

/** Lijnen en vlakken onder de plaatsnamen van de ondergrond; labels erboven. */
export const isLabelLayer = (l: LayerSpecification) => l.type === "symbol" && l.id !== "lift-direction";

/** Kleurfilter: pistes van de gekozen kleur fel, de rest gedimd (zoals in de web-app). */
const DIM: Record<string, [prop: string, active: number, dim: number]> = {
  "run-lines": ["line-opacity", 1, 0.16],
  "run-lines-dashed": ["line-opacity", 1, 0.16],
  "run-lines-tour": ["line-opacity", 0.95, 0.12],
  "run-areas": ["fill-opacity", 0.2, 0.04],
  "run-casing": ["line-opacity", 0.95, 0.25],
  "run-labels": ["text-opacity", 1, 0.18],
};

export function withColorFilter(layer: LayerSpecification, hex: string | null): LayerSpecification {
  const d = DIM[layer.id];
  if (!hex || !d || !("paint" in layer)) return layer;
  const [prop, active, dim] = d;
  return { ...layer, paint: { ...(layer.paint as object), [prop]: ["case", ["==", ["get", "color"], hex], active, dim] } } as LayerSpecification;
}
