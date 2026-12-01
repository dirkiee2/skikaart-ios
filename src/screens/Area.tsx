import { useEffect, useMemo, useState } from "react";
import { Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import Animated, { useAnimatedStyle, useReducedMotion, useSharedValue, withSpring } from "react-native-reanimated";
import type { RunGroup } from "../../shared/data/groups";
import { nearbyAreas } from "../../shared/data/multiArea";
import { POI_KINDS, type Poi, type PoiKind } from "../../shared/data/pois";
import { difficultyStyle } from "../../shared/difficulty";
import { liftTypeLabel } from "../../shared/lifts";
import type { LiftFeature } from "../../shared/types";
import * as fmt from "../../shared/ui/format";
import { areaPlace, composition, runKind } from "../../shared/ui/labels";
import { useApp } from "../state";
import { curve, MOTION, useTheme } from "../theme";
import { haptic } from "../ui/haptics";
import { IconClose, IconPoi, IconRoute } from "../ui/icons";
import { Button, Chip, Fine, Group, LiftBadge, Notice, PisteBadge, Row, SectionTitle, Title } from "../ui/kit";
import { SkeletonList } from "../ui/Skeleton";
import { OfflineCard } from "./Offline";
import { MixBar } from "./Welcome";
import { WhereButton } from "./Where";

export function CloseButton({ onPress, label }: { onPress: () => void; label: string }) {
  const { c } = useTheme();
  return (
    <Pressable
      onPress={onPress}
      accessibilityRole="button"
      accessibilityLabel={label}
      hitSlop={10}
      style={({ pressed }) => [styles.close, { backgroundColor: c.track }, pressed && { opacity: 0.72 }]}
    >
      <IconClose size={15} color={c.ink2} />
    </Pressable>
  );
}

export function AreaHead() {
  const { s, a } = useApp();
  const area = s.area!;
  const range = area.top && area.bot ? ` · ${fmt.count(area.bot)}–${fmt.meters(area.top)}` : "";
  return (
    <View style={styles.headRow}>
      <Title sub={`${fmt.km(area.km)} piste · ${area.lifts} liften${range}`}>{area.n}</Title>
      <CloseButton onPress={a.closeArea} label="Terug naar alle skigebieden" />
    </View>
  );
}

export function RunRow({ g, last, onPress }: { g: RunGroup; last?: boolean; onPress: () => void }) {
  const { s } = useApp();
  const rc = s.area!.rc;
  const p = g.props;
  return (
    <Row
      left={<PisteBadge difficulty={p.difficulty} rc={rc} label={p.ref} />}
      title={p.name || (p.ref ? `Piste ${p.ref}` : runKind(p, rc))}
      sub={`${runKind(p, rc)}${g.length ? ` · ${fmt.distance(g.length)}` : ""}`}
      chevron
      last={last}
      onPress={onPress}
    />
  );
}

export function LiftRow({ l, last, onPress }: { l: LiftFeature; last?: boolean; onPress: () => void }) {
  const p = l.properties;
  return (
    <Row
      left={<LiftBadge />}
      title={p.label || liftTypeLabel(p.liftType)}
      sub={liftTypeLabel(p.liftType, p.occupancy)}
      chevron
      last={last}
      onPress={onPress}
    />
  );
}

type TabKey = "runs" | "lifts" | "places";
const TAB_KEYS: readonly TabKey[] = ["runs", "lifts", "places"];

function SegmentedTabs({
  tab,
  onChange,
  runsCount,
  liftsCount,
}: {
  tab: TabKey;
  onChange: (t: TabKey) => void;
  runsCount?: number;
  liftsCount?: number;
}) {
  const { c, isDark } = useTheme();
  const reduced = useReducedMotion();
  const [innerW, setInnerW] = useState(0);
  const segW = innerW / TAB_KEYS.length;
  const idx = TAB_KEYS.indexOf(tab);
  const x = useSharedValue(0);

  useEffect(() => {
    if (!segW) return;
    const target = idx * segW;
    x.value = reduced ? target : withSpring(target, MOTION.snappy);
  }, [idx, segW, reduced, x]);

  const pillStyle = useAnimatedStyle(() => ({
    transform: [{ translateX: x.value }],
  }));

  return (
    <View
      style={[curve, styles.tabs, { backgroundColor: c.track }]}
      onLayout={(e) => {
        const w = Math.max(0, e.nativeEvent.layout.width - 6);
        if (Math.abs(w - innerW) > 1) {
          setInnerW(w);
          x.value = idx * (w / TAB_KEYS.length);
        }
      }}
    >
      {segW > 0 ? (
        <Animated.View
          pointerEvents="none"
          style={[
            curve,
            styles.tabPill,
            { width: segW, backgroundColor: c.segActive },
            !isDark && styles.tabPillShadow,
            pillStyle,
          ]}
        />
      ) : null}
      {TAB_KEYS.map((t) => {
        const active = tab === t;
        const label =
          t === "runs"
            ? `Pistes${runsCount !== undefined ? ` ${runsCount}` : ""}`
            : t === "lifts"
              ? `Liften${liftsCount !== undefined ? ` ${liftsCount}` : ""}`
              : "Plekken";
        return (
          <Pressable
            key={t}
            onPress={() => {
              if (t !== tab) {
                haptic.selection();
                onChange(t);
              }
            }}
            accessibilityRole="tab"
            accessibilityState={{ selected: active }}
            style={styles.tab}
            testID={`tab-${t}`}
          >
            <Text style={[styles.tabText, { color: active ? c.ink : c.ink3 }]} numberOfLines={1}>
              {label}
            </Text>
          </Pressable>
        );
      })}
    </View>
  );
}

export function AreaBody() {
  const { s, a } = useApp();
  const { c } = useTheme();
  const area = s.area!;
  const [tab, setTab] = useState<TabKey>("runs");
  const color = s.colorFilter;
  const setColor = a.setColorFilter;
  const comp = composition(area);
  const near = useMemo(() => (s.index ? nearbyAreas(s.index.areas, area, 6) : []), [s.index, area]);

  const runs = useMemo(() => {
    const list = s.loaded?.runs ?? [];
    return color ? list.filter((g) => difficultyStyle(g.props.difficulty, area.rc).color === color) : list;
  }, [s.loaded, color, area.rc]);

  return (
    <View>
      <View style={{ flexDirection: "row", gap: 8, marginBottom: 14 }}>
        <Button label="Route" icon={<IconRoute />} onPress={() => a.openRoute()} disabled={!s.loaded} style={{ flex: 1 }} testID="route-open" />
        <WhereButton />
      </View>
      {s.loaded ? <OfflineCard /> : null}
      <MixBar area={area} height={8} />
      <View style={styles.legend}>
        {comp.map((item) => (
          <View key={item.key} style={styles.legendItem}>
            <View style={[styles.legendDot, { backgroundColor: item.color, borderColor: c.badgeRing }]} />
            <Text style={[styles.legendText, { color: c.ink2 }]}>
              {item.label} {fmt.km(item.km)}
            </Text>
          </View>
        ))}
      </View>
      <Text style={[styles.place, { color: c.ink3 }]}>{areaPlace(area)}</Text>

      {near.length ? (
        <>
          <SectionTitle>Ook in de buurt</SectionTitle>
          <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ gap: 8 }}>
            {near.map((n) => (
              <Chip key={n.id} label={n.n} onPress={() => a.openArea(n)} />
            ))}
          </ScrollView>
        </>
      ) : null}

      <SegmentedTabs tab={tab} onChange={setTab} runsCount={s.loaded?.runs.length} liftsCount={s.loaded?.lifts.length} />

      {s.loading ? (
        <View style={{ marginTop: 12 }}>
          <SkeletonList rows={5} />
        </View>
      ) : null}
      {s.areaError ? <Notice>{s.areaError}</Notice> : null}

      {s.loaded && tab === "runs" ? (
        <>
          <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ gap: 8, paddingVertical: 10 }}>
            <Chip
              label="Alle"
              active={!color}
              onPress={() => {
                if (color !== null) haptic.selection();
                setColor(null);
              }}
            />
            {comp.map((item) => (
              <Chip
                key={item.key}
                label={item.label}
                color={item.color}
                active={color === item.key}
                onPress={() => {
                  haptic.selection();
                  setColor(color === item.key ? null : item.key);
                }}
              />
            ))}
          </ScrollView>
          {runs.length ? (
            <Group>
              {runs.map((g, i) => (
                <RunRow key={g.key} g={g} last={i === runs.length - 1} onPress={() => a.select({ kind: "run", group: g.key })} />
              ))}
            </Group>
          ) : (
            <Notice>Geen pistes met deze kleur.</Notice>
          )}
        </>
      ) : null}
      {s.loaded && tab === "lifts" ? (
        s.loaded.lifts.length ? (
          <Group style={{ marginTop: 12 }}>
            {s.loaded.lifts.map((l, i) => (
              <LiftRow key={l.properties.id} l={l} last={i === s.loaded!.lifts.length - 1} onPress={() => a.select({ kind: "lift", id: l.properties.id })} />
            ))}
          </Group>
        ) : (
          <Notice>Geen liften in dit gebied.</Notice>
        )
      ) : null}
      {s.loaded && tab === "places" ? <PlacesList /> : null}
      {s.loaded?.fromCache ? <Fine>Geen verbinding: dit zijn de bewaarde gegevens op je toestel.</Fine> : null}
      <Fine>Pistes en liften © OpenStreetMap-bijdragers via OpenSkiMap.org.</Fine>
    </View>
  );
}

