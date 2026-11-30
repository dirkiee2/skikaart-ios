import type { CameraRef } from "@maplibre/maplibre-react-native";
import type { Position } from "geojson";
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { mergeAreaData, nearbyAreas } from "../shared/data/multiArea";
import type { PisteColor } from "../shared/difficulty";
import type { SearchableArea } from "../shared/data/skiAreas";
import type { AreaData, SkiArea } from "../shared/types";
import { loadArea, loadIndex, type LoadedArea } from "./data/areas";
import type { Snap } from "./ui/Sheet";
import type { Endpoint, MaxDifficulty } from "../shared/data/routing";
import type { RouteOutcome } from "./data/route";
import type { Poi } from "../shared/data/pois";
import { loadPlaces } from "./data/places";
import { readJson, writeJson } from "./data/storage";

export type Selection = { kind: "run"; group: string } | { kind: "lift"; id: string } | { kind: "poi"; poi: Poi } | null;

export interface RouteState {
  from: Endpoint | null;
  to: Endpoint | null;
  max: MaxDifficulty;
  /** Welk veld je nu kiest (lijst open), of op de kaart tikt. */
  picking: "from" | "to" | null;
  mapPick: boolean;
  status: "idle" | "busy" | "ready" | "error";
  outcome?: RouteOutcome;
  activeLeg: number | null;
}

export interface AppState {
  index: { areas: SkiArea[]; byId: Map<string, SkiArea>; searchable: SearchableArea[] } | null;
  indexError: string | null;
  area: SkiArea | null;
  loaded: LoadedArea | null;
  loading: boolean;
  areaError: string | null;
  selection: Selection;
  cursor: Position | null;
  userPos: Position | null;
  sheetVisible: number;
  snap: Snap;
  route: RouteState | null;
  places: { areaId: string; status: "loading" | "ready" | "error"; list: Poi[] } | null;
  /** Scherm "Mijn skidag" open, en de opgenomen lijn op de kaart. */
  trackOpen: boolean;
  trackLine: Position[] | null;
  /** Kleurfilter in de pistelijst (ook op de kaart). */
  colorFilter: PisteColor | null;
  /** Buurgebieden die ook op de kaart staan (en meetellen in de routeplanner). */
  neighbors: LoadedArea[];
  /** Na het laden van een gebied meteen deze piste of lift kiezen (tik op een buurgebied). */
  pendingSelect: Selection;
}

interface Actions {
  openArea(area: SkiArea): void;
  closeArea(): void;
  select(sel: Selection): void;
  setCursor(p: Position | null): void;
  setUserPos(p: Position | null): void;
  sheetChanged(snap: Snap, visible: number): void;
  snapSheet(snap: Snap): void;
  fit(bounds: [number, number, number, number]): void;
  flyTo(center: Position, zoom: number): void;
  retryIndex(): void;
  openRoute(to?: Endpoint | null, from?: Endpoint | null): void;
  closeRoute(): void;
  updateRoute(patch: Partial<RouteState>): void;
  setTrackOpen(open: boolean): void;
  setTrackLine(line: Position[] | null): void;
  setColorFilter(c: PisteColor | null): void;
  openAreaAndSelect(area: SkiArea, sel: Selection): void;
}

const Ctx = createContext<{ s: AppState; a: Actions; mapData: AreaData | null } | null>(null);

export function useApp() {
  const v = useContext(Ctx);
  if (!v) throw new Error("useApp buiten AppProvider");
  return v;
}

