import type { CameraRef } from "@maplibre/maplibre-react-native";
import * as Location from "expo-location";
import { StatusBar } from "expo-status-bar";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { Linking, Platform, Pressable, Settings, StyleSheet, useWindowDimensions, View } from "react-native";
import { GestureHandlerRootView } from "react-native-gesture-handler";
import { SafeAreaProvider, useSafeAreaInsets } from "react-native-safe-area-context";
import { runStartEndpoint } from "./shared/data/routing";
import { PISTE_COLORS } from "./shared/difficulty";
import { elevationSampler } from "./src/data/dem";
import { saveAreaOffline } from "./src/data/offline";

const elevate = (lon: number, lat: number) => elevationSampler.elevation(lon, lat);
import { SkiMap, type MapPick } from "./src/map/SkiMap";
import { AreaBody, AreaHead } from "./src/screens/Area";
import { LiftBody, LiftHead, PoiBody, PoiHead, RunBody, RunHead, autoOpen3d } from "./src/screens/Detail";
import { RouteBody, RouteHead, routeLineColor } from "./src/screens/Route";
import { WelcomeBody, WelcomeHead } from "./src/screens/Welcome";
import type { FeatureCollection } from "geojson";
import { AppProvider, useApp } from "./src/state";
import { FamilyProvider, useFamily } from "./src/family/FamilyProvider";
import { FamilyBody, FamilyHead } from "./src/screens/Family";
import { TrackBody, TrackHead } from "./src/screens/Track";
import { isTracking, startTracking } from "./src/tracking/recorder";
import Svg, { Circle, Path } from "react-native-svg";
import { Text } from "react-native";
import { C, shadow } from "./src/theme";
import { IconLocate } from "./src/ui/icons";
import { SearchBar } from "./src/ui/SearchBar";
import { Sheet, type SheetRef, type Snap } from "./src/ui/Sheet";

export default function App() {
  const camera = useRef<CameraRef>(null);
  const sheet = useRef<SheetRef>(null);
  const snapSheet = useCallback((snap: Snap) => sheet.current?.snapTo(snap), []);
  return (
    <GestureHandlerRootView style={{ flex: 1 }}>
      <SafeAreaProvider>
        <StatusBar style="dark" />
        <AppProvider camera={camera} snapSheet={snapSheet}>
          <FamilyLayer>
            <Screen camera={camera} sheet={sheet} />
          </FamilyLayer>
        </AppProvider>
      </SafeAreaProvider>
    </GestureHandlerRootView>
  );
}

function FamilyLayer({ children }: { children: React.ReactNode }) {
  const { a } = useApp();
  const onPosition = useCallback((p: [number, number]) => a.setUserPos(p), [a]);
  return <FamilyProvider onPosition={onPosition}>{children}</FamilyProvider>;
}

