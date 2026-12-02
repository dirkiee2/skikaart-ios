import { useMemo, useState } from "react";
import { Keyboard, Pressable, ScrollView, StyleSheet, Text, TextInput, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { filterLifts, filterRuns } from "../../shared/data/groups";
import { searchPois } from "../../shared/data/pois";
import { searchAreas } from "../../shared/data/skiAreas";
import { areaPlace } from "../../shared/ui/labels";
import { LiftRow, PoiRow, RunRow } from "../screens/Area";
import { AreaRow } from "../screens/Welcome";
import { useApp } from "../state";
import { curve, R, useTheme } from "../theme";
import { GlassSurface } from "./Glass";
import { IconClear, IconSearch } from "./icons";
import { Group, SectionTitle } from "./kit";

/** Eén zoekbalk bovenin: skigebieden, en binnen een gebied ook pistes (op nummer of naam) en liften. */
export function SearchBar() {
  const { s, a } = useApp();
  const { c, shadow } = useTheme();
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
      <View style={shadow}>
        <GlassSurface interactive style={styles.bar}>
          <IconSearch size={18} color={c.ink3} />
          <TextInput
            testID="search"
            value={q}
            onChangeText={setQ}
            onFocus={() => setFocus(true)}
            placeholder={inArea ? "Zoek piste, lift, hut of gebied" : "Zoek skigebied of dorp"}
            placeholderTextColor={c.ink3}
            style={[styles.input, { color: c.ink }]}
            autoCorrect={false}
            autoCapitalize="none"
            returnKeyType="search"
            clearButtonMode="never"
          />
          {q || focus ? (
            <Pressable
              onPress={done}
              hitSlop={8}
              style={styles.clearBtn}
              accessibilityRole="button"
              accessibilityLabel="Zoeken sluiten"
            >
              <IconClear size={20} color={c.ink3} />
            </Pressable>
          ) : null}
        </GlassSurface>
      </View>
      {open ? (
        <View style={[curve, styles.results, shadow, { backgroundColor: c.sheet, borderColor: c.line }]}>
          <ScrollView keyboardShouldPersistTaps="handled" keyboardDismissMode="on-drag" contentContainerStyle={{ paddingHorizontal: 14, paddingBottom: 14 }}>
            {nothing ? <Text style={[styles.empty, { color: c.ink2 }]}>Niets gevonden voor “{q.trim()}”.</Text> : null}
            {results.runs.length ? (
              <>
                <SectionTitle>Pistes</SectionTitle>
                <Group>
                  {results.runs.map((g, i) => (
                    <RunRow
                      key={g.key}
                      g={g}
                      last={i === results.runs.length - 1}
                      onPress={() => {
                        done();
                        a.select({ kind: "run", group: g.key });
                      }}
                    />
                  ))}
                </Group>
              </>
            ) : null}
            {results.lifts.length ? (
              <>
                <SectionTitle>Liften</SectionTitle>
                <Group>
                  {results.lifts.map((l, i) => (
                    <LiftRow
                      key={l.properties.id}
                      l={l}
                      last={i === results.lifts.length - 1}
                      onPress={() => {
                        done();
                        a.select({ kind: "lift", id: l.properties.id });
                      }}
                    />
                  ))}
                </Group>
              </>
            ) : null}
            {results.places.length ? (
              <>
                <SectionTitle>Plekken</SectionTitle>
                <Group>
                  {results.places.map((p, i) => (
                    <PoiRow
                      key={p.id}
                      p={p}
                      last={i === results.places.length - 1}
                      onPress={() => {
                        done();
                        a.select({ kind: "poi", poi: p });
                      }}
                    />
                  ))}
                </Group>
              </>
            ) : null}
            {results.areas.length ? (
              <>
                <SectionTitle>{inArea ? "Andere skigebieden" : "Skigebieden"}</SectionTitle>
                <Group>
                  {results.areas.map((area, i) => (
                    <AreaRow
                      key={area.id}
                      area={area}
                      sub={areaPlace(area)}
                      last={i === results.areas.length - 1}
                      onPress={() => {
                        done();
                        a.openArea(area);
                      }}
                    />
                  ))}
                </Group>
              </>
            ) : null}
          </ScrollView>
        </View>
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({
  wrap: { position: "absolute", left: 12, right: 12, zIndex: 20 },
  bar: { flexDirection: "row", alignItems: "center", gap: 10, height: 50, borderRadius: R.pill, paddingLeft: 16, paddingRight: 6 },
  input: { flex: 1, fontSize: 17, height: 50 },
  clearBtn: { width: 40, height: 40, alignItems: "center", justifyContent: "center" },
  results: { marginTop: 8, maxHeight: 420, borderRadius: R.card, borderWidth: StyleSheet.hairlineWidth, overflow: "hidden" },
  empty: { paddingVertical: 16, paddingHorizontal: 4, fontSize: 15 },
});
