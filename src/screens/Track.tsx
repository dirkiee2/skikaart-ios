import { useCallback, useEffect, useMemo, useState } from "react";
import { Alert, AppState, Pressable, StyleSheet, Text, View } from "react-native";
import { densify } from "../../shared/data/elevation";
import { runKind } from "../../shared/ui/labels";
import * as fmt from "../../shared/ui/format";
import type { AreaData, RunConvention } from "../../shared/types";
import { useApp } from "../state";
import { C } from "../theme";
import { analyzeDay, duration, kmh, type DayStats, type Segment, type TrackPoint } from "../tracking/stats";
import { isTracking, listDays, onNewPoints, readDay, startTracking, stopTracking, today } from "../tracking/recorder";
import { Button, Card, Fine, Metric, Notice, SectionTitle, Title } from "../ui/kit";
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

export function TrackHead() {
  const { a } = useApp();
  return (
    <View style={styles.headRow}>
      <Title sub="Afdalingen, kilometers en hoogtemeters">Mijn skidag</Title>
      <CloseButton onPress={() => a.setTrackOpen(false)} label="Sluiten" />
    </View>
  );
}

export function TrackBody() {
  const { s, a, mapData } = useApp();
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
      setActive(false);
      return;
    }
    const r = await startTracking(s.area?.id ?? null);
    if (r === "no-permission") return Alert.alert("Geen locatie", "Zet locatie aan voor de Skikaart in Instellingen › Privacy › Locatievoorzieningen.");
    if (r === "foreground-only")
      Alert.alert(
        "Alleen met de app open",
        "Kies in Instellingen › Skikaart › Locatie voor “Altijd”, dan gaat het opnemen door als je telefoon in je zak zit.",
      );
    setDate(today());
    setActive(true);
  };

  const isToday = date === today();
  return (
    <View>
      {isToday ? (
        <Button
          label={active ? "Stop met opnemen" : "Start skidag"}
          kind={active ? "danger" : "primary"}
          onPress={toggle}
          style={active ? styles.stop : undefined}
          testID="track-toggle"
        />
      ) : (
        <Button kind="secondary" label="Naar vandaag" onPress={() => setDate(today())} />
      )}
      {active && isToday ? <Text style={styles.live}>● Bezig met opnemen{stats.endT ? ` · laatste punt ${time(stats.endT)}` : ""}</Text> : null}

      <SectionTitle>{isToday ? "Vandaag" : dateLong(date)}</SectionTitle>
      {points.length < 3 ? (
        <Notice>{isToday ? "Nog niets opgenomen. Tik op “Start skidag” als je de piste op gaat." : "Geen gegevens voor deze dag."}</Notice>
      ) : (
        <>
          <Card style={styles.grid}>
            <Metric label="Afdalingen" value={String(stats.runs.length)} />
            <Metric label="Skiën" value={fmt.distance(stats.skiMeters)} />
            <Metric label="Hoogtemeters" value={`${fmt.count(Math.round(stats.vertical))} m`} />
          </Card>
          <Card style={styles.grid}>
            <Metric label="Topsnelheid" value={kmh(stats.topSpeed)} />
            <Metric label="Liften" value={String(stats.lifts.length)} />
            <Metric label="Op de latten" value={duration(stats.skiSeconds)} />
          </Card>
          {stats.runs.length ? <SectionTitle>Afdalingen</SectionTitle> : null}
          {stats.runs.map((r, i) => (
            <View key={i} style={styles.run}>
              <Text style={styles.runNum}>{i + 1}</Text>
              <View style={{ flex: 1 }}>
                <Text style={styles.runTitle}>{names.get(r) ?? "Afdaling"}</Text>
                <Text style={styles.runSub}>
                  {time(r.startT)} · {fmt.distance(r.meters)} · {Math.round(r.vertical)} m omlaag · max {kmh(r.topSpeed)}
                </Text>
              </View>
            </View>
          ))}
        </>
      )}

      {days.filter((d) => d !== date).length ? <SectionTitle>Eerdere dagen</SectionTitle> : null}
      {days
        .filter((d) => d !== date)
        .map((d) => (
          <Pressable key={d} onPress={() => setDate(d)} style={styles.dayRow}>
            <Text style={styles.runTitle}>{dateLong(d)}</Text>
          </Pressable>
        ))}
      <Fine>
        De app gebruikt GPS zolang je opneemt; dat kost batterij. Met “Altijd” als locatietoestemming gaat het door met je telefoon in je zak, en krijg je
        dan ook meldingen van de familie.
      </Fine>
    </View>
  );
}

const styles = StyleSheet.create({
  headRow: { flexDirection: "row", alignItems: "flex-start", justifyContent: "space-between", gap: 12 },
  stop: { backgroundColor: "#fdecee" },
  live: { marginTop: 8, color: C.danger, fontWeight: "700" },
  grid: { flexDirection: "row", gap: 8 },
  run: { flexDirection: "row", alignItems: "center", gap: 10, paddingVertical: 9, borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: C.line },
  runNum: { width: 26, height: 26, borderRadius: 13, backgroundColor: C.track, textAlign: "center", lineHeight: 26, fontWeight: "800", color: C.ink2, overflow: "hidden" },
  runTitle: { fontSize: 15, fontWeight: "700", color: C.ink },
  runSub: { fontSize: 13, color: C.ink3 },
  dayRow: { paddingVertical: 12, borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: C.line },
});