export function AppProvider({
  children,
  camera,
  snapSheet,
}: {
  children: ReactNode;
  camera: React.RefObject<CameraRef | null>;
  snapSheet: (snap: Snap) => void;
}) {
  const [s, set] = useState<AppState>({
    index: null,
    indexError: null,
    area: null,
    loaded: null,
    loading: false,
    areaError: null,
    selection: null,
    cursor: null,
    userPos: null,
    sheetVisible: 300,
    snap: "half",
    route: null,
    places: null,
    trackOpen: false,
    trackLine: null,
    colorFilter: null,
    neighbors: [],
    pendingSelect: null,
  });
  const areaToken = useRef(0);
  // Laatst gekozen routevoorkeur (snelste, tot rood, ...) onthouden.
  const routeMax = useRef<MaxDifficulty>("all");
  useEffect(() => {
    readJson<{ max: MaxDifficulty }>("route-prefs.json").then((p) => p && (routeMax.current = p.max));
  }, []);
  const state = useRef(s);
  state.current = s;

  const fetchIndex = useCallback(() => {
    set((p) => ({ ...p, indexError: null }));
    loadIndex().then(
      (index) => set((p) => ({ ...p, index })),
      () => set((p) => ({ ...p, indexError: "De skigebieden konden niet worden geladen. Controleer je internet." })),
    );
  }, []);
  useEffect(fetchIndex, [fetchIndex]);

  const padding = () => ({ top: 120, bottom: Math.min(state.current.sheetVisible, 520) + 16, left: 24, right: 64 });

  const a: Actions = useMemo(
    () => ({
      openArea(area) {
        const token = ++areaToken.current;
        set((p) => ({ ...p, area, loaded: null, loading: true, areaError: null, selection: null, cursor: null, route: null, places: null, colorFilter: null, neighbors: [], pendingSelect: null }));
        camera.current?.fitBounds(area.b, { padding: padding(), duration: 900 });
        snapSheet("half");
        loadArea(area).then(
          (loaded) => {
            if (token !== areaToken.current) return;
            set((p) => ({
              ...p,
              loaded,
              loading: false,
              places: { areaId: area.id, status: "loading", list: [] },
              selection: p.pendingSelect ?? p.selection,
              pendingSelect: null,
            }));
            // Buurgebieden (bijv. Gerlos naast de Zillertal Arena) ook op de kaart, op de achtergrond.
            const idx = state.current.index;
            if (idx) {
              const near = nearbyAreas(idx.areas, area, 4, 15).filter((n) => n.km >= 3);
              Promise.allSettled(near.map((n) => loadArea(n))).then((rs) => {
                if (token !== areaToken.current) return;
                const neighbors = rs.flatMap((r) => (r.status === "fulfilled" ? [r.value] : []));
                set((p) => ({ ...p, neighbors }));
              });
            }
            loadPlaces(area, loaded.data).then(
              (list) => token === areaToken.current && set((p) => ({ ...p, places: { areaId: area.id, status: "ready", list } })),
              () => token === areaToken.current && set((p) => ({ ...p, places: { areaId: area.id, status: "error", list: [] } })),
            );
          },
          () =>
            token === areaToken.current &&
            set((p) => ({ ...p, loading: false, areaError: "Pistes en liften laden lukt niet. Heb je internet? Eerder geopende gebieden werken ook offline." })),
        );
      },
      closeArea() {
        areaToken.current++;
        set((p) => ({ ...p, area: null, loaded: null, loading: false, areaError: null, selection: null, cursor: null, route: null, places: null, colorFilter: null, neighbors: [] }));
        snapSheet("half");
      },
      select(selection) {
        set((p) => ({ ...p, selection, cursor: null }));
      },
      setCursor(cursor) {
        set((p) => ({ ...p, cursor }));
      },
      setUserPos(userPos) {
        set((p) => ({ ...p, userPos }));
      },
      sheetChanged(snap, visible) {
        set((p) => ({ ...p, snap, sheetVisible: visible }));
      },
      snapSheet,
      fit(bounds) {
        camera.current?.fitBounds(bounds, { padding: padding(), duration: 800 });
      },
      flyTo(center, zoom) {
        camera.current?.flyTo({ center: [center[0], center[1]], zoom, duration: 900 });
      },
      retryIndex: fetchIndex,
      openRoute(to, from) {
        const me = state.current.userPos;
        set((p) => ({
          ...p,
          selection: null,
          cursor: null,
          route: {
            from: from ?? (me ? { label: "Mijn locatie", lon: me[0], lat: me[1] } : null),
            to: to ?? null,
            max: p.route?.max ?? routeMax.current,
            picking: to ? null : "to",
            mapPick: false,
            status: "idle",
            activeLeg: null,
          },
        }));
        snapSheet("half");
      },
      closeRoute() {
        set((p) => ({ ...p, route: null }));
      },
      setTrackOpen(trackOpen) {
        set((p) => ({ ...p, trackOpen }));
        if (trackOpen) snapSheet("half");
      },
      setColorFilter(colorFilter) {
        set((p) => ({ ...p, colorFilter }));
      },
      openAreaAndSelect(area, sel) {
        this.openArea(area);
        set((p) => ({ ...p, pendingSelect: sel }));
      },
      setTrackLine(trackLine) {
        set((p) => ({ ...p, trackLine }));
      },
      updateRoute(patch) {
        if (patch.max) {
          routeMax.current = patch.max;
          void writeJson("route-prefs.json", { max: patch.max });
        }
        set((p) => (p.route ? { ...p, route: { ...p.route, ...patch } } : p));
      },
    }),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [camera, snapSheet, fetchIndex],
  );

  const mapData = useMemo(
    () =>
      s.area && s.loaded
        ? mergeAreaData([{ area: s.area, data: s.loaded.data }, ...s.neighbors.map((n) => ({ area: n.area, data: n.data }))])
        : null,
    [s.area, s.loaded, s.neighbors],
  );

  return <Ctx.Provider value={{ s, a, mapData }}>{children}</Ctx.Provider>;
}
