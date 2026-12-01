import { useEffect, useMemo, useRef, type ComponentRef } from "react";
import { Keyboard, Pressable, StyleSheet, Text, TextInput, View } from "react-native";
import { filterLifts, filterRuns } from "../../shared/data/groups";
import { nearbyAreas } from "../../shared/data/multiArea";
import { searchPois } from "../../shared/data/pois";
import { searchAreas } from "../../shared/data/skiAreas";
import { areaPlace } from "../../shared/ui/labels";
import { useFamily } from "../family/FamilyProvider";
import { LiftRow, PoiRow, RunRow } from "../screens/Area";
import { AreaRow } from "../screens/Welcome";
import { useApp } from "../state";
import { curve, R, useTheme } from "../theme";
import { IconClear, IconSearch } from "./icons";
import { Fine, Group, SectionTitle } from "./kit";

/** Ronde zoekknop naast Sluiten voor detail-, route-, familie- en skidagkoppen (≥ 44×44 pt doel). */
export function SearchButton({ label = "Zoeken" }: { label?: string }) {
  const { a } = useApp();
  const { c } = useTheme();
  return (
    <Pressable
      onPress={a.openSearch}
      accessibilityRole="button"
      accessibilityLabel={label}
      hitSlop={10}
      testID="btn-search"
      style={({ pressed }) => [styles.iconBtn, { backgroundColor: c.track }, pressed && { opacity: 0.72 }]}
    >
      <IconSearch size={17} color={c.ink2} />
    </Pressable>
  );
}

/**
 * Zoekbalk in de kop van het onderpaneel (Apple Kaarten-stijl):
 * - Op Welkom & Gebied altijd direct tikbaar in de paneelkop.
 * - In actieve zoekmodus schuift het paneel naar volledig scherm met "Annuleer" ernaast.
 */
export function SheetSearchBar({
  query,
  onChangeQuery,
  autoFocus = false,
}: {
  query: string;
  onChangeQuery: (q: string) => void;
  autoFocus?: boolean;
}) {
  const { s, a } = useApp();
  const { c } = useTheme();
  const inputRef = useRef<ComponentRef<typeof TextInput>>(null);
  const inArea = !!s.area && !!s.loaded;

  useEffect(() => {
    if (s.searchOpen && autoFocus) {
      const id = setTimeout(() => inputRef.current?.focus(), 40);
      return () => clearTimeout(id);
    }
  }, [s.searchOpen, autoFocus]);

  const cancel = () => {
    onChangeQuery("");
    inputRef.current?.blur();
    Keyboard.dismiss();
    a.cancelSearch();
  };

  return (
    <View style={styles.barRow}>
      <View style={[curve, styles.bar, { backgroundColor: c.surface, borderColor: s.searchOpen ? c.focus : c.line }]}>
        <IconSearch size={17} color={c.ink3} />
        <TextInput
          ref={inputRef}
          testID="search"
          value={query}
          onChangeText={onChangeQuery}
          onFocus={() => {
            if (!s.searchOpen) a.openSearch();
          }}
          placeholder={inArea ? "Zoek piste, lift, hut of gebied" : "Zoek skigebied of dorp"}
          placeholderTextColor={c.ink3}
          style={[styles.input, { color: c.ink }]}
          autoCorrect={false}
          autoCapitalize="none"
          returnKeyType="search"
          clearButtonMode="never"
        />
        {query.length > 0 ? (
          <Pressable
            onPress={() => onChangeQuery("")}
            hitSlop={8}
            style={styles.clearBtn}
            accessibilityRole="button"
            accessibilityLabel="Zoektekst wissen"
          >
            <IconClear size={19} color={c.ink3} />
          </Pressable>
        ) : null}
      </View>
      {s.searchOpen ? (
        <Pressable
          onPress={cancel}
          hitSlop={6}
          accessibilityRole="button"
          accessibilityLabel="Zoeken annuleren"
          testID="search-cancel"
          style={({ pressed }) => [styles.cancelBtn, pressed && { opacity: 0.6 }]}
        >
          <Text style={[styles.cancelText, { color: c.focus }]}>Annuleer</Text>
        </Pressable>
      ) : null}
    </View>
  );
}

