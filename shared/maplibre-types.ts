// Typen die de gedeelde code van de web-app uit "maplibre-gl" haalt, hier uit de style-spec.
export type { ExpressionSpecification, LayerSpecification, StyleSpecification } from "@maplibre/maplibre-gl-style-spec";
/** Alleen gebruikt door web-functies in skiLayers.ts die de native app niet aanroept. */
export type GeoJSONSource = { setData(data: unknown): void };
export type Map = any;
