import { Camera, GeoJSONSource, Images, Layer, Map, NativeUserLocation, type CameraRef, type LayerProps, type LayerSpecification } from "@maplibre/maplibre-react-native";
import type { FeatureCollection, Point, Position } from "geojson";
import { forwardRef, memo, useMemo } from "react";
import { StyleSheet } from "react-native";
import type { AreaData, SkiArea } from "../../shared/types";
import { POI_KINDS, type Poi } from "../../shared/data/pois";

const SHOWN_PLACES = new Set(["restaurant", "hut", "cafe", "bar", "viewpoint", "peak", "toilets", "medical"]);
const PLACE_COLORS: Record<string, string> = { restaurant: "#b5541d", hut: "#b5541d", cafe: "#b5541d", bar: "#7a3e9d", viewpoint: "#2c4a70", peak: "#5b6b7c", toilets: "#1a66d1", medical: "#d8283a" };
import { isLabelLayer, nativeBaseStyle, skiLayersBySource, withColorFilter, worldLayers } from "./nativeStyle";

const EMPTY: FeatureCollection = { type: "FeatureCollection", features: [] };
const NONE = "__none__";
const BASE_STYLE = nativeBaseStyle();
const WORLD_LAYERS = worldLayers();

export type MapPick =
  | { kind: "run"; area: string; group: string }
  | { kind: "lift"; area: string; id: string }
  | { kind: "area"; id: string }
  | { kind: "poi"; id: string }
  | { kind: "cluster"; at: Position };

interface Props {
  areas: SkiArea[];
  /** Pistes en liften op de kaart (al samengevoegd met selKey en kleur, zie mergeAreaData). */
  data: AreaData | null;
  rc: SkiArea["rc"];
  hiddenArea: string | null;
  selectedKey: string | null;
  cursor: Position | null;
  showUser: boolean;
  /** Berekende route: lijnen per stuk (met kleur) en de twee eindpunten. */
  route: { lines: FeatureCollection; points: FeatureCollection } | null;
  /** Familieleden (stippen met naam) en het ontmoetingspunt. */
  family: FeatureCollection | null;
  places: Poi[] | null;
  /** Alleen pistes van deze kleur fel tonen (hex), of null. */
  colorFilter: string | null;
  /** Opgenomen skidag. */
  track: Position[] | null;
  /** Hoogte vanaf de onderrand waarboven de kaartattributie zichtbaar blijft (boven het paneel). */
  attributionBottom?: number;
  /** Afstand vanaf de bovenrand voor het kompas (links, vrij van zoekbalk en knoppen). */
  compassTop?: number;
  onPick: (pick: MapPick) => void;
  /** Tik op de kaart zelf (niet op een piste of lift), bijv. voor "Kies op de kaart". */
  onMapPress?: (at: Position) => void;
}

function withSelection(layer: LayerSpecification, selected: string | null): LayerSpecification {
  if (layer.id === "run-selected-glow" || layer.id === "lift-selected-glow") {
    return { ...layer, filter: ["==", ["get", "selKey"], selected ?? NONE] } as LayerSpecification;
  }
  return layer;
}

