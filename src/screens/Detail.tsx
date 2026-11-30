import type { Position } from "geojson";
import { useEffect, useMemo, useState } from "react";
import { StyleSheet, Text, View } from "react-native";
import { distanceMeters, profileStats, type ProfileStats } from "../../shared/data/elevation";
import { POI_KINDS } from "../../shared/data/pois";
import { liftTypeLabel } from "../../shared/lifts";
import { runKind } from "../../shared/ui/labels";
import * as fmt from "../../shared/ui/format";
import { elevationSampler } from "../data/dem";
import { useApp } from "../state";
import { C } from "../theme";
import { ProfileChart } from "../ui/ProfileChart";
import { Button, Card, Fine, LiftBadge, Metric, PisteBadge, Title } from "../ui/kit";
import { IconCube, IconRoute } from "../ui/icons";
import { Run3D } from "./Run3D";
import { liftBottomEndpoint, runStartEndpoint } from "../../shared/data/routing";

const elevate = (lon: number, lat: number) => elevationSampler.elevation(lon, lat);
import { CloseButton } from "./Area";
import { PlaceActions, type Place } from "./PlaceActions";

type Stats = ProfileStats | null | "error";

function useStats(lines: Position[][] | null, downhill: boolean): Stats {
  const [stats, setStats] = useState<Stats>(null);
  useEffect(() => {
    if (!lines?.length) return;
    let alive = true;
    setStats(null);
    profileStats(lines, elevationSampler, { downhill })
      .then((st) => alive && setStats(st ?? "error"))
      .catch(() => alive && setStats("error"));
    return () => {
      alive = false;
    };
  }, [lines, downhill]);
  return stats;
}

function boundsOf(lines: Position[][]): [number, number, number, number] {
  let w = 180, s = 90, e = -180, n = -90;
  for (const l of lines) for (const [x, y] of l) (w = Math.min(w, x)), (e = Math.max(e, x)), (s = Math.min(s, y)), (n = Math.max(n, y));
  // Minstens ~300 m breed, anders zoomt de kaart te ver in op een kort stuk.
  const padX = Math.max(0, 0.004 - (e - w)) / 2;
  const padY = Math.max(0, 0.0027 - (n - s)) / 2;
  return [w - padX, s - padY, e + padX, n + padY];
}

const statRow = (items: [string, string | null][]) => (
  <View style={styles.statGrid}>
    {items.map(([label, value]) => (
      <View key={label} style={styles.stat}>
        <Text style={styles.statLabel}>{label}</Text>
        <Text style={styles.statValue}>{value ?? "…"}</Text>
      </View>
    ))}
  </View>
);

// ---------- Piste ----------

export function useRun() {
  const { s } = useApp();
  const sel = s.selection;
  return sel?.kind === "run" ? (s.loaded?.groups.get(sel.group) ?? null) : null;
}

export function RunHead() {
  const { s, a } = useApp();
  const g = useRun();
  if (!g || !s.area) return null;
  const p = g.props;
  return (
    <View style={styles.headRow}>
      <View style={styles.headTitle}>
        <PisteBadge difficulty={p.difficulty} rc={s.area.rc} label={p.ref} size={44} />
        <Title sub={`${runKind(p, s.area.rc)} · ${s.area.n}`}>{p.name || (p.ref ? `Piste ${p.ref}` : runKind(p, s.area.rc))}</Title>
      </View>
      <CloseButton onPress={() => a.select(null)} label={`Terug naar ${s.area.n}`} />
    </View>
  );
}

/** Voor de automatische test: bij de volgende piste meteen 3D/vlucht openen. */
export const autoOpen3d: { current: "3d" | "fly" | null } = { current: null };

