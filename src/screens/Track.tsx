import { useCallback, useEffect, useMemo, useState } from "react";
import { Alert, AppState, StyleSheet, Text, View } from "react-native";
import Animated, { useAnimatedStyle, useReducedMotion, useSharedValue, withRepeat, withTiming } from "react-native-reanimated";
import { densify } from "../../shared/data/elevation";
import type { AreaData, RunConvention } from "../../shared/types";
import * as fmt from "../../shared/ui/format";
import { runKind } from "../../shared/ui/labels";
import { useApp } from "../state";
import { useTheme } from "../theme";
import { isTracking, listDays, onNewPoints, readDay, startTracking, stopTracking, today } from "../tracking/recorder";
import { analyzeDay, duration, kmh, type DayStats, type Segment, type TrackPoint } from "../tracking/stats";
import { haptic } from "../ui/haptics";
import { Button, Card, Fine, Group, Metric, Notice, Row, SectionTitle, Title } from "../ui/kit";
import { SearchButton } from "../ui/SearchBar";
import { CloseButton } from "./Area";

/** Welke piste bij een afdaling hoort: de piste waar de meeste punten dichtbij (40 m) liggen. */
function pisteNames(stats: DayStats, data: AreaData | null, rc: RunConvention): Map<Segment, string> {
  const out = new Map<Segment, string>();
  if (!data) return out;
  const CELL = 0.002;
  const grid = new Map<string, { lon: number; lat: number; label: string }[]>();
  for (const f of data.runs.features) {
    if (f.geometry.type !== "LineString" || !(f.properties.name || f.properties.ref)) continue;
    const label = `${runKind(f.properties, rc).replace(/ piste$/, "")} ${f.properties.label}`;
    for (const p of densify(f.geometry.coordinates, 25).points) {
      const k = `${Math.floor(p[0] / CELL)},${Math.floor(p[1] / CELL)}`;
      (grid.get(k) ?? grid.set(k, []).get(k)!).push({ lon: p[0], lat: p[1], label });
    }
  }
  for (const seg of stats.runs) {
    const votes = new Map<string, number>();
    for (let i = seg.from; i <= seg.to; i += 2) {
      const [, lon, lat] = stats.points[i];
      const gx = Math.floor(lon / CELL);
      const gy = Math.floor(lat / CELL);
      let best: string | null = null;
      let bestD = 40;
      for (let dx = -1; dx <= 1; dx++)
        for (let dy = -1; dy <= 1; dy++)
          for (const q of grid.get(`${gx + dx},${gy + dy}`) ?? []) {
            const d = Math.hypot((q.lon - lon) * 111_320 * Math.cos((lat * Math.PI) / 180), (q.lat - lat) * 110_540);
            if (d < bestD) (bestD = d), (best = q.label);
          }
      if (best) votes.set(best, (votes.get(best) ?? 0) + 1);
    }
    const top = [...votes.entries()].sort((a, b) => b[1] - a[1])[0];
    if (top) out.set(seg, top[0]);
  }
  return out;
}

const time = (t: number) => new Date(t).toLocaleTimeString("nl-NL", { hour: "2-digit", minute: "2-digit" });
const dateLong = (d: string) => new Date(`${d}T12:00:00`).toLocaleDateString("nl-NL", { weekday: "long", day: "numeric", month: "long" });

/** Dagdata + live bijwerken zolang er wordt opgenomen. */
export function useDay(date: string) {
  const [points, setPoints] = useState<TrackPoint[]>([]);
  const reload = useCallback(() => readDay(date).then((d) => setPoints(d?.points ?? [])), [date]);
  useEffect(() => {
    void reload();
    const off = onNewPoints((p) => date === today() && setPoints((old) => [...old, ...p]));
    const sub = AppState.addEventListener("change", (st) => st === "active" && reload());
    return () => {
      off();
      sub.remove();
    };
  }, [date, reload]);
  return points;
}

function LiveDot() {
  const { c } = useTheme();
  const reduced = useReducedMotion();
  const pulse = useSharedValue(1);
  useEffect(() => {
    if (reduced) {
      pulse.value = 1;
      return;
    }
    pulse.value = withRepeat(withTiming(0.3, { duration: 900 }), -1, true);
  }, [reduced, pulse]);
  const anim = useAnimatedStyle(() => ({ opacity: pulse.value }));
  return <Animated.View style={[styles.liveDot, { backgroundColor: c.danger }, anim]} />;
}

export function TrackHead() {
  const { a } = useApp();
  return (
    <View style={styles.headRow}>
      <Title sub="Afdalingen, kilometers en hoogtemeters">Mijn skidag</Title>
      <View style={styles.headActions}>
        <SearchButton />
        <CloseButton onPress={() => a.setTrackOpen(false)} label="Sluiten" />
      </View>
    </View>
  );
}

