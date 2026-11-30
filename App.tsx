import type { CameraRef } from "@maplibre/maplibre-react-native";
import * as Location from "expo-location";
import { StatusBar } from "expo-status-bar";
import { useCallback, useEffect, useRef } from "react";
import { Linking, Pressable, StyleSheet, View } from "react-native";
import { GestureHandlerRootView } from "react-native-gesture-handler";
import { SafeAreaProvider, useSafeAreaInsets } from "react-native-safe-area-context";
import { SkiMap, type MapPick } from "./src/map/SkiMap";
import { AreaBody, AreaHead } from "./src/screens/Area";
import { LiftBody, LiftHead, RunBody, RunHead } from "./src/screens/Detail";
import { WelcomeBody, WelcomeHead } from "./src/screens/Welcome";
import { AppProvider, useApp } from "./src/state";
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
          <Screen camera={camera} sheet={sheet} />
        </AppProvider>
      </SafeAreaProvider>
    </GestureHandlerRootView>
  );
}

function Screen({ camera, sheet }: { camera: React.RefObject<CameraRef | null>; sheet: React.RefObject<SheetRef | null> }) {
  const { s, a, mapData } = useApp();
  const insets = useSafeAreaInsets();

  const onPick = useCallback(
    (p: MapPick) => {
      if (p.kind === "area") {
        const area = s.index?.byId.get(p.id);
        if (area) a.openArea(area);
      } else if (p.kind === "cluster") a.flyTo(p.at, 6.5);
      else if (p.kind === "run" && p.area === s.area?.id) {
        a.select({ kind: "run", group: p.group });
        a.snapSheet("half");
      } else if (p.kind === "lift" && p.area === s.area?.id) {
        a.select({ kind: "lift", id: p.id });
        a.snapSheet("half");
      }
    },
    [s.index, s.area, a],
  );

  useDeepLinks();

  // Bij elk nieuw scherm in het paneel bovenaan beginnen.
  useEffect(() => sheet.current?.scrollToTop(), [s.area?.id, s.selection, sheet]);

  const locate = async () => {
    const perm = await Location.requestForegroundPermissionsAsync();
    if (perm.status !== "granted") return;
    const p = await Location.getCurrentPositionAsync({ accuracy: Location.Accuracy.High });
    const pos = [p.coords.longitude, p.coords.latitude];
    a.setUserPos(pos);
    a.flyTo(pos, 14.5);
  };

  const sel = s.selection;
  const selectedKey = s.area && sel ? `${s.area.id}|${sel.kind === "run" ? sel.group : sel.id}` : null;
  const view = !s.area ? "welcome" : sel?.kind === "run" ? "run" : sel?.kind === "lift" ? "lift" : "area";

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
        onPick={onPick}
      />
      <SearchBar />
      <View style={[styles.controls, shadow, { top: insets.top + 70 }]}>
        <Pressable style={styles.ctrl} onPress={locate} accessibilityLabel="Toon mijn locatie" testID="btn-locate">
          <IconLocate />
        </Pressable>
      </View>
      <Sheet
        ref={sheet}
        peekHeight={view === "welcome" ? 150 : 130}
        onSnap={a.sheetChanged}
        head={view === "welcome" ? <WelcomeHead /> : view === "run" ? <RunHead /> : view === "lift" ? <LiftHead /> : <AreaHead />}
      >
        {view === "welcome" ? <WelcomeBody /> : view === "run" ? <RunBody /> : view === "lift" ? <LiftBody /> : <AreaBody />}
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
  const pending = useRef<string | null>(null);
  const handle = useCallback(
    (url: string | null | undefined) => {
      if (!url) return;
      if (!s.index) {
        pending.current = url;
        return;
      }
      const m = /gebied\/([0-9a-f]+)(?:\/(piste|lift)\/(.+))?/.exec(url);
      const area = m && s.index.byId.get(m[1]);
      if (!area) return;
      if (s.area?.id !== area.id) a.openArea(area);
      if (m[2]) pendingSelect.current = { kind: m[2] === "piste" ? "run" : "lift", key: decodeURIComponent(m[3]) };
    },
    [s.index, s.area, a],
  );
  const pendingSelect = useRef<{ kind: "run" | "lift"; key: string } | null>(null);
  useEffect(() => {
    Linking.getInitialURL().then(handle);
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
    if (p.kind === "run") {
      const g = s.loaded.groups.get(p.key) ?? s.loaded.runs.find((r) => r.props.ref === p.key);
      if (g) a.select({ kind: "run", group: g.key });
    } else a.select({ kind: "lift", id: p.key });
  }, [s.loaded, a]);
}

const styles = StyleSheet.create({
  controls: { position: "absolute", right: 12, borderRadius: 18, backgroundColor: C.glass, padding: 4 },
  ctrl: { width: 46, height: 46, alignItems: "center", justifyContent: "center", borderRadius: 14 },
});
