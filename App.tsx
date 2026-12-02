import type { CameraRef } from "@maplibre/maplibre-react-native";
import * as Location from "expo-location";
import * as SplashScreen from "expo-splash-screen";
import { StatusBar } from "expo-status-bar";
import type { FeatureCollection } from "geojson";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { Linking, Platform, Pressable, Settings, StyleSheet, Text, useWindowDimensions, View } from "react-native";
import { GestureHandlerRootView } from "react-native-gesture-handler";
import Animated, { useAnimatedStyle, useReducedMotion, useSharedValue, withRepeat, withTiming } from "react-native-reanimated";
import { SafeAreaProvider, useSafeAreaInsets } from "react-native-safe-area-context";
import { runStartEndpoint } from "./shared/data/routing";
import { PISTE_COLORS } from "./shared/difficulty";
import { elevationSampler } from "./src/data/dem";
import { saveAreaOffline } from "./src/data/offline";
import { FamilyProvider, useFamily } from "./src/family/FamilyProvider";
import { SkiMap, type MapPick } from "./src/map/SkiMap";
import { AreaBody, AreaHead } from "./src/screens/Area";
import { LiftBody, LiftHead, PoiBody, PoiHead, RunBody, RunHead, autoOpen3d } from "./src/screens/Detail";
import { FamilyBody, FamilyHead } from "./src/screens/Family";
import { RouteBody, RouteHead, routeLineColor } from "./src/screens/Route";
import { TrackBody, TrackHead } from "./src/screens/Track";
import { WelcomeBody, WelcomeHead } from "./src/screens/Welcome";
import { AppProvider, useApp } from "./src/state";
import { R, ThemeProvider, useTheme } from "./src/theme";
import { isTracking, startTracking } from "./src/tracking/recorder";
import { GlassGroup, GlassSurface } from "./src/ui/Glass";
import { IconFamily, IconLocate, IconTrack } from "./src/ui/icons";
import { SearchResultsBody, SheetSearchBar } from "./src/ui/SearchBar";
import { Sheet, type SheetRef, type Snap } from "./src/ui/Sheet";
import { computeAttributionBottom } from "./src/ui/sheetLayout";
import { ToastProvider } from "./src/ui/Toast";

SplashScreen.preventAutoHideAsync().catch(() => {});
SplashScreen.setOptions({ fade: true, duration: 350 });

const elevate = (lon: number, lat: number) => elevationSampler.elevation(lon, lat);

export default function App() {
  const camera = useRef<CameraRef>(null);
  const sheet = useRef<SheetRef>(null);
  const snapSheet = useCallback((snap: Snap) => sheet.current?.snapTo(snap), []);
  const splashHidden = useRef(false);

  const onRootLayout = useCallback(() => {
    if (splashHidden.current) return;
    splashHidden.current = true;
    SplashScreen.hideAsync().catch(() => {});
  }, []);

  return (
    <GestureHandlerRootView style={{ flex: 1 }} onLayout={onRootLayout}>
      <SafeAreaProvider>
        <ThemeProvider>
          <ToastProvider>
            <AppProvider camera={camera} snapSheet={snapSheet}>
              <FamilyLayer>
                <Screen camera={camera} sheet={sheet} />
              </FamilyLayer>
            </AppProvider>
          </ToastProvider>
        </ThemeProvider>
      </SafeAreaProvider>
    </GestureHandlerRootView>
  );
}

function FamilyLayer({ children }: { children: React.ReactNode }) {
  const { a } = useApp();
  const onPosition = useCallback((p: [number, number]) => a.setUserPos(p), [a]);
  return <FamilyProvider onPosition={onPosition}>{children}</FamilyProvider>;
}

/** Subtiele ademende opname-stip (respecteert Verminder beweging). */
function RecordingDot() {
  const { c } = useTheme();
  const reduced = useReducedMotion();
  const pulse = useSharedValue(1);

  useEffect(() => {
    if (reduced) {
      pulse.value = 1;
      return;
    }
    pulse.value = withRepeat(withTiming(0.35, { duration: 900 }), -1, true);
  }, [reduced, pulse]);

  const anim = useAnimatedStyle(() => ({ opacity: pulse.value }));
  return <Animated.View style={[styles.rec, { backgroundColor: c.danger, borderColor: c.paper }, anim]} />;
}

