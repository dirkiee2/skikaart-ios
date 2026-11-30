import { useEffect, useMemo, useState } from "react";
import { Pressable, ScrollView, StyleSheet, Text, TextInput, View } from "react-native";
import Svg, { Circle, Path } from "react-native-svg";
import { DIFFICULTY_ORDER, PISTE_COLORS, difficultyHex, difficultyStyle } from "../../shared/difficulty";
import { filterLifts, filterRuns } from "../../shared/data/groups";
import { exceeds, liftBottomEndpoint, runStartEndpoint, type Endpoint, type MaxDifficulty, type RouteLeg } from "../../shared/data/routing";
import { liftTypeLabel } from "../../shared/lifts";
import { runKind } from "../../shared/ui/labels";
import * as fmt from "../../shared/ui/format";
import type { Difficulty, RunConvention } from "../../shared/types";
import { elevationSampler } from "../data/dem";
import { planRoute } from "../data/route";
import { useApp } from "../state";
import { C } from "../theme";
import { Button, Card, Fine, LiftBadge, Notice, PisteBadge, SectionTitle, Title } from "../ui/kit";
import { CloseButton, LiftRow, PoiRow, RunRow } from "./Area";
import { searchPois } from "../../shared/data/pois";

const elevate = (lon: number, lat: number) => elevationSampler.elevation(lon, lat);
const diffColor = (d: Difficulty, rc: RunConvention) => difficultyStyle(d, rc).label.split(",")[0].toLowerCase();
const minutesText = (s: number) => (s < 90 ? "1 min" : `${Math.round(s / 60)} min`);

function maxOptions(rc: RunConvention): { max: MaxDifficulty; label: string; note: string; dot: string }[] {
  const easy = diffColor("easy", rc);
  const inter = diffColor("intermediate", rc);
  return [
    { max: "all", label: "Snelste", note: "Alle geprepareerde pistes", dot: C.ink },
    { max: "intermediate", label: `Tot ${inter}`, note: `Zoveel mogelijk ${inter} of makkelijker`, dot: PISTE_COLORS[difficultyStyle("intermediate", rc).color] },
    { max: "easy", label: `Liever ${easy}`, note: `Zwaarder alleen als het moet`, dot: PISTE_COLORS[difficultyStyle("easy", rc).color] },
    { max: "easy-strict", label: `Alleen ${easy}`, note: `Desnoods een lift omlaag`, dot: PISTE_COLORS[difficultyStyle("easy", rc).color] },
  ];
}

export function RouteHead() {
  const { s, a } = useApp();
  return (
    <View style={styles.headRow}>
      <Title sub={`Over pistes en liften in ${s.area?.n ?? ""}`}>Route</Title>
      <CloseButton onPress={a.closeRoute} label="Routeplanner sluiten" />
    </View>
  );
}

function Field({ which, value, onPress, active }: { which: "from" | "to"; value: Endpoint | null; onPress: () => void; active: boolean }) {
  return (
    <Pressable onPress={onPress} style={[styles.field, active && styles.fieldActive]} testID={`route-${which}`}>
      <View style={[styles.fieldDot, { backgroundColor: which === "from" ? "#1f9a4b" : C.danger }]} />
      <View style={{ flex: 1 }}>
        <Text style={styles.fieldLabel}>{which === "from" ? "Van" : "Naar"}</Text>
        <Text style={[styles.fieldValue, !value && { color: C.ink3 }]} numberOfLines={1}>
          {value?.label ?? (which === "from" ? "Kies een beginpunt" : "Kies een bestemming")}
        </Text>
      </View>
    </Pressable>
  );
}

