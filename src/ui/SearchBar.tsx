import { useMemo, useState } from "react";
import { Keyboard, Pressable, ScrollView, StyleSheet, Text, TextInput, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { filterLifts, filterRuns } from "../../shared/data/groups";
import { searchAreas } from "../../shared/data/skiAreas";
import { areaPlace } from "../../shared/ui/labels";
import { useApp } from "../state";
import { C, shadow } from "../theme";
import { LiftRow, PoiRow, RunRow } from "../screens/Area";
import { searchPois } from "../../shared/data/pois";
import { AreaRow } from "../screens/Welcome";
import { IconClose, IconSearch } from "./icons";
import { SectionTitle } from "./kit";

/** Eén zoekbalk bovenin: skigebieden, en binnen een gebied ook pistes (op nummer of naam) en liften. */
export function SearchBar() {
  const { s, a } = useApp();
  const insets = useSafeAreaInsets();
  const [q, setQ] = useState("");
  const [focus, setFocus] = useState(false);
  const inArea = !!s.area && !!s.loaded;

  const results = useMemo(() => {
    const query = q.trim();
    if (!query || !s.index) return null;
    return {
      runs: inArea ? filterRuns(s.loaded!.runs, query, s.area!.rc).slice(0, 8) : [],
      lifts: inArea ? filterLifts(s.loaded!.lifts, query).slice(0, 6) : [],
      places: inArea && s.places?.status === "ready" ? searchPois(s.places.list, query, 8, (s.userPos as [number, number] | null) ?? null) : [],
      areas: searchAreas(s.index.searchable, query, inArea ? 5 : 20),
    };
  }, [q, s.index, s.loaded, s.area, s.places, s.userPos, inArea]);

  const done = () => {
    setQ("");
    setFocus(false);
    Keyboard.dismiss();
  };

  const open = focus && results;
  const nothing = results && !results.runs.length && !results.lifts.length && !results.places.length && !results.areas.length;

  return (
    <View style={[styles.wrap, { top: insets.top + 8 }]} pointerEvents="box-none">
      <View style={[styles.bar, shadow]}>
        <IconSearch />
        <TextInput
          testID="search"
          value={q}
          onChangeText={setQ}
          onFocus={() => setFocus(true)}
          placeholder={inArea ? "Zoek piste, lift, hut of gebied" : "Zoek skigebied of dorp"}
          placeholderTextColor={C.ink3}
          style={styles.input}
          autoCorrect={false}
          autoCapitalize="none"
          returnKeyType="search"
          clearButtonMode="never"
        />
        {q || focus ? (
          <Pressable onPress={done} hitSlop={10} accessibilityLabel="Zoeken sluiten">
            <IconClose size={16} color={C.ink3} />
          </Pressable>
        ) : null}
      </View>
      {open ? (
        <View style={[styles.results, shadow]}>
          <ScrollView keyboardShouldPersistTaps="handled" contentContainerStyle={{ paddingHorizontal: 14, paddingBottom: 10 }}>
            {nothing ? <Text style={styles.empty}>Niets gevonden voor “{q.trim()}”.</Text> : null}
            {results.runs.length ? <SectionTitle>Pistes</SectionTitle> : null}
            {results.runs.map((g) => (
              <RunRow
                key={g.key}
                g={g}
                onPress={() => {
                  done();
                  a.select({ kind: "run", group: g.key });
                }}
              />
            ))}
            {results.lifts.length ? <SectionTitle>Liften</SectionTitle> : null}
            {results.lifts.map((l) => (
              <LiftRow
                key={l.properties.id}
                l={l}
                onPress={() => {
                  done();
                  a.select({ kind: "lift", id: l.properties.id });
                }}
              />
            ))}
            {results.places.length ? <SectionTitle>Plekken</SectionTitle> : null}
            {results.places.map((p) => (
              <PoiRow
                key={p.id}
                p={p}
                onPress={() => {
                  done();
                  a.select({ kind: "poi", poi: p });
                }}
              />
            ))}
            {results.areas.length ? <SectionTitle>{inArea ? "Andere skigebieden" : "Skigebieden"}</SectionTitle> : null}
            {results.areas.map((area) => (
              <AreaRow
                key={area.id}
                area={area}
                sub={areaPlace(area)}
                onPress={() => {
                  done();
                  a.openArea(area);
                }}
              />
            ))}
          </ScrollView>
        </View>
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({
  wrap: { position: "absolute", left: 12, right: 12, zIndex: 20 },
  bar: { flexDirection: "row", alignItems: "center", gap: 10, height: 50, borderRadius: 25, paddingHorizontal: 16, backgroundColor: C.glass },
  input: { flex: 1, fontSize: 17, color: C.ink, height: 50 },
  results: { marginTop: 8, maxHeight: 420, borderRadius: 18, backgroundColor: C.paper, overflow: "hidden" },
  empty: { paddingVertical: 16, fontSize: 15, color: C.ink2 },
});
