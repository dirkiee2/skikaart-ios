import { Camera, GeoJSONSource, Images, Layer, Map, NativeUserLocation, type CameraRef, type LayerProps, type LayerSpecification } from "@maplibre/maplibre-react-native";
import type { FeatureCollection, Point, Position } from "geojson";
import { forwardRef, memo, useMemo } from "react";
import { StyleSheet } from "react-native";
import type { AreaData, SkiArea } from "../../shared/types";
import { isLabelLayer, nativeBaseStyle, skiLayersBySource, worldLayers } from "./nativeStyle";

const EMPTY: FeatureCollection = { type: "FeatureCollection", features: [] };
const NONE = "__none__";
const BASE_STYLE = nativeBaseStyle();
const WORLD_LAYERS = worldLayers();

export type MapPick =
  | { kind: "run"; area: string; group: string }
  | { kind: "lift"; area: string; id: string }
  | { kind: "area"; id: string }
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
  onPick: (pick: MapPick) => void;
}

function withSelection(layer: LayerSpecification, selected: string | null): LayerSpecification {
  if (layer.id === "run-selected-glow" || layer.id === "lift-selected-glow") {
    return { ...layer, filter: ["==", ["get", "selKey"], selected ?? NONE] } as LayerSpecification;
  }
  return layer;
}

export const SkiMap = memo(
  forwardRef<CameraRef, Props>(function SkiMap({ areas, data, rc, hiddenArea, selectedKey, cursor, showUser, onPick }, cameraRef) {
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
    const cursorData = useMemo<FeatureCollection>(
      () => (cursor ? { type: "FeatureCollection", features: [{ type: "Feature", geometry: { type: "Point", coordinates: cursor }, properties: {} }] } : EMPTY),
      [cursor],
    );

    const layersFor = (source: "runs" | "lifts" | "stations") =>
      (bySource[source] ?? []).map((l) => {
        const spec = withSelection(l, selectedKey);
        return <Layer key={spec.id} {...(spec as LayerProps)} {...(isLabelLayer(spec) ? {} : { beforeId: "peaks" })} />;
      });

    return (
      <Map
        style={StyleSheet.absoluteFill}
        mapStyle={BASE_STYLE}
        logo={false}
        compass
        compassHiddenFacingNorth
        attributionPosition={{ bottom: 8, left: 8 }}
        touchPitch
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

        <GeoJSONSource id="profile-cursor" data={cursorData}>
          <Layer id="profile-cursor" type="circle" paint={{ "circle-radius": 7, "circle-color": "#12263c", "circle-stroke-color": "#ffffff", "circle-stroke-width": 3 }} />
        </GeoJSONSource>

        {showUser ? <NativeUserLocation /> : null}
      </Map>
    );
  }),
);