function Picker() {
  const { s, a } = useApp();
  const r = s.route!;
  const which = r.picking!;
  const [q, setQ] = useState("");
  const runs = useMemo(() => (s.loaded ? (q.trim() ? filterRuns(s.loaded.runs, q, s.area!.rc) : s.loaded.runs).slice(0, 25) : []), [s.loaded, q, s.area]);
  const lifts = useMemo(() => (s.loaded ? (q.trim() ? filterLifts(s.loaded.lifts, q) : s.loaded.lifts).slice(0, 25) : []), [s.loaded, q]);
  const places = useMemo(() => (q.trim() && s.places?.status === "ready" ? searchPois(s.places.list, q, 10) : []), [s.places, q]);
  const set = (ep: Endpoint | null) => ep && a.updateRoute({ [which]: ep, picking: null, mapPick: false, status: "idle", activeLeg: null });
  return (
    <View>
      <TextInput
        value={q}
        onChangeText={setQ}
        placeholder={which === "from" ? "Zoek beginpunt: piste, lift of hut" : "Zoek bestemming: piste, lift of hut"}
        placeholderTextColor={C.ink3}
        style={styles.input}
        autoCorrect={false}
      />
      <View style={styles.quick}>
        {s.userPos ? (
          <Button kind="secondary" label="Mijn locatie" onPress={() => set({ label: "Mijn locatie", lon: s.userPos![0], lat: s.userPos![1] })} style={{ flex: 1 }} />
        ) : null}
        <Button
          kind="secondary"
          label="Kies op de kaart"
          onPress={() => {
            a.updateRoute({ mapPick: true });
            a.snapSheet("peek");
          }}
          style={{ flex: 1 }}
        />
      </View>
      {r.mapPick ? <Notice>Tik op de kaart op het punt dat je wilt.</Notice> : null}
      {places.length ? <SectionTitle>Plekken</SectionTitle> : null}
      {places.map((p) => (
        <PoiRow key={p.id} p={p} onPress={() => set({ label: p.name, lon: p.lon, lat: p.lat })} />
      ))}
      {runs.length ? <SectionTitle>Pistes</SectionTitle> : null}
      {runs.map((g) => (
        <RunRow key={g.key} g={g} onPress={() => runStartEndpoint(g, elevate).then(set)} />
      ))}
      {lifts.length ? <SectionTitle>Liften</SectionTitle> : null}
      {lifts.map((l) => (
        <LiftRow key={l.properties.id} l={l} onPress={() => liftBottomEndpoint(l, elevate).then(set)} />
      ))}
    </View>
  );
}

function LegRow({ leg, index, rc, max, active, onPress }: { leg: RouteLeg; index: number; rc: RunConvention; max: MaxDifficulty; active: boolean; onPress: () => void }) {
  let icon;
  let title: string;
  let sub: string;
  let hard = false;
  if (leg.kind === "lift") {
    icon = <LiftBadge size={30} />;
    title = `${leg.down ? "Neem omlaag:" : "Neem"} ${leg.lift.label || liftTypeLabel(leg.lift.liftType)}`;
    sub = `${liftTypeLabel(leg.lift.liftType, leg.lift.occupancy)}, ongeveer ${minutesText(leg.seconds)} met wachten`;
  } else if (leg.kind === "walk") {
    icon = (
      <Svg width={30} height={30} viewBox="0 0 24 24" fill="none" stroke={C.ink2} strokeWidth={2} strokeLinecap="round">
        <Circle cx="13" cy="5" r="2" />
        <Path d="M11 9.5 9 14l-3 5M11 9.5l3.5 3.5 3.5 1M13 14.5 15 20" />
      </Svg>
    );
    title = `Loop ${fmt.distance(leg.meters)}`;
    sub = `ongeveer ${minutesText(leg.seconds)}`;
  } else {
    icon = <PisteBadge difficulty={leg.hardest} rc={rc} size={30} />;
    const names = [...new Set(leg.runs.flatMap((r) => (r.name ? r.name.split(/,\s*/) : [r.ref ? `piste ${r.ref}` : runKind(r, rc).toLowerCase()])))];
    hard = leg.hardest !== "unknown" && exceeds(leg.hardest, max);
    title = `Ski ${fmt.distance(leg.meters)}${hard ? ` · ${diffColor(leg.hardest as Difficulty, rc)} stuk` : ""}`;
    sub = [names.length ? `via ${names.slice(0, 4).join(", ")}${names.length > 4 ? " en meer" : ""}` : "", `moeilijkste stuk ${difficultyStyle(leg.hardest === "unknown" ? "other" : leg.hardest, rc).label.toLowerCase()}`]
      .filter(Boolean)
      .join("; ");
  }
  return (
    <Pressable onPress={onPress} style={[styles.leg, active && styles.legActive, hard && styles.legHard]}>
      <Text style={styles.legNum}>{index + 1}</Text>
      {icon}
      <View style={{ flex: 1 }}>
        <Text style={styles.legTitle}>{title}</Text>
        <Text style={styles.legSub}>{sub}</Text>
      </View>
      <Text style={styles.legShow}>{active ? "In beeld" : "Toon"}</Text>
    </Pressable>
  );
}