export function TrackBody() {
  const { s, a, mapData } = useApp();
  const { c } = useTheme();
  const [date, setDate] = useState(today());
  const [days, setDays] = useState<string[]>([]);
  const [active, setActive] = useState(false);
  const points = useDay(date);

  useEffect(() => {
    isTracking().then(setActive);
    listDays().then(setDays);
  }, [points.length]);

  const stats = useMemo(() => analyzeDay(points), [points]);
  const names = useMemo(() => pisteNames(stats, mapData, s.area?.rc ?? "e"), [stats, mapData, s.area?.rc]);
  useEffect(() => a.setTrackLine(stats.points.map((p) => [p[1], p[2]])), [stats, a]);
  useEffect(() => () => a.setTrackLine(null), [a]);

  const toggle = async () => {
    if (active) {
      await stopTracking();
      haptic.medium();
      setActive(false);
      return;
    }
    const r = await startTracking(s.area?.id ?? null);
    if (r === "no-permission") return Alert.alert("Geen locatie", "Zet locatie aan voor de Skikaart in Instellingen › Privacy › Locatievoorzieningen.");
    haptic.medium();
    if (r === "foreground-only")
      Alert.alert(
        "Alleen met de app open",
        "Kies in Instellingen › Skikaart › Locatie voor “Altijd”, dan gaat het opnemen door als je telefoon in je zak zit.",
      );
    setDate(today());
    setActive(true);
  };

  const isToday = date === today();
  const prevDays = days.filter((d) => d !== date);
  return (
    <View>
      {isToday ? (
        <Button
          label={active ? "Stop met opnemen" : "Start skidag"}
          kind={active ? "danger" : "primary"}
          onPress={toggle}
          testID="track-toggle"
        />
      ) : (
        <Button kind="secondary" label="Naar vandaag" onPress={() => setDate(today())} />
      )}
      {active && isToday ? (
        <View style={styles.liveRow}>
          <LiveDot />
          <Text style={[styles.live, { color: c.danger }]}>
            Bezig met opnemen{stats.endT ? ` · laatste punt ${time(stats.endT)}` : ""}
          </Text>
        </View>
      ) : null}

      <SectionTitle>{isToday ? "Vandaag" : dateLong(date)}</SectionTitle>
      {points.length < 3 ? (
        <Notice>{isToday ? "Nog niets opgenomen. Tik op “Start skidag” als je de piste op gaat." : "Geen gegevens voor deze dag."}</Notice>
      ) : (
        <>
          <Card style={{ gap: 14 }}>
            <View style={styles.grid}>
              <Metric label="Afdalingen" value={String(stats.runs.length)} />
              <Metric label="Skiën" value={fmt.distance(stats.skiMeters)} />
              <Metric label="Hoogtemeters" value={`${fmt.count(Math.round(stats.vertical))} m`} />
            </View>
            <View style={[styles.gridSep, { backgroundColor: c.line }]} />
            <View style={styles.grid}>
              <Metric label="Topsnelheid" value={kmh(stats.topSpeed)} />
              <Metric label="Liften" value={String(stats.lifts.length)} />
              <Metric label="Op de latten" value={duration(stats.skiSeconds)} />
            </View>
          </Card>
          {stats.runs.length ? (
            <>
              <SectionTitle>Afdalingen</SectionTitle>
              <Group>
                {stats.runs.map((r, i) => (
                  <View key={i} style={styles.run}>
                    <View style={[styles.runNum, { backgroundColor: c.track }]}>
                      <Text style={[styles.runNumText, { color: c.ink2 }]}>{i + 1}</Text>
                    </View>
                    <View style={{ flex: 1 }}>
                      <Text style={[styles.runTitle, { color: c.ink }]}>{names.get(r) ?? "Afdaling"}</Text>
                      <Text style={[styles.runSub, { color: c.ink3 }]}>
                        {time(r.startT)} · {fmt.distance(r.meters)} · {Math.round(r.vertical)} m omlaag · max {kmh(r.topSpeed)}
                      </Text>
                    </View>
                    {i < stats.runs.length - 1 ? <View pointerEvents="none" style={[styles.runDivider, { backgroundColor: c.line }]} /> : null}
                  </View>
                ))}
              </Group>
            </>
          ) : null}
        </>
      )}

      {prevDays.length ? (
        <>
          <SectionTitle>Eerdere dagen</SectionTitle>
          <Group>
            {prevDays.map((d, i) => (
              <Row key={d} title={dateLong(d)} chevron last={i === prevDays.length - 1} onPress={() => setDate(d)} />
            ))}
          </Group>
        </>
      ) : null}
      <Fine>
        De app gebruikt GPS zolang je opneemt; dat kost batterij. Met “Altijd” als locatietoestemming gaat het door met je telefoon in je zak, en krijg je
        dan ook meldingen van de familie.
      </Fine>
    </View>
  );
}

const styles = StyleSheet.create({
  headRow: { flexDirection: "row", alignItems: "flex-start", justifyContent: "space-between", gap: 12 },
  headActions: { flexDirection: "row", alignItems: "center", gap: 8 },
  liveRow: { flexDirection: "row", alignItems: "center", gap: 8, marginTop: 10, paddingHorizontal: 4 },
  liveDot: { width: 9, height: 9, borderRadius: 4.5 },
  live: { fontSize: 14, fontWeight: "700", fontVariant: ["tabular-nums"] },
  grid: { flexDirection: "row", gap: 8 },
  gridSep: { height: StyleSheet.hairlineWidth },
  run: { flexDirection: "row", alignItems: "center", gap: 12, paddingHorizontal: 14, paddingVertical: 11 },
  runNum: { width: 28, height: 28, borderRadius: 14, alignItems: "center", justifyContent: "center" },
  runNumText: { fontSize: 13, fontWeight: "800", fontVariant: ["tabular-nums"] },
  runTitle: { fontSize: 15, fontWeight: "700" },
  runSub: { fontSize: 13, marginTop: 1, fontVariant: ["tabular-nums"] },
  runDivider: { position: "absolute", bottom: 0, left: 54, right: 0, height: StyleSheet.hairlineWidth },
});