function Screen({ camera, sheet }: { camera: React.RefObject<CameraRef | null>; sheet: React.RefObject<SheetRef | null> }) {
  const { s, a, mapData } = useApp();
  const fam = useFamily();
  const insets = useSafeAreaInsets();
  const { height } = useWindowDimensions();
  const familyMap = useMemo<FeatureCollection | null>(() => {
    const st = fam.state;
    if (!st) return null;
    const now = Date.now();
    const features: FeatureCollection["features"] = st.members
      .filter((m) => m.pos && m.id !== st.you)
      .map((m) => ({
        type: "Feature",
        geometry: { type: "Point", coordinates: [m.pos!.lon, m.pos!.lat] },
        properties: { name: m.name, color: m.color, stale: now - m.pos!.ts > 15 * 60_000 },
      }));
    if (st.meet) features.push({ type: "Feature", geometry: { type: "Point", coordinates: [st.meet.lon, st.meet.lat] }, properties: { meet: true, name: `${st.meet.time} ${st.meet.name}` } });
    return { type: "FeatureCollection", features };
  }, [fam.state]);
  const [recording, setRecording] = useState(false);
  useEffect(() => {
    isTracking().then(setRecording);
  }, [s.trackOpen]);
  const onMap = fam.state ? fam.state.members.filter((m) => m.id !== fam.state!.you && m.pos && Date.now() - m.pos.ts < 15 * 60_000).length : 0;

  const onPick = useCallback(
    (p: MapPick) => {
      if (s.route) return; // Tijdens het plannen van een route: kaarttik is voor "Kies op de kaart".
      if (p.kind === "area") {
        const area = s.index?.byId.get(p.id);
        if (area) a.openArea(area);
      } else if (p.kind === "cluster") a.flyTo(p.at, 6.5);
      else if ((p.kind === "run" || p.kind === "lift") && s.area && p.area !== s.area.id) {
        const other = s.index?.byId.get(p.area);
        if (other) a.openAreaAndSelect(other, p.kind === "run" ? { kind: "run", group: p.group } : { kind: "lift", id: p.id });
      } else if (p.kind === "run" && p.area === s.area?.id) {
        a.select({ kind: "run", group: p.group });
        a.snapSheet("half");
      } else if (p.kind === "poi") {
        const poi = s.places?.list.find((x) => x.id === p.id);
        if (poi) {
          a.select({ kind: "poi", poi });
          a.snapSheet("half");
        }
      } else if (p.kind === "lift" && p.area === s.area?.id) {
        a.select({ kind: "lift", id: p.id });
        a.snapSheet("half");
      }
    },
    [s.index, s.area, s.route, s.places, a],
  );

  useDeepLinks();

  // Bij elk nieuw scherm in het paneel bovenaan beginnen.
  useEffect(() => sheet.current?.scrollToTop(), [s.area?.id, s.selection, !!s.route, fam.open, s.trackOpen, sheet]);
  // Een ander scherm openen (gebied, piste, route) sluit het familiepaneel.
  useEffect(() => {
    if (fam.open) fam.setOpen(false);
    if (s.trackOpen) a.setTrackOpen(false);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [s.area?.id, s.selection, !!s.route]);

  const locate = async () => {
    const perm = await Location.requestForegroundPermissionsAsync();
    if (perm.status !== "granted") return;
    const p = await Location.getCurrentPositionAsync({ accuracy: Location.Accuracy.High });
    const pos = [p.coords.longitude, p.coords.latitude];
    a.setUserPos(pos);
    a.flyTo(pos, 14.5);
  };

  const route = s.route;
  const routeMap = useMemo(() => {
    if (!route || !s.area) return null;
    const lines: FeatureCollection = { type: "FeatureCollection", features: [] };
    const active = route.activeLeg !== null && route.outcome?.ok ? route.outcome.legs[route.activeLeg]?.coords : undefined;
    const activeSet = new Set((active ?? []).map((c) => JSON.stringify(c[0])));
    if (route.status === "ready" && route.outcome?.ok) {
      for (const l of route.outcome.result.lines) {
        lines.features.push({
          type: "Feature",
          geometry: { type: "LineString", coordinates: l.coords },
          properties: { kind: l.kind, color: routeLineColor(l.kind, l.difficulty, s.area.rc), active: activeSet.has(JSON.stringify(l.coords[0])) },
        });
      }
    }
    const points: FeatureCollection = {
      type: "FeatureCollection",
      features: [
        ...(route.from ? [{ type: "Feature" as const, geometry: { type: "Point" as const, coordinates: [route.from.lon, route.from.lat] }, properties: { color: "#1f9a4b" } }] : []),
        ...(route.to ? [{ type: "Feature" as const, geometry: { type: "Point" as const, coordinates: [route.to.lon, route.to.lat] }, properties: { color: "#d8283a" } }] : []),
      ],
    };
    return { lines, points };
  }, [route, s.area]);

  const onMapPress = useCallback(
    (at: number[]) => {
      const r = s.route;
      if (!r?.mapPick || !r.picking) return;
      a.updateRoute({ [r.picking]: { label: "Punt op de kaart", lon: at[0], lat: at[1] }, picking: null, mapPick: false, status: "idle", activeLeg: null });
      a.snapSheet("half");
    },
    [s.route, a],
  );

  const sel = s.selection;
  const selectedKey = s.area && sel && sel.kind !== "poi" ? `${s.area.id}|${sel.kind === "run" ? sel.group : sel.id}` : null;
  const view = s.trackOpen ? "track" : fam.open ? "family" : !s.area ? "welcome" : s.route ? "route" : sel?.kind === "run" ? "run" : sel?.kind === "lift" ? "lift" : sel?.kind === "poi" ? "poi" : "area";
  const attributionBottom = Math.max(10, Math.min(s.sheetVisible, Math.max(120, height - insets.top - 130)) + 10);
  const compassTop = insets.top + 70;

  return (
    <View style={{ flex: 1, backgroundColor: C.snow }}>
      <SkiMap
        ref={camera}
        areas={s.index?.areas ?? []}
        data={mapData}
        rc={s.area?.rc ?? "e"}
        hiddenArea={s.area?.id ?? null}
        selectedKey={selectedKey}
        cursor={s.cursor}
        showUser={!!s.userPos}
        route={routeMap}
        family={familyMap}
        places={s.places?.status === "ready" ? s.places.list : null}
        track={s.trackLine}
        colorFilter={s.colorFilter ? PISTE_COLORS[s.colorFilter] : null}
        attributionBottom={attributionBottom}
        compassTop={compassTop}
        onPick={onPick}
        onMapPress={onMapPress}
      />
      <SearchBar />
      <View style={[styles.controls, shadow, { top: insets.top + 70 }]}>
        <Pressable
          style={styles.ctrl}
          onPress={() => {
            if (fam.open) fam.setOpen(false);
            a.setTrackOpen(!s.trackOpen);
          }}
          accessibilityLabel={recording ? "Mijn skidag, bezig met opnemen" : "Mijn skidag"}
          testID="btn-track"
        >
          <Svg width={22} height={22} viewBox="0 0 24 24" fill="none" stroke={C.ink} strokeWidth={2.2} strokeLinecap="round" strokeLinejoin="round">
            <Circle cx="12" cy="13" r="8" />
            <Path d="M12 9v4l2.5 2.5M9.5 2.5h5" />
          </Svg>
          {recording ? <View style={styles.rec} /> : null}
        </Pressable>
        <View style={styles.sep} />
        <Pressable
          style={styles.ctrl}
          onPress={() => {
            if (s.trackOpen) a.setTrackOpen(false);
            fam.setOpen(!fam.open);
            a.snapSheet("full");
          }}
          accessibilityLabel={fam.state ? `Familie, ${onMap} op de kaart` : "Familie"}
          testID="btn-family"
        >
          <Svg width={22} height={22} viewBox="0 0 24 24" fill={fam.state ? C.focus : C.ink}>
            <Circle cx="8.5" cy="8" r="3" />
            <Circle cx="16.5" cy="9.5" r="2.5" />
            <Path d="M3 19c0-3.3 2.5-5.5 5.5-5.5S14 15.7 14 19z" />
            <Path d="M14.6 14.2c.6-.3 1.2-.4 1.9-.4 2.5 0 4.5 1.9 4.5 4.7h-5.3" />
          </Svg>
          {onMap ? (
            <View style={styles.badge}>
              <Text style={styles.badgeText}>{onMap}</Text>
            </View>
          ) : null}
        </Pressable>
        <View style={styles.sep} />
        <Pressable style={styles.ctrl} onPress={locate} accessibilityLabel="Toon mijn locatie" testID="btn-locate">
          <IconLocate />
        </Pressable>
      </View>
      <Sheet
        ref={sheet}
        peekHeight={view === "welcome" ? 150 : 130}
        onSnap={a.sheetChanged}
        head={view === "track" ? <TrackHead /> : view === "family" ? <FamilyHead /> : view === "welcome" ? <WelcomeHead /> : view === "route" ? <RouteHead /> : view === "poi" ? <PoiHead /> : view === "run" ? <RunHead /> : view === "lift" ? <LiftHead /> : <AreaHead />}
      >
        {view === "track" ? <TrackBody /> : view === "family" ? <FamilyBody /> : view === "welcome" ? <WelcomeBody /> : view === "route" ? <RouteBody /> : view === "poi" ? <PoiBody /> : view === "run" ? <RunBody /> : view === "lift" ? <LiftBody /> : <AreaBody />}
      </Sheet>
    </View>
  );
}

/**
 * Links als skikaart://gebied/<id> of skikaart://gebied/<id>/piste/<groep> openen het gebied
 * of de piste. Handig om te delen, en voor de automatische schermafdrukken in de build.
 */
function useDeepLinks() {
  const { s, a } = useApp();
  const fam = useFamily();
  const pending = useRef<string | null>(null);
  const handle = useCallback(
    (url: string | null | undefined) => {
      if (!url) return;
      const day = /skidag(\/start)?/.exec(url);
      if (day) {
        // skikaart://skidag opent "Mijn skidag"; /start begint meteen met opnemen (voor de test).
        if (day[1]) startTracking(null, { askNotifications: false }).catch(() => {});
        a.setTrackOpen(true);
        return;
      }
      const invite = /familie[/=]([A-Za-z0-9-]{6,7})/.exec(url);
      if (invite) {
        fam.setOpen(true, invite[1].toUpperCase());
        a.snapSheet("full");
        return;
      }
      if (!s.index) {
        pending.current = url;
        return;
      }
      const m = /gebied\/([0-9a-f]+)(?:\/(piste|lift|route|bewaar|vlucht)\/?(.*))?/.exec(url);
      const area = m && s.index.byId.get(m[1]);
      if (!area) return;
      if (s.area?.id !== area.id) a.openArea(area);
      if (m[2] === "bewaar") {
        // Alleen voor de automatische test: meteen offline bewaren.
        saveAreaOffline(area, () => {}).catch(() => {});
        return;
      }
      if (m[2] === "vlucht") autoOpen3d.current = "fly";
      if (m[2]) pendingSelect.current = { kind: m[2] === "piste" || m[2] === "vlucht" ? "run" : m[2] === "lift" ? "lift" : "route", key: decodeURIComponent(m[3]) };
    },
    [s.index, s.area, a, fam],
  );
  const pendingSelect = useRef<{ kind: "run" | "lift" | "route"; key: string } | null>(null);
  useEffect(() => {
    Linking.getInitialURL().then(handle);
    // Voor automatische tests: starten met het argument -skikaartStart "gebied/..." (iOS).
    if (Platform.OS === "ios") {
      const start = Settings.get("skikaartStart");
      if (typeof start === "string" && start) handle(`skikaart://${start}`);
    }
    const sub = Linking.addEventListener("url", (e) => handle(e.url));
    return () => sub.remove();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  useEffect(() => {
    if (s.index && pending.current) {
      const u = pending.current;
      pending.current = null;
      handle(u);
    }
  }, [s.index, handle]);
  useEffect(() => {
    const p = pendingSelect.current;
    if (!p || !s.loaded) return;
    pendingSelect.current = null;
    const byRef = (k: string) => s.loaded!.groups.get(k) ?? s.loaded!.runs.find((r) => r.props.ref === k);
    if (p.kind === "run") {
      const g = byRef(p.key);
      if (g) a.select({ kind: "run", group: g.key });
    } else if (p.kind === "route") {
      // route/<piste-van>-<piste-naar>: van het begin van de ene naar het begin van de andere piste.
      const [f, t] = p.key.split("-").map(byRef);
      if (f && t) Promise.all([runStartEndpoint(f, elevate), runStartEndpoint(t, elevate)]).then(([x, y]) => x && y && a.openRoute(y, x));
    } else a.select({ kind: "lift", id: p.key });
  }, [s.loaded, a]);
}

const styles = StyleSheet.create({
  controls: { position: "absolute", right: 12, borderRadius: 18, backgroundColor: C.glass, padding: 4 },
  ctrl: { width: 46, height: 46, alignItems: "center", justifyContent: "center", borderRadius: 14 },
  sep: { height: 1, marginHorizontal: 8, backgroundColor: C.line },
  badge: { position: "absolute", top: 3, right: 3, minWidth: 17, height: 17, borderRadius: 9, backgroundColor: C.focus, alignItems: "center", justifyContent: "center", paddingHorizontal: 4 },
  badgeText: { color: "#fff", fontSize: 11, fontWeight: "800" },
  rec: { position: "absolute", top: 6, right: 6, width: 10, height: 10, borderRadius: 5, backgroundColor: C.danger, borderWidth: 2, borderColor: "#fff" },
});
