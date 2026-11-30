import { useMemo, useState } from "react";
import { Pressable, ScrollView, StyleSheet, Text, View } from "react-native";
import { difficultyStyle, type PisteColor } from "../../shared/difficulty";
import type { RunGroup } from "../../shared/data/groups";
import { nearbyAreas } from "../../shared/data/multiArea";
import { liftTypeLabel } from "../../shared/lifts";
import { areaPlace, composition, runKind } from "../../shared/ui/labels";
import * as fmt from "../../shared/ui/format";
import type { LiftFeature } from "../../shared/types";
import { useApp } from "../state";
import { C } from "../theme";
import { IconClose } from "../ui/icons";
import { Chip, Fine, LiftBadge, Notice, PisteBadge, Row, SectionTitle, Title } from "../ui/kit";
import { MixBar } from "./Welcome";

export function CloseButton({ onPress, label }: { onPress: () => void; label: string }) {
  return (
    <Pressable onPress={onPress} accessibilityLabel={label} hitSlop={10} style={styles.close}>
      <IconClose />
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

export function RunRow({ g, onPress }: { g: RunGroup; onPress: () => void }) {
  const { s } = useApp();
  const rc = s.area!.rc;
  const p = g.props;
  return (
    <Row
      left={<PisteBadge difficulty={p.difficulty} rc={rc} label={p.ref} />}
      title={p.name || (p.ref ? `Piste ${p.ref}` : runKind(p, rc))}
      sub={`${runKind(p, rc)}${g.length ? ` · ${fmt.distance(g.length)}` : ""}`}
      onPress={onPress}
    />
  );
}

export function LiftRow({ l, onPress }: { l: LiftFeature; onPress: () => void }) {
  const p = l.properties;
  return <Row left={<LiftBadge />} title={p.label || liftTypeLabel(p.liftType)} sub={liftTypeLabel(p.liftType, p.occupancy)} onPress={onPress} />;
}

export function AreaBody() {
  const { s, a } = useApp();
  const area = s.area!;
  const [tab, setTab] = useState<"runs" | "lifts">("runs");
  const [color, setColor] = useState<PisteColor | null>(null);
  const comp = composition(area);
  const near = useMemo(() => (s.index ? nearbyAreas(s.index.areas, area, 6) : []), [s.index, area]);

  const runs = useMemo(() => {
    const list = s.loaded?.runs ?? [];
    return color ? list.filter((g) => difficultyStyle(g.props.difficulty, area.rc).color === color) : list;
  }, [s.loaded, color, area.rc]);

  return (
    <View>
      <MixBar area={area} height={8} />
      <View style={styles.legend}>
        {comp.map((c) => (
          <Text key={c.key} style={styles.legendText}>
            <Text style={{ color: c.color }}>● </Text>
            {c.label} {fmt.km(c.km)}
          </Text>
        ))}
      </View>
      <Text style={styles.place}>{areaPlace(area)}</Text>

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

      <View style={styles.tabs}>
        {(["runs", "lifts"] as const).map((t) => (
          <Pressable key={t} onPress={() => setTab(t)} style={[styles.tab, tab === t && styles.tabActive]} testID={`tab-${t}`}>
            <Text style={[styles.tabText, tab === t && { color: C.ink }]}>
              {t === "runs" ? `Pistes${s.loaded ? ` (${s.loaded.runs.length})` : ""}` : `Liften${s.loaded ? ` (${s.loaded.lifts.length})` : ""}`}
            </Text>
          </Pressable>
        ))}
      </View>

      {s.loading ? <Notice busy>Pistes en liften laden…</Notice> : null}
      {s.areaError ? <Notice>{s.areaError}</Notice> : null}

      {s.loaded && tab === "runs" ? (
        <>
          <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ gap: 8, paddingVertical: 8 }}>
            <Chip label="Alle" active={!color} onPress={() => setColor(null)} />
            {comp.map((c) => (
              <Chip key={c.key} label={c.label} color={c.color} active={color === c.key} onPress={() => setColor(color === c.key ? null : c.key)} />
            ))}
          </ScrollView>
          {runs.map((g) => (
            <RunRow key={g.key} g={g} onPress={() => a.select({ kind: "run", group: g.key })} />
          ))}
          {!runs.length ? <Notice>Geen pistes met deze kleur.</Notice> : null}
        </>
      ) : null}
      {s.loaded && tab === "lifts"
        ? s.loaded.lifts.map((l) => <LiftRow key={l.properties.id} l={l} onPress={() => a.select({ kind: "lift", id: l.properties.id })} />)
        : null}
      {s.loaded?.fromCache ? <Fine>Geen verbinding: dit zijn de bewaarde gegevens op je toestel.</Fine> : null}
      <Fine>Pistes en liften © OpenStreetMap-bijdragers via OpenSkiMap.org.</Fine>
    </View>
  );
}

const styles = StyleSheet.create({
  headRow: { flexDirection: "row", alignItems: "flex-start", gap: 12, justifyContent: "space-between" },
  close: { width: 36, height: 36, borderRadius: 18, backgroundColor: C.track, alignItems: "center", justifyContent: "center" },
  legend: { flexDirection: "row", flexWrap: "wrap", gap: 12, marginTop: 8 },
  legendText: { fontSize: 13, color: C.ink2, fontWeight: "600" },
  place: { marginTop: 6, fontSize: 13, color: C.ink3 },
  tabs: { flexDirection: "row", marginTop: 16, backgroundColor: C.track, borderRadius: 12, padding: 3 },
  tab: { flex: 1, height: 38, borderRadius: 10, alignItems: "center", justifyContent: "center" },
  tabActive: { backgroundColor: C.paper, shadowColor: "#12263c", shadowOpacity: 0.1, shadowRadius: 3, shadowOffset: { width: 0, height: 1 } },
  tabText: { fontSize: 15, fontWeight: "700", color: C.ink3 },
});
