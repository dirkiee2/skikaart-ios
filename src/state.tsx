import type { CameraRef } from "@maplibre/maplibre-react-native";
import type { Position } from "geojson";
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { mergeAreaData } from "../shared/data/multiArea";
import type { SearchableArea } from "../shared/data/skiAreas";
import type { AreaData, SkiArea } from "../shared/types";
import { loadArea, loadIndex, type LoadedArea } from "./data/areas";
import type { Snap } from "./ui/Sheet";

export type Selection = { kind: "run"; group: string } | { kind: "lift"; id: string } | null;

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
  });
  const areaToken = useRef(0);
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
        set((p) => ({ ...p, area, loaded: null, loading: true, areaError: null, selection: null, cursor: null }));
        camera.current?.fitBounds(area.b, { padding: padding(), duration: 900 });
        snapSheet("half");
        loadArea(area).then(
          (loaded) => token === areaToken.current && set((p) => ({ ...p, loaded, loading: false })),
          () =>
            token === areaToken.current &&
            set((p) => ({ ...p, loading: false, areaError: "Pistes en liften laden lukt niet. Heb je internet? Eerder geopende gebieden werken ook offline." })),
        );
      },
      closeArea() {
        areaToken.current++;
        set((p) => ({ ...p, area: null, loaded: null, loading: false, areaError: null, selection: null, cursor: null }));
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
    }),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [camera, snapSheet, fetchIndex],
  );

  const mapData = useMemo(() => (s.area && s.loaded ? mergeAreaData([{ area: s.area, data: s.loaded.data }]) : null), [s.area, s.loaded]);

  return <Ctx.Provider value={{ s, a, mapData }}>{children}</Ctx.Provider>;
}