function Screen({ camera, sheet }: { camera: React.RefObject<CameraRef | null>; sheet: React.RefObject<SheetRef | null> }) {
  const { s, a, mapData } = useApp();
  const { c, shadow } = useTheme();
  const fam = useFamily();
  const insets = useSafeAreaInsets();
  const { height } = useWindowDimensions();
  const [searchQuery, setSearchQuery] = useState("");

  // Wis zoektekst zodra globale zoekmodus wordt gesloten (door selectie of navigatie elders).
  useEffect(() => {
    if (!s.searchOpen && searchQuery) setSearchQuery("");
  }, [s.searchOpen, searchQuery]);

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

  // Bij elk nieuw scherm (of openen van zoeken) bovenaan beginnen; bij annuleren van zoeken blijft scrollpositie behouden.
  useEffect(() => sheet.current?.scrollToTop(), [s.area?.id, s.selection, !!s.route, fam.open, s.trackOpen, sheet]);
  useEffect(() => {
    if (s.searchOpen) sheet.current?.scrollToTop();
  }, [s.searchOpen, sheet]);
  // Een ander scherm openen (gebied, piste, route) sluit het familie- en skidagpaneel.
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
    const activeSet = new Set((active ?? []).map((pt) => JSON.stringify(pt[0])));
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
  const attributionBottom = computeAttributionBottom({ windowHeight: height, insetTop: insets.top, sheetVisible: s.sheetVisible });
  const compassTop = insets.top + 10;
  // Statusbalk blijft donker boven de lichte sneeuwkaart (ook in donkere modus, want het paneel begint op insets.top + 8).
  const statusBarStyle = "dark";
  // Zwevende kaartknoppen verbergen (en uit aanraking/VoiceOver halen) zodra het paneel ze op `full` bedekt.
  const controlsCovered = s.snap === "full" || s.searchOpen;
  // Zoekbalk staat op een vaste plek in de boom zodat focus en toetsenbord nooit wegvallen op Welkom/Gebied.
  const showInlineSearch = s.searchOpen || view === "welcome" || view === "area";

  const sheetHead = (
    <View style={{ gap: 10 }}>
      {!s.searchOpen && view === "area" ? <AreaHead /> : null}
      {showInlineSearch ? (
        <SheetSearchBar
          query={searchQuery}
          onChangeQuery={setSearchQuery}
          autoFocus={s.searchOpen && view !== "welcome" && view !== "area"}
        />
      ) : null}
      {!s.searchOpen && view === "welcome" ? <WelcomeHead /> : null}
      {!s.searchOpen && view === "track" ? <TrackHead /> : null}
      {!s.searchOpen && view === "family" ? <FamilyHead /> : null}
      {!s.searchOpen && view === "route" ? <RouteHead /> : null}
      {!s.searchOpen && view === "poi" ? <PoiHead /> : null}
      {!s.searchOpen && view === "run" ? <RunHead /> : null}
      {!s.searchOpen && view === "lift" ? <LiftHead /> : null}
    </View>
  );

  return (
    <View style={{ flex: 1, backgroundColor: c.snow }}>
      <StatusBar style={statusBarStyle} />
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
      {!controlsCovered ? (
        <View style={[styles.controlsWrap, { top: insets.top + 10 }]} pointerEvents="box-none">
          <GlassGroup spacing={10} style={styles.controlsStack}>
            <View style={shadow}>
              <GlassSurface interactive style={styles.controlGroup}>
                <Pressable
                  style={styles.ctrl}
                  onPress={() => {
                    if (fam.open) fam.setOpen(false);
                    a.setTrackOpen(!s.trackOpen);
                  }}
                  accessibilityRole="button"
                  accessibilityLabel={recording ? "Mijn skidag, bezig met opnemen" : "Mijn skidag"}
                  testID="btn-track"
                >
                  <IconTrack size={21} color={s.trackOpen ? c.focus : c.ink} />
                  {recording ? <RecordingDot /> : null}
                </Pressable>
                <View style={[styles.sep, { backgroundColor: c.line }]} />
                <Pressable
                  style={styles.ctrl}
                  onPress={() => {
                    if (s.trackOpen) a.setTrackOpen(false);
                    fam.setOpen(!fam.open);
                    a.snapSheet("full");
                  }}
                  accessibilityRole="button"
                  accessibilityLabel={fam.state ? `Familie, ${onMap} op de kaart` : "Familie"}
                  testID="btn-family"
                >
                  <IconFamily size={21} color={fam.open || fam.state ? c.focus : c.ink} />
                  {onMap ? (
                    <View style={[styles.badge, { backgroundColor: c.focus }]}>
                      <Text style={[styles.badgeText, { color: c.primaryText }]}>{onMap}</Text>
                    </View>
                  ) : null}
                </Pressable>
              </GlassSurface>
            </View>
            <View style={shadow}>
              <GlassSurface interactive style={styles.locatePill}>
                <Pressable
                  style={styles.locateBtn}
                  onPress={locate}
                  accessibilityRole="button"
                  accessibilityLabel="Toon mijn locatie"
                  testID="btn-locate"
                >
                  <IconLocate size={19} color={c.ink} />
                </Pressable>
              </GlassSurface>
            </View>
          </GlassGroup>
        </View>
      ) : null}
      <Sheet
        ref={sheet}
        peekHeight={view === "welcome" || view === "area" ? 156 : 124}
        viewKey={s.searchOpen ? "search" : `${view}:${s.area?.id ?? ""}`}
        onSnap={a.sheetChanged}
        head={sheetHead}
      >
        {s.searchOpen ? <SearchResultsBody query={searchQuery} onClear={() => setSearchQuery("")} /> : null}
        {/* Onderliggend scherm blijft gemount tijdens zoeken zodat tabkeuze en formulierinvoer 100% behouden blijven bij Annuleer. */}
        <View
          style={s.searchOpen ? styles.hiddenBody : undefined}
          accessibilityElementsHidden={s.searchOpen}
          importantForAccessibility={s.searchOpen ? "no-hide-descendants" : "auto"}
        >
          {view === "track" ? <TrackBody /> : view === "family" ? <FamilyBody /> : view === "welcome" ? <WelcomeBody /> : view === "route" ? <RouteBody /> : view === "poi" ? <PoiBody /> : view === "run" ? <RunBody /> : view === "lift" ? <LiftBody /> : <AreaBody />}
        </View>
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
  const pendingSelect = useRef<{ kind: "run" | "lift" | "route"; key: string } | null>(null);

  const applySelect = useCallback(
    (p: { kind: "run" | "lift" | "route"; key: string }) => {
      if (!s.loaded) return false;
      const byRef = (k: string) => s.loaded!.groups.get(k) ?? s.loaded!.runs.find((r) => r.props.ref === k);
      if (p.kind === "run") {
        const g = byRef(p.key);
        if (g) a.select({ kind: "run", group: g.key });
      } else if (p.kind === "route") {
        // route/<piste-van>-<piste-naar>: van het begin van de ene naar het begin van de andere piste.
        const [f, t] = p.key.split("-").map(byRef);
        if (f && t) Promise.all([runStartEndpoint(f, elevate), runStartEndpoint(t, elevate)]).then(([x, y]) => x && y && a.openRoute(y, x));
      } else {
        a.select({ kind: "lift", id: p.key });
      }
      return true;
    },
    [s.loaded, a],
  );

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
      const m = /gebied\/([0-9a-f]+)(?:\/(piste|lift|route|bewaar|vlucht|zoek)\/?(.*))?/.exec(url);
      if (!m && /\/?zoek$/.test(url)) {
        a.openSearch();
        return;
      }
      const area = m && s.index.byId.get(m[1]);
      if (!area) return;
      const sameArea = s.area?.id === area.id;
      if (!sameArea) a.openArea(area);
      if (m[2] === "bewaar") {
        // Alleen voor de automatische test: meteen offline bewaren.
        saveAreaOffline(area, () => {}).catch(() => {});
        return;
      }
      if (m[2] === "zoek") {
        a.openSearch();
        return;
      }
      if (m[2] === "vlucht") autoOpen3d.current = "fly";
      if (m[2]) {
        const next = { kind: (m[2] === "piste" || m[2] === "vlucht" ? "run" : m[2] === "lift" ? "lift" : "route") as "run" | "lift" | "route", key: decodeURIComponent(m[3]) };
        if (sameArea && s.loaded) applySelect(next);
        else pendingSelect.current = next;
      } else if (sameArea) {
        a.select(null);
      }
    },
    [s.index, s.area, s.loaded, a, fam, applySelect],
  );
  const handleRef = useRef(handle);
  handleRef.current = handle;

  useEffect(() => {
    Linking.getInitialURL().then((u) => handleRef.current(u));
    // Voor automatische tests: starten met het argument -skikaartStart "gebied/..." (iOS).
    if (Platform.OS === "ios") {
      const start = Settings.get("skikaartStart");
      if (typeof start === "string" && start) handleRef.current(`skikaart://${start}`);
    }
    const sub = Linking.addEventListener("url", (e) => handleRef.current(e.url));
    return () => sub.remove();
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
    applySelect(p);
  }, [s.loaded, applySelect]);
}

const styles = StyleSheet.create({
  controlsWrap: { position: "absolute", right: 12 },
  controlsStack: { alignItems: "center", gap: 10 },
  controlGroup: { borderRadius: R.control, padding: 4 },
  ctrl: { width: 46, height: 46, alignItems: "center", justifyContent: "center", borderRadius: 20 },
  sep: { height: StyleSheet.hairlineWidth, marginHorizontal: 10 },
  locatePill: { borderRadius: 25 },
  locateBtn: { width: 50, height: 50, alignItems: "center", justifyContent: "center", borderRadius: 25 },
  badge: { position: "absolute", top: 4, right: 4, minWidth: 18, height: 18, borderRadius: 9, alignItems: "center", justifyContent: "center", paddingHorizontal: 4 },
  badgeText: { fontSize: 11, fontWeight: "800", fontVariant: ["tabular-nums"] },
  rec: { position: "absolute", top: 6, right: 6, width: 10, height: 10, borderRadius: 5, borderWidth: 2 },
  hiddenBody: { display: "none" },
});