const PLACE_ORDER: PoiKind[] = ["hut", "restaurant", "cafe", "bar", "viewpoint", "peak", "toilets", "medical", "shop", "station", "bus", "parking", "lodging", "atm", "info", "shelter"];

export function PoiRow({ p, last, onPress }: { p: Poi; last?: boolean; onPress: () => void }) {
  const where = p.near ? `bij ${p.near}` : p.onSlope ? "op de berg" : "";
  return (
    <Row
      left={<PoiDot kind={p.kind} />}
      title={p.name}
      sub={[POI_KINDS[p.kind].label, where].filter(Boolean).join(" · ")}
      chevron
      last={last}
      onPress={onPress}
    />
  );
}

function poiTint(kind: PoiKind): string {
  if (kind === "restaurant" || kind === "hut" || kind === "cafe" || kind === "bar") return "#b5541d";
  if (kind === "viewpoint" || kind === "peak") return "#2c4a70";
  if (kind === "medical") return "#d8283a";
  if (kind === "station" || kind === "bus" || kind === "parking") return "#1a66d1";
  return "#526478";
}

function PoiDot({ kind }: { kind: PoiKind }) {
  const { c } = useTheme();
  return (
    <View style={[styles.poiDot, { backgroundColor: poiTint(kind), borderColor: c.badgeRing }]}>
      <IconPoi kind={kind} size={15} color="#fff" />
    </View>
  );
}