export const SkiMap = memo(
  forwardRef<CameraRef, Props>(function SkiMap(
    { areas, data, rc, hiddenArea, selectedKey, cursor, showUser, route, family, places, track, colorFilter, attributionBottom = 10, compassTop = 120, onPick, onMapPress },
    cameraRef,
  ) {
    const bySource = useMemo(() => skiLayersBySource(rc), [rc]);
    const world = useMemo<FeatureCollection<Point>>(
      () => ({
        type: "FeatureCollection",
        features: areas
          .filter((a) => a.id !== hiddenArea)
          .map((a) => ({ type: "Feature", geometry: { type: "Point", coordinates: a.p }, properties: { id: a.id, name: a.n, km: a.km } })),
      }),
      [areas, hiddenArea],
    );
    const placeData = useMemo<FeatureCollection>(
      () => ({
        type: "FeatureCollection",
        features: (places ?? [])
          .filter((p) => SHOWN_PLACES.has(p.kind))
          .map((p) => ({
            type: "Feature",
            geometry: { type: "Point", coordinates: [p.lon, p.lat] },
            properties: { id: p.id, name: p.name !== POI_KINDS[p.kind].label ? p.name : "", color: PLACE_COLORS[p.kind] ?? "#526478", food: ["restaurant", "hut", "cafe", "bar"].includes(p.kind) },
          })),
      }),
      [places],
    );
    const cursorData = useMemo<FeatureCollection>(
      () => (cursor ? { type: "FeatureCollection", features: [{ type: "Feature", geometry: { type: "Point", coordinates: cursor }, properties: {} }] } : EMPTY),
      [cursor],
    );

    const layersFor = (source: "runs" | "lifts" | "stations") =>
      (bySource[source] ?? []).map((l) => {
        const spec = withColorFilter(withSelection(l, selectedKey), colorFilter);
        return <Layer key={spec.id} {...(spec as LayerProps)} {...(isLabelLayer(spec) ? {} : { beforeId: "peaks" })} />;
      });

    return (
      <Map
        style={StyleSheet.absoluteFill}
        mapStyle={BASE_STYLE}
        logo={false}
        compass
        compassHiddenFacingNorth
        compassPosition={{ top: Math.round(compassTop), left: 12 }}
        attributionPosition={{ bottom: Math.round(attributionBottom), left: 10 }}
        touchPitch
        onPress={(e) => onMapPress?.(e.nativeEvent.lngLat)}
      >
        <Camera ref={cameraRef} initialViewState={{ center: [10.5, 46.6], zoom: 5.2 }} maxZoom={17.5} />
        <Images images={{ "lift-arrow": require("../../assets/lift-arrow.png") }} />

        <GeoJSONSource
          id="world-areas"
          data={world}
          cluster
          clusterMaxZoom={5}
          clusterRadius={38}
          onPress={(e) => {
            const f = e.nativeEvent.features[0];
            if (!f) return;
            const p = f.properties ?? {};
            if (p.cluster || p.point_count) onPick({ kind: "cluster", at: (f.geometry as Point).coordinates });
            else if (p.id) onPick({ kind: "area", id: String(p.id) });
          }}
        >
          {WORLD_LAYERS.map((l) => (
            <Layer key={l.id} {...(l as LayerProps)} />
          ))}
        </GeoJSONSource>

        <GeoJSONSource
          id="runs"
          data={data?.runs ?? EMPTY}
          onPress={(e) => {
            const f = e.nativeEvent.features.find((x) => x.properties?.kind === "run");
            if (f) onPick({ kind: "run", area: String(f.properties?.area), group: String(f.properties?.group) });
          }}
        >
          {layersFor("runs")}
        </GeoJSONSource>
        <GeoJSONSource
          id="lifts"
          data={data?.lifts ?? EMPTY}
          onPress={(e) => {
            const f = e.nativeEvent.features.find((x) => x.properties?.kind === "lift");
            if (f) onPick({ kind: "lift", area: String(f.properties?.area), id: String(f.properties?.id) });
          }}
        >
          {layersFor("lifts")}
        </GeoJSONSource>
        <GeoJSONSource id="stations" data={data?.stations ?? EMPTY}>
          {layersFor("stations")}
        </GeoJSONSource>

        <GeoJSONSource
          id="places"
          data={placeData}
          onPress={(e) => {
            const f = e.nativeEvent.features[0];
            if (f?.properties?.id) onPick({ kind: "poi", id: String(f.properties.id) });
          }}
        >
          <Layer id="places-dots" type="circle" minzoom={12.5} paint={{ "circle-radius": ["case", ["get", "food"], 6, 5], "circle-color": ["get", "color"], "circle-stroke-color": "#ffffff", "circle-stroke-width": 2 }} />
          <Layer
            id="places-labels"
            type="symbol"
            minzoom={14}
            layout={{ "text-field": ["get", "name"], "text-font": ["Noto Sans Regular"], "text-size": 11, "text-offset": [0, 1], "text-anchor": "top", "text-max-width": 8, "text-optional": true }}
            paint={{ "text-color": "#3e4a59", "text-halo-color": "#ffffff", "text-halo-width": 1.5 }}
          />
        </GeoJSONSource>

        <GeoJSONSource
          id="track"
          data={track && track.length > 1 ? { type: "Feature", geometry: { type: "LineString", coordinates: track }, properties: {} } : EMPTY}
        >
          <Layer id="track-casing" type="line" layout={{ "line-cap": "round", "line-join": "round" }} paint={{ "line-color": "#ffffff", "line-width": 6 }} />
          <Layer id="track-line" type="line" layout={{ "line-cap": "round", "line-join": "round" }} paint={{ "line-color": "#7a3e9d", "line-width": 3.5 }} />
        </GeoJSONSource>

        <GeoJSONSource id="route-lines" data={route?.lines ?? EMPTY}>
          <Layer id="route-casing" type="line" layout={{ "line-cap": "round", "line-join": "round" }} paint={{ "line-color": "#ffffff", "line-width": 10, "line-opacity": 0.95 }} />
          <Layer
            id="route-line"
            type="line"
            filter={["!=", ["get", "kind"], "walk"]}
            layout={{ "line-cap": "round", "line-join": "round" }}
            paint={{ "line-color": ["get", "color"], "line-width": ["case", ["get", "active"], 7, 5] }}
          />
          <Layer
            id="route-walk"
            type="line"
            filter={["==", ["get", "kind"], "walk"]}
            layout={{ "line-cap": "round", "line-join": "round" }}
            paint={{ "line-color": "#526478", "line-width": 4, "line-dasharray": [1, 1.6] }}
          />
        </GeoJSONSource>
        <GeoJSONSource id="route-points" data={route?.points ?? EMPTY}>
          <Layer id="route-points" type="circle" paint={{ "circle-radius": 8, "circle-color": ["get", "color"], "circle-stroke-color": "#ffffff", "circle-stroke-width": 3 }} />
        </GeoJSONSource>

        <GeoJSONSource id="family" data={family ?? EMPTY}>
          <Layer
            id="family-dots"
            type="circle"
            filter={["!", ["has", "meet"]]}
            paint={{ "circle-radius": 9, "circle-color": ["get", "color"], "circle-opacity": ["case", ["get", "stale"], 0.45, 1], "circle-stroke-color": "#ffffff", "circle-stroke-width": 3 }}
          />
          <Layer id="family-meet" type="circle" filter={["has", "meet"]} paint={{ "circle-radius": 10, "circle-color": "#d8283a", "circle-stroke-color": "#ffffff", "circle-stroke-width": 3 }} />
          <Layer
            id="family-labels"
            type="symbol"
            layout={{ "text-field": ["get", "name"], "text-font": ["Noto Sans Bold"], "text-size": 13, "text-offset": [0, 1.4], "text-anchor": "top", "text-allow-overlap": true }}
            paint={{ "text-color": "#1d3550", "text-halo-color": "#ffffff", "text-halo-width": 2 }}
          />
        </GeoJSONSource>

        <GeoJSONSource id="profile-cursor" data={cursorData}>
          <Layer id="profile-cursor" type="circle" paint={{ "circle-radius": 7, "circle-color": "#12263c", "circle-stroke-color": "#ffffff", "circle-stroke-width": 3 }} />
        </GeoJSONSource>

        {showUser ? <NativeUserLocation /> : null}
      </Map>
    );
  }),
);