export function RunBody() {
  const { s, a } = useApp();
  const g = useRun();
  const lines = useMemo(
    () => (g ? g.features.map((f) => (f.geometry.type === "Polygon" ? f.geometry.coordinates[0] : f.geometry.coordinates)) : null),
    [g],
  );
  const stats = useStats(lines, true);
  const [runPlace, setRunPlace] = useState<Place | null>(null);
  const [show3d, setShow3d] = useState<"3d" | "fly" | null>(() => {
    const v = autoOpen3d.current;
    autoOpen3d.current = null;
    return v;
  });
  useEffect(() => {
    setRunPlace(null);
    if (g) runStartEndpoint(g, elevate).then((ep) => ep && setRunPlace({ name: g.props.name || (g.props.ref ? `Piste ${g.props.ref}` : "Piste"), lon: ep.lon, lat: ep.lat, kind: "run" }));
  }, [g]);
  useEffect(() => {
    if (lines) a.fit(boundsOf(lines));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [lines]);
  if (!g) return null;
  const st = stats === "error" ? null : stats;
  const v = (f: (x: ProfileStats) => string) => (st ? f(st) : stats === "error" ? "–" : null);
  const p = g.props;
  return (
    <View>
      <Button label="Route naar begin van piste" icon={<IconRoute />} onPress={() => runStartEndpoint(g, elevate).then((ep) => ep && a.openRoute(ep))} style={{ marginBottom: 8 }} />
      <View style={{ flexDirection: "row", gap: 8, marginBottom: 8 }}>
        <Button kind="secondary" label="Bekijk in 3D" icon={<IconCube size={18} />} onPress={() => setShow3d("3d")} style={{ flex: 1 }} />
        <Button kind="secondary" label="Vlieg eroverheen" onPress={() => setShow3d("fly")} style={{ flex: 1 }} />
      </View>
      <PlaceActions place={runPlace} />
      {show3d && s.area ? (
        <Run3D areaId={s.area.id} group={g.key} title={g.props.name || (g.props.ref ? `Piste ${g.props.ref}` : "Piste")} fly={show3d === "fly"} onClose={() => setShow3d(null)} />
      ) : null}
      <Card style={styles.hero}>
        <Metric label="Lengte" value={g.length ? fmt.distance(g.length) : "–"} />
        <Metric label="Hoogteverschil" value={v((x) => `${fmt.meters(x.vertical)} ↓`)} />
        <Metric label="Steilste stuk" value={v((x) => fmt.percent(x.maxGradient))} />
      </Card>
      {(p.groomed === "backcountry" || p.lit || g.features.length > 1) && (
        <View style={styles.tags}>
          {p.groomed === "backcountry" ? <Text style={[styles.tag, styles.tagWarn]}>Niet geprepareerd</Text> : null}
          {p.lit ? <Text style={styles.tag}>Verlicht</Text> : null}
          {g.features.length > 1 ? <Text style={styles.tag}>{g.features.length} delen</Text> : null}
        </View>
      )}
      {st?.series && st.series.points.length > 1 ? (
        <ProfileChart series={st.series} onScrub={(i) => a.setCursor(i === null ? null : st.series.points[i])} />
      ) : stats === null ? (
        <Card style={{ height: 170 }}>
          <Text style={styles.pending}>Hoogteprofiel berekenen…</Text>
        </Card>
      ) : null}
      <Card>
        {statRow([
          ["Top", v((x) => fmt.meters(x.top))],
          ["Dal", v((x) => fmt.meters(x.bottom))],
          ["Gemiddelde helling", v((x) => fmt.percent(x.avgGradient))],
          ["Steiler dan 30%", v((x) => fmt.percent(x.steepShare))],
        ])}
      </Card>
      <Fine>
        {stats === "error"
          ? "Hoogtegegevens konden niet worden geladen."
          : "Hoogtes en hellingen zijn berekend uit een hoogtemodel en kunnen afwijken van de borden in het gebied."}
      </Fine>
    </View>
  );
}

// ---------- Lift ----------

export function useLift() {
  const { s } = useApp();
  const sel = s.selection;
  return sel?.kind === "lift" ? (s.loaded?.data.lifts.features.find((l) => l.properties.id === sel.id) ?? null) : null;
}

export function LiftHead() {
  const { s, a } = useApp();
  const l = useLift();
  if (!l || !s.area) return null;
  const p = l.properties;
  return (
    <View style={styles.headRow}>
      <View style={styles.headTitle}>
        <LiftBadge size={44} />
        <Title sub={`${liftTypeLabel(p.liftType, p.occupancy)} · ${s.area.n}`}>{p.label || liftTypeLabel(p.liftType)}</Title>
      </View>
      <CloseButton onPress={() => a.select(null)} label={`Terug naar ${s.area.n}`} />
    </View>
  );
}

export function LiftBody() {
  const { a } = useApp();
  const l = useLift();
  const lines = useMemo(() => (l ? [l.geometry.coordinates] : null), [l]);
  const stats = useStats(lines, false);
  const [liftPlace, setLiftPlace] = useState<Place | null>(null);
  useEffect(() => {
    setLiftPlace(null);
    if (l) liftBottomEndpoint(l, elevate).then((ep) => ep && setLiftPlace({ name: `Dalstation ${l.properties.label || "lift"}`, lon: ep.lon, lat: ep.lat, kind: "lift" }));
  }, [l]);
  useEffect(() => {
    if (lines) a.fit(boundsOf(lines));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [lines]);
  if (!l) return null;
  const p = l.properties;
  const st = stats === "error" ? null : stats;
  const v = (f: (x: ProfileStats) => string) => (st ? f(st) : stats === "error" ? "–" : null);
  const extras = [p.detachable ? "Ontkoppelbaar (rustig instappen)" : "", p.bubble ? "Met kap" : "", p.heating ? "Verwarmde stoelen" : ""].filter(Boolean);
  return (
    <View>
      <Button label="Route naar dalstation" icon={<IconRoute />} onPress={() => liftBottomEndpoint(l, elevate).then((ep) => ep && a.openRoute(ep))} style={{ marginBottom: 8 }} />
      <PlaceActions place={liftPlace} />
      <Card style={styles.hero}>
        {p.duration ? <Metric label="Ritduur" value={fmt.minutes(p.duration)} /> : <Metric label="Lengte" value={v((x) => fmt.distance(x.length))} />}
        <Metric label="Omhoog" value={v((x) => `${fmt.meters(Math.abs(x.end - x.start))} ↑`)} />
        <Metric label="Bergstation" value={v((x) => fmt.meters(Math.max(x.start, x.end)))} />
      </Card>
      {extras.length ? (
        <View style={styles.tags}>
          {extras.map((x) => (
            <Text key={x} style={styles.tag}>
              {x}
            </Text>
          ))}
        </View>
      ) : null}
      <Card>
        {statRow([
          ["Lengte", v((x) => fmt.distance(x.length))],
          ["Dalstation", v((x) => fmt.meters(Math.min(x.start, x.end)))],
          ["Bergstation", v((x) => fmt.meters(Math.max(x.start, x.end)))],
          ...(p.capacity ? ([["Capaciteit", `${fmt.count(p.capacity)} p/uur`]] as [string, string][]) : []),
        ])}
      </Card>
      <Fine>Gegevens uit OpenStreetMap; hoogtes berekend uit een hoogtemodel.</Fine>
    </View>
  );
}

const styles = StyleSheet.create({
  headRow: { flexDirection: "row", alignItems: "flex-start", justifyContent: "space-between", gap: 12 },
  headTitle: { flexDirection: "row", alignItems: "center", gap: 12, flexShrink: 1 },
  hero: { flexDirection: "row", gap: 8, paddingVertical: 12 },
  tags: { flexDirection: "row", flexWrap: "wrap", gap: 8, marginBottom: 12 },
  tag: { fontSize: 13, fontWeight: "600", color: C.ink2, backgroundColor: C.track, paddingHorizontal: 10, paddingVertical: 5, borderRadius: 10, overflow: "hidden" },
  tagWarn: { color: C.warn, backgroundColor: C.warnBg },
  statGrid: { flexDirection: "row", flexWrap: "wrap", rowGap: 14 },
  stat: { width: "50%" },
  statLabel: { fontSize: 13, color: C.ink3 },
  statValue: { marginTop: 2, fontSize: 20, fontWeight: "800", color: C.ink, fontVariant: ["tabular-nums"] },
  pending: { color: C.ink3, fontSize: 14 },
});

// ---------- Plek (hut, restaurant, uitzichtpunt) ----------

export function PoiHead() {
  const { s, a } = useApp();
  const p = s.selection?.kind === "poi" ? s.selection.poi : null;
  if (!p || !s.area) return null;
  const where = p.near ? `bij ${p.near}` : p.onSlope ? "op de berg" : p.onSlope === false ? "buiten de pistes" : s.area.n;
  return (
    <View style={styles.headRow}>
      <Title sub={`${POI_KINDS[p.kind].label} · ${where}`}>{p.name}</Title>
      <CloseButton onPress={() => a.select(null)} label={`Terug naar ${s.area.n}`} />
    </View>
  );
}

export function PoiBody() {
  const { s, a } = useApp();
  const p = s.selection?.kind === "poi" ? s.selection.poi : null;
  const [ele, setEle] = useState<number | null>(null);
  useEffect(() => {
    if (!p) return;
    setEle(p.ele ?? null);
    a.flyTo([p.lon, p.lat], 15.5);
    if (p.ele == null) elevationSampler.elevation(p.lon, p.lat).then((h) => setEle(Math.round(h)), () => {});
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [p]);
  if (!p) return null;
  const km = s.userPos ? distanceMeters(s.userPos, [p.lon, p.lat]) : null;
  return (
    <View>
      <Button label="Route hierheen" icon={<IconRoute />} onPress={() => a.openRoute({ label: p.name, lon: p.lon, lat: p.lat })} style={{ marginBottom: 8 }} />
      <PlaceActions place={{ name: p.name, lon: p.lon, lat: p.lat, kind: p.kind }} />
      <Card style={styles.hero}>
        <Metric label="Hoogte" value={ele !== null ? fmt.meters(ele) : null} />
        <Metric label={km !== null ? "Afstand tot jou" : "Ligging"} value={km !== null ? fmt.distance(km) : p.onSlope === false ? "Buiten pistes" : "In het gebied"} />
      </Card>
      <Fine>Uit OpenStreetMap. Openingstijden staan hier niet bij; check die ter plekke.</Fine>
    </View>
  );
}