export function RouteBody() {
  const { s, a, mapData } = useApp();
  const r = s.route!;
  const rc = s.area!.rc;

  useEffect(() => {
    if (!r.from || !r.to || !mapData) return;
    let alive = true;
    a.updateRoute({ status: "busy" });
    planRoute(mapData, r.from, r.to, r.max).then(
      (outcome) => alive && a.updateRoute({ status: outcome.ok ? "ready" : "error", outcome }),
      () => alive && a.updateRoute({ status: "error", outcome: { ok: false, message: "Route berekenen mislukt." } }),
    );
    return () => {
      alive = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [r.from, r.to, r.max, mapData]);

  const o = r.outcome;
  const legs = o?.ok ? o.legs : [];

  // Route klaar: hele route in beeld.
  useEffect(() => {
    if (r.status !== "ready" || !o?.ok) return;
    const pts = o.result.lines.flatMap((l) => l.coords);
    if (!pts.length) return;
    const xs = pts.map((p) => p[0]);
    const ys = pts.map((p) => p[1]);
    a.fit([Math.min(...xs) - 0.002, Math.min(...ys) - 0.0013, Math.max(...xs) + 0.002, Math.max(...ys) + 0.0013]);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [r.status, o]);
  const over = legs.filter((l) => l.kind === "ski" && l.hardest !== "unknown" && exceeds(l.hardest, r.max)) as Extract<RouteLeg, { kind: "ski" }>[];
  const hardest = over.length ? over.map((l) => l.hardest as Difficulty).reduce((x, y) => (DIFFICULTY_ORDER.indexOf(y) > DIFFICULTY_ORDER.indexOf(x) ? y : x)) : null;

  return (
    <View>
      <Card style={{ gap: 8 }}>
        <Field which="from" value={r.from} active={r.picking === "from"} onPress={() => a.updateRoute({ picking: r.picking === "from" ? null : "from", mapPick: false })} />
        <Field which="to" value={r.to} active={r.picking === "to"} onPress={() => a.updateRoute({ picking: r.picking === "to" ? null : "to", mapPick: false })} />
        {r.from && r.to ? <Button kind="quiet" label="Van en naar omwisselen" onPress={() => a.updateRoute({ from: r.to, to: r.from, activeLeg: null })} /> : null}
      </Card>

      {r.picking ? (
        <Picker />
      ) : (
        <>
          <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ gap: 8, paddingBottom: 8 }}>
            {maxOptions(rc).map((opt) => (
              <Pressable key={opt.max} onPress={() => a.updateRoute({ max: opt.max, activeLeg: null })} style={[styles.pref, r.max === opt.max && styles.prefActive]}>
                <View style={[styles.prefDot, { backgroundColor: opt.dot }]} />
                <Text style={[styles.prefLabel, r.max === opt.max && { color: "#fff" }]}>{opt.label}</Text>
              </Pressable>
            ))}
          </ScrollView>
          <Text style={styles.prefNote}>{maxOptions(rc).find((x) => x.max === r.max)?.note}</Text>
          {r.status === "busy" ? <Notice busy>Route berekenen…</Notice> : null}
          {o && !o.ok ? <Notice>{o.message}</Notice> : null}
          {o?.ok && r.status === "ready" ? (
            <>
              <View style={styles.summary}>
                <Text style={styles.time}>{Math.max(1, Math.round(o.result.seconds / 60))} min</Text>
                <Text style={styles.timeSub}>
                  {legs.filter((l) => l.kind === "lift").length} liften · {fmt.distance(legs.filter((l) => l.kind === "ski").reduce((x, l) => x + l.meters, 0))} skiën
                </Text>
              </View>
              {hardest ? (
                <View style={styles.warn}>
                  <Text style={styles.warnText}>
                    Deze route heeft {over.length === 1 ? "één stuk" : `${over.length} stukken`} {diffColor(hardest, rc)}: er is geen route met alleen{" "}
                    {diffColor(r.max === "intermediate" ? "intermediate" : "easy", rc)}
                    {r.max === "intermediate" ? " of makkelijker" : ""}.
                  </Text>
                </View>
              ) : null}
              {legs.map((leg, i) => (
                <LegRow
                  key={i}
                  leg={leg}
                  index={i}
                  rc={rc}
                  max={r.max}
                  active={r.activeLeg === i}
                  onPress={() => {
                    a.updateRoute({ activeLeg: r.activeLeg === i ? null : i });
                    const pts = (leg.coords ?? []).flat();
                    if (pts.length) {
                      const xs = pts.map((p) => p[0]);
                      const ys = pts.map((p) => p[1]);
                      a.fit([Math.min(...xs) - 0.002, Math.min(...ys) - 0.0013, Math.max(...xs) + 0.002, Math.max(...ys) + 0.0013]);
                    }
                  }}
                />
              ))}
              <Fine>Tijden zijn een schatting: skiën in een rustig tempo, liften inclusief wachten.</Fine>
            </>
          ) : null}
          {!r.from || !r.to ? <Fine>Kies een begin- en eindpunt. Tik daarvoor op een veld hierboven.</Fine> : null}
        </>
      )}
    </View>
  );
}

/** Kleur van een routestuk op de kaart. */
export function routeLineColor(kind: string, difficulty: string | undefined, rc: RunConvention): string {
  if (kind === "lift") return "#232a33";
  if (kind === "walk") return "#526478";
  return difficultyHex((difficulty as Difficulty) ?? "unknown", rc);
}

const styles = StyleSheet.create({
  headRow: { flexDirection: "row", alignItems: "flex-start", justifyContent: "space-between", gap: 12 },
  field: { flexDirection: "row", alignItems: "center", gap: 12, padding: 10, borderRadius: 12, backgroundColor: C.paper, borderWidth: 1, borderColor: C.line },
  fieldActive: { borderColor: C.focus, borderWidth: 2 },
  fieldDot: { width: 12, height: 12, borderRadius: 6 },
  fieldLabel: { fontSize: 12, color: C.ink3, fontWeight: "600" },
  fieldValue: { fontSize: 16, color: C.ink, fontWeight: "600" },
  input: { height: 46, borderRadius: 12, borderWidth: 1, borderColor: C.line, backgroundColor: C.surface, paddingHorizontal: 12, fontSize: 16, color: C.ink },
  quick: { flexDirection: "row", gap: 8, marginTop: 8 },
  pref: { flexDirection: "row", alignItems: "center", gap: 8, height: 38, paddingHorizontal: 12, borderRadius: 19, backgroundColor: C.track },
  prefActive: { backgroundColor: C.ink },
  prefDot: { width: 12, height: 12, borderRadius: 6, borderWidth: 2, borderColor: "#fff" },
  prefLabel: { fontSize: 14, fontWeight: "700", color: C.ink },
  prefNote: { fontSize: 13, color: C.ink3, marginBottom: 4 },
  summary: { flexDirection: "row", alignItems: "baseline", gap: 10, marginVertical: 8 },
  time: { fontSize: 30, fontWeight: "800", color: C.ink },
  timeSub: { fontSize: 14, color: C.ink3 },
  warn: { backgroundColor: C.warnBg, borderRadius: 12, padding: 10, marginBottom: 8 },
  warnText: { color: C.warn, fontSize: 14 },
  leg: { flexDirection: "row", alignItems: "center", gap: 10, paddingVertical: 10, borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: C.line },
  legActive: { backgroundColor: C.snow },
  legHard: { backgroundColor: "#fff6f6" },
  legNum: { width: 22, textAlign: "center", fontSize: 13, fontWeight: "800", color: C.ink3 },
  legTitle: { fontSize: 15, fontWeight: "700", color: C.ink },
  legSub: { fontSize: 13, color: C.ink3 },
  legShow: { fontSize: 13, color: C.focus, fontWeight: "600" },
});