/** Zoekresultaten in de enige verticale ScrollView van Sheet (één tik selecteert boven het toetsenbord). */
export function SearchResultsBody({ query, onClear }: { query: string; onClear: () => void }) {
  const { s, a } = useApp();
  const fam = useFamily();
  const { c } = useTheme();
  const inArea = !!s.area && !!s.loaded;
  const trimmed = query.trim();

  const results = useMemo(() => {
    if (!trimmed || !s.index) return null;
    return {
      runs: inArea ? filterRuns(s.loaded!.runs, trimmed, s.area!.rc).slice(0, 10) : [],
      lifts: inArea ? filterLifts(s.loaded!.lifts, trimmed).slice(0, 8) : [],
      places: inArea && s.places?.status === "ready" ? searchPois(s.places.list, trimmed, 10, (s.userPos as [number, number] | null) ?? null) : [],
      areas: searchAreas(s.index.searchable, trimmed, inArea ? 6 : 20),
    };
  }, [trimmed, s.index, s.loaded, s.area, s.places, s.userPos, inArea]);

  const suggestions = useMemo(() => {
    if (trimmed || !s.index) return [];
    if (s.area) return nearbyAreas(s.index.areas, s.area, 6);
    return [...s.index.areas].sort((x, y) => y.km - x.km).slice(0, 8);
  }, [trimmed, s.index, s.area]);

  const finish = (apply: () => void) => {
    onClear();
    Keyboard.dismiss();
    a.completeSearch();
    if (fam.open) fam.setOpen(false);
    if (s.trackOpen) a.setTrackOpen(false);
    if (s.route) a.closeRoute();
    apply();
    a.snapSheet("half");
  };

  if (!trimmed) {
    return (
      <View>
        <Fine>
          {inArea
            ? `Zoek een pistenummer, liftnaam of hut in ${s.area!.n}, of een ander skigebied.`
            : "Typ de naam van een skigebied of dorp."}
        </Fine>
        {suggestions.length ? (
          <>
            <SectionTitle>{s.area ? "Skigebieden in de buurt" : "Populaire skigebieden"}</SectionTitle>
            <Group>
              {suggestions.map((area, i) => (
                <AreaRow
                  key={area.id}
                  area={area}
                  sub={areaPlace(area)}
                  last={i === suggestions.length - 1}
                  onPress={() => finish(() => a.openArea(area))}
                />
              ))}
            </Group>
          </>
        ) : null}
      </View>
    );
  }

  const nothing = results && !results.runs.length && !results.lifts.length && !results.places.length && !results.areas.length;

  return (
    <View>
      {nothing ? <Text style={[styles.empty, { color: c.ink2 }]}>Niets gevonden voor “{trimmed}”.</Text> : null}
      {results?.runs.length ? (
        <>
          <SectionTitle>Pistes</SectionTitle>
          <Group>
            {results.runs.map((g, i) => (
              <RunRow
                key={g.key}
                g={g}
                last={i === results.runs.length - 1}
                onPress={() => finish(() => a.select({ kind: "run", group: g.key }))}
              />
            ))}
          </Group>
        </>
      ) : null}
      {results?.lifts.length ? (
        <>
          <SectionTitle>Liften</SectionTitle>
          <Group>
            {results.lifts.map((l, i) => (
              <LiftRow
                key={l.properties.id}
                l={l}
                last={i === results.lifts.length - 1}
                onPress={() => finish(() => a.select({ kind: "lift", id: l.properties.id }))}
              />
            ))}
          </Group>
        </>
      ) : null}
      {results?.places.length ? (
        <>
          <SectionTitle>Plekken</SectionTitle>
          <Group>
            {results.places.map((p, i) => (
              <PoiRow
                key={p.id}
                p={p}
                last={i === results.places.length - 1}
                onPress={() => finish(() => a.select({ kind: "poi", poi: p }))}
              />
            ))}
          </Group>
        </>
      ) : null}
      {results?.areas.length ? (
        <>
          <SectionTitle>{inArea ? "Andere skigebieden" : "Skigebieden"}</SectionTitle>
          <Group>
            {results.areas.map((area, i) => (
              <AreaRow
                key={area.id}
                area={area}
                sub={areaPlace(area)}
                last={i === results.areas.length - 1}
                onPress={() => finish(() => a.openArea(area))}
              />
            ))}
          </Group>
        </>
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({
  iconBtn: { width: 40, height: 40, borderRadius: 20, alignItems: "center", justifyContent: "center" },
  barRow: { flexDirection: "row", alignItems: "center", gap: 8 },
  bar: {
    flex: 1,
    flexDirection: "row",
    alignItems: "center",
    gap: 8,
    height: 44,
    borderRadius: R.pill,
    borderWidth: StyleSheet.hairlineWidth,
    paddingLeft: 14,
    paddingRight: 4,
  },
  input: { flex: 1, fontSize: 16, height: 44 },
  clearBtn: { width: 38, height: 38, alignItems: "center", justifyContent: "center" },
  cancelBtn: { minHeight: 44, justifyContent: "center", paddingHorizontal: 4 },
  cancelText: { fontSize: 16, fontWeight: "600" },
  empty: { paddingVertical: 18, paddingHorizontal: 4, fontSize: 15 },
});