function PlacesList() {
  const { s, a } = useApp();
  const [kind, setKind] = useState<"food" | "view" | "all">("food");
  const pl = s.places;
  if (!pl || pl.status === "loading") {
    return (
      <View style={{ marginTop: 12 }}>
        <SkeletonList rows={5} />
      </View>
    );
  }
  if (pl.status === "error") return <Notice>Plekken laden lukt nu niet. Met internet werkt het wel; daarna ook offline.</Notice>;
  const sets = { food: ["restaurant", "hut", "cafe", "bar"], view: ["viewpoint", "peak"], all: PLACE_ORDER };
  const list = pl.list
    .filter((p) => (sets[kind] as string[]).includes(p.kind))
    .sort((x, y) => Number(!!y.onSlope) - Number(!!x.onSlope) || PLACE_ORDER.indexOf(x.kind) - PLACE_ORDER.indexOf(y.kind) || x.name.localeCompare(y.name))
    .slice(0, 80);

  const pick = (next: "food" | "view" | "all") => {
    if (next !== kind) {
      haptic.selection();
      setKind(next);
    }
  };

  return (
    <View>
      <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ gap: 8, paddingVertical: 10 }}>
        <Chip label="Eten & hutten" active={kind === "food"} onPress={() => pick("food")} />
        <Chip label="Uitzicht & toppen" active={kind === "view"} onPress={() => pick("view")} />
        <Chip label="Alles" active={kind === "all"} onPress={() => pick("all")} />
      </ScrollView>
      {list.length ? (
        <Group>
          {list.map((p, i) => (
            <PoiRow key={p.id} p={p} last={i === list.length - 1} onPress={() => a.select({ kind: "poi", poi: p })} />
          ))}
        </Group>
      ) : (
        <Notice>Geen plekken van deze soort gevonden.</Notice>
      )}
    </View>
  );
}

const styles = StyleSheet.create({
  headRow: { flexDirection: "row", alignItems: "flex-start", gap: 12, justifyContent: "space-between" },
  close: { width: 40, height: 40, borderRadius: 20, alignItems: "center", justifyContent: "center" },
  legend: { flexDirection: "row", flexWrap: "wrap", gap: 12, marginTop: 8 },
  legendItem: { flexDirection: "row", alignItems: "center", gap: 5 },
  legendDot: { width: 9, height: 9, borderRadius: 4.5, borderWidth: 1 },
  legendText: { fontSize: 13, fontWeight: "600", fontVariant: ["tabular-nums"] },
  place: { marginTop: 6, fontSize: 13 },
  tabs: { flexDirection: "row", marginTop: 16, borderRadius: 12, padding: 3, position: "relative" },
  tabPill: { position: "absolute", top: 3, bottom: 3, left: 3, borderRadius: 9.5 },
  tabPillShadow: { shadowColor: "#12263c", shadowOpacity: 0.1, shadowRadius: 4, shadowOffset: { width: 0, height: 1 } },
  tab: { flex: 1, height: 38, borderRadius: 9.5, alignItems: "center", justifyContent: "center", zIndex: 1 },
  tabText: { fontSize: 15, fontWeight: "700", fontVariant: ["tabular-nums"] },
  poiDot: { width: 34, height: 34, borderRadius: 17, alignItems: "center", justifyContent: "center", borderWidth: 1.5 },
});
