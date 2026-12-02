import { useEffect, useMemo, useState } from "react";
import { Pressable, ScrollView, StyleSheet, Text, TextInput, View } from "react-native";
import { filterLifts, filterRuns } from "../../shared/data/groups";
import { searchPois } from "../../shared/data/pois";
import { exceeds, liftBottomEndpoint, runStartEndpoint, type Endpoint, type MaxDifficulty, type RouteLeg } from "../../shared/data/routing";
import { DIFFICULTY_ORDER, PISTE_COLORS, difficultyHex, difficultyStyle } from "../../shared/difficulty";
import { liftTypeLabel } from "../../shared/lifts";
import type { Difficulty, RunConvention } from "../../shared/types";
import * as fmt from "../../shared/ui/format";
import { runKind } from "../../shared/ui/labels";
import { elevationSampler } from "../data/dem";
import { planRoute } from "../data/route";
import { useApp } from "../state";
import { curve, R, useTheme } from "../theme";
import { haptic } from "../ui/haptics";
import { IconLocate, IconSwap, IconWalk } from "../ui/icons";
import { Button, Card, Fine, Group, LiftBadge, Notice, PisteBadge, SectionTitle, Title } from "../ui/kit";
import { SearchButton } from "../ui/SearchBar";
import { SkeletonList } from "../ui/Skeleton";
import { CloseButton, LiftRow, PoiRow, RunRow } from "./Area";

const elevate = (lon: number, lat: number) => elevationSampler.elevation(lon, lat);
const diffColor = (d: Difficulty, rc: RunConvention) => difficultyStyle(d, rc).label.split(",")[0].toLowerCase();
const minutesText = (s: number) => (s < 90 ? "1 min" : `${Math.round(s / 60)} min`);

function maxOptions(rc: RunConvention, fastDot: string): { max: MaxDifficulty; label: string; note: string; dot: string }[] {
  const easy = diffColor("easy", rc);
  const inter = diffColor("intermediate", rc);
  return [
    { max: "all", label: "Snelste", note: "Alle geprepareerde pistes", dot: fastDot },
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
      <View style={styles.headActions}>
        <SearchButton />
        <CloseButton onPress={a.closeRoute} label="Routeplanner sluiten" />
      </View>
    </View>
  );
}

function Field({ which, value, onPress, active }: { which: "from" | "to"; value: Endpoint | null; onPress: () => void; active: boolean }) {
  const { c } = useTheme();
  return (
    <Pressable
      onPress={onPress}
      accessibilityRole="button"
      style={({ pressed }) => [
        styles.field,
        active && { backgroundColor: c.surface },
        pressed && { backgroundColor: c.track },
      ]}
      testID={`route-${which}`}
    >
      <Text style={[styles.fieldLabel, { color: active ? c.focus : c.ink3 }]}>{which === "from" ? "Van" : "Naar"}</Text>
      <Text style={[styles.fieldValue, { color: value ? c.ink : c.ink3 }]} numberOfLines={1}>
        {value?.label ?? (which === "from" ? "Kies een beginpunt" : "Kies een bestemming")}
      </Text>
    </Pressable>
  );
}

function Picker() {
  const { s, a } = useApp();
  const { c } = useTheme();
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
        onFocus={() => a.snapSheet("full")}
        placeholder={which === "from" ? "Zoek beginpunt: piste, lift of hut" : "Zoek bestemming: piste, lift of hut"}
        placeholderTextColor={c.ink3}
        style={[curve, styles.input, { borderColor: c.line, backgroundColor: c.paper, color: c.ink }]}
        autoCorrect={false}
      />
      <View style={styles.quick}>
        {s.userPos ? (
          <Button
            kind="secondary"
            label="Mijn locatie"
            icon={<IconLocate size={16} color={c.focus} />}
            onPress={() => set({ label: "Mijn locatie", lon: s.userPos![0], lat: s.userPos![1] })}
            style={{ flex: 1 }}
          />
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
      {places.length ? (
        <>
          <SectionTitle>Plekken</SectionTitle>
          <Group>
            {places.map((p, i) => (
              <PoiRow key={p.id} p={p} last={i === places.length - 1} onPress={() => set({ label: p.name, lon: p.lon, lat: p.lat })} />
            ))}
          </Group>
        </>
      ) : null}
      {runs.length ? (
        <>
          <SectionTitle>Pistes</SectionTitle>
          <Group>
            {runs.map((g, i) => (
              <RunRow key={g.key} g={g} last={i === runs.length - 1} onPress={() => runStartEndpoint(g, elevate).then(set)} />
            ))}
          </Group>
        </>
      ) : null}
      {lifts.length ? (
        <>
          <SectionTitle>Liften</SectionTitle>
          <Group>
            {lifts.map((l, i) => (
              <LiftRow key={l.properties.id} l={l} last={i === lifts.length - 1} onPress={() => liftBottomEndpoint(l, elevate).then(set)} />
            ))}
          </Group>
        </>
      ) : null}
    </View>
  );
}

function LegRow({
  leg,
  index,
  rc,
  max,
  active,
  last,
  onPress,
}: {
  leg: RouteLeg;
  index: number;
  rc: RunConvention;
  max: MaxDifficulty;
  active: boolean;
  last?: boolean;
  onPress: () => void;
}) {
  const { c } = useTheme();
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
      <View style={[styles.walkBadge, { backgroundColor: c.track }]}>
        <IconWalk size={18} color={c.ink2} />
      </View>
    );
    title = `Loop ${fmt.distance(leg.meters)}`;
    sub = `ongeveer ${minutesText(leg.seconds)}`;
  } else {
    icon = <PisteBadge difficulty={leg.hardest} rc={rc} size={30} />;
    const names = [...new Set(leg.runs.flatMap((r) => (r.name ? r.name.split(/,\s*/) : [r.ref ? `piste ${r.ref}` : runKind(r, rc).toLowerCase()])))];
    hard = leg.hardest !== "unknown" && exceeds(leg.hardest, max);
    title = `Ski ${fmt.distance(leg.meters)}${hard ? ` · ${diffColor(leg.hardest as Difficulty, rc)} stuk` : ""}`;
    sub = [
      names.length ? `via ${names.slice(0, 4).join(", ")}${names.length > 4 ? " en meer" : ""}` : "",
      `moeilijkste stuk ${difficultyStyle(leg.hardest === "unknown" ? "other" : leg.hardest, rc).label.toLowerCase()}`,
    ]
      .filter(Boolean)
      .join("; ");
  }
  return (
    <Pressable
      onPress={onPress}
      accessibilityRole="button"
      style={({ pressed }) => [
        styles.leg,
        active && { backgroundColor: c.surface },
        hard && { backgroundColor: c.hardBg },
        pressed && { backgroundColor: c.track },
      ]}
    >
      <Text style={[styles.legNum, { color: c.ink3 }]}>{index + 1}</Text>
      {icon}
      <View style={{ flex: 1 }}>
        <Text style={[styles.legTitle, { color: c.ink }]}>{title}</Text>
        <Text style={[styles.legSub, { color: c.ink3 }]}>{sub}</Text>
      </View>
      <Text style={[styles.legShow, { color: c.focus }]}>{active ? "In beeld" : "Toon"}</Text>
      {!last ? <View pointerEvents="none" style={[styles.legDivider, { backgroundColor: c.line }]} /> : null}
    </Pressable>
  );
}

export function RouteBody() {
  const { s, a, mapData } = useApp();
  const { c } = useTheme();
  const r = s.route!;
  const rc = s.area!.rc;
  const opts = useMemo(() => maxOptions(rc, c.ink), [rc, c.ink]);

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
      <Card style={styles.fromToCard}>
        <View style={styles.rail} pointerEvents="none">
          <View style={[styles.railDot, { backgroundColor: c.ok }]} />
          <View style={[styles.railLine, { backgroundColor: c.line }]} />
          <View style={[styles.railDot, { backgroundColor: c.danger }]} />
        </View>
        <View style={styles.fieldsCol}>
          <Field
            which="from"
            value={r.from}
            active={r.picking === "from"}
            onPress={() => a.updateRoute({ picking: r.picking === "from" ? null : "from", mapPick: false })}
          />
          <View style={[styles.fieldSep, { backgroundColor: c.line }]} />
          <Field
            which="to"
            value={r.to}
            active={r.picking === "to"}
            onPress={() => a.updateRoute({ picking: r.picking === "to" ? null : "to", mapPick: false })}
          />
        </View>
        {r.from && r.to ? (
          <Pressable
            onPress={() => {
              haptic.selection();
              a.updateRoute({ from: r.to, to: r.from, activeLeg: null });
            }}
            accessibilityRole="button"
            accessibilityLabel="Van en naar omwisselen"
            style={({ pressed }) => [styles.swapBtn, { backgroundColor: c.track }, pressed && { opacity: 0.72 }]}
          >
            <IconSwap size={18} color={c.ink} />
          </Pressable>
        ) : null}
      </Card>

      {r.picking ? (
        <Picker />
      ) : (
        <>
          <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ gap: 8, paddingBottom: 8 }}>
            {opts.map((opt) => {
              const active = r.max === opt.max;
              return (
                <Pressable
                  key={opt.max}
                  accessibilityRole="button"
                  accessibilityState={{ selected: active }}
                  hitSlop={4}
                  onPress={() => {
                    if (!active) haptic.selection();
                    a.updateRoute({ max: opt.max, activeLeg: null });
                  }}
                  style={[curve, styles.pref, { backgroundColor: active ? c.primaryBg : c.track }]}
                >
                  <View style={[styles.prefDot, { backgroundColor: opt.dot, borderColor: c.badgeRing }]} />
                  <Text style={[styles.prefLabel, { color: active ? c.primaryText : c.ink }]}>{opt.label}</Text>
                </Pressable>
              );
            })}
          </ScrollView>
          <Text style={[styles.prefNote, { color: c.ink3 }]}>{opts.find((x) => x.max === r.max)?.note}</Text>
          {r.status === "busy" ? (
            <View style={{ marginTop: 8 }}>
              <SkeletonList rows={3} />
            </View>
          ) : null}
          {o && !o.ok ? <Notice>{o.message}</Notice> : null}
          {o?.ok && r.status === "ready" ? (
            <>
              <View style={styles.summary}>
                <Text style={[styles.time, { color: c.ink }]}>{Math.max(1, Math.round(o.result.seconds / 60))} min</Text>
                <Text style={[styles.timeSub, { color: c.ink3 }]}>
                  {legs.filter((l) => l.kind === "lift").length} liften · {fmt.distance(legs.filter((l) => l.kind === "ski").reduce((x, l) => x + l.meters, 0))} skiën
                </Text>
              </View>
              {hardest ? (
                <View style={[curve, styles.warn, { backgroundColor: c.warnBg, borderColor: c.warnBorder }]}>
                  <Text style={[styles.warnText, { color: c.warn }]}>
                    Deze route heeft {over.length === 1 ? "één stuk" : `${over.length} stukken`} {diffColor(hardest, rc)}: er is geen route met alleen{" "}
                    {diffColor(r.max === "intermediate" ? "intermediate" : "easy", rc)}
                    {r.max === "intermediate" ? " of makkelijker" : ""}.
                  </Text>
                </View>
              ) : null}
              <Group>
                {legs.map((leg, i) => (
                  <LegRow
                    key={i}
                    leg={leg}
                    index={i}
                    rc={rc}
                    max={r.max}
                    active={r.activeLeg === i}
                    last={i === legs.length - 1}
                    onPress={() => {
                      haptic.selection();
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
              </Group>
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
  headActions: { flexDirection: "row", alignItems: "center", gap: 8 },
  fromToCard: { flexDirection: "row", alignItems: "center", padding: 0, overflow: "hidden" },
  rail: { width: 34, alignItems: "center", justifyContent: "center", paddingVertical: 18, gap: 4 },
  railDot: { width: 10, height: 10, borderRadius: 5 },
  railLine: { width: 2, height: 32, borderRadius: 1 },
  fieldsCol: { flex: 1, minWidth: 0 },
  field: { paddingVertical: 11, paddingHorizontal: 10, minHeight: 54, justifyContent: "center" },
  fieldSep: { height: StyleSheet.hairlineWidth, marginLeft: 10 },
  fieldLabel: { fontSize: 12, fontWeight: "600" },
  fieldValue: { fontSize: 16, fontWeight: "600", marginTop: 1 },
  swapBtn: { width: 44, height: 44, borderRadius: 22, alignItems: "center", justifyContent: "center", marginHorizontal: 10 },
  input: { height: 48, borderRadius: R.button, borderWidth: StyleSheet.hairlineWidth, paddingHorizontal: 14, fontSize: 16 },
  quick: { flexDirection: "row", gap: 8, marginTop: 8 },
  pref: { flexDirection: "row", alignItems: "center", gap: 8, minHeight: 40, paddingHorizontal: 13, borderRadius: R.pill },
  prefDot: { width: 11, height: 11, borderRadius: 5.5, borderWidth: 1.5 },
  prefLabel: { fontSize: 14, fontWeight: "700" },
  prefNote: { fontSize: 13, marginBottom: 6, paddingHorizontal: 4 },
  summary: { flexDirection: "row", alignItems: "baseline", gap: 10, marginVertical: 10, paddingHorizontal: 4 },
  time: { fontSize: 30, fontWeight: "800", letterSpacing: -0.5, fontVariant: ["tabular-nums"] },
  timeSub: { fontSize: 14, fontVariant: ["tabular-nums"] },
  warn: { borderRadius: 14, borderWidth: StyleSheet.hairlineWidth, padding: 12, marginBottom: 10 },
  warnText: { fontSize: 14, lineHeight: 19 },
  leg: { flexDirection: "row", alignItems: "center", gap: 10, paddingHorizontal: 14, paddingVertical: 12 },
  legNum: { width: 20, textAlign: "center", fontSize: 13, fontWeight: "800", fontVariant: ["tabular-nums"] },
  walkBadge: { width: 30, height: 30, borderRadius: 15, alignItems: "center", justifyContent: "center" },
  legTitle: { fontSize: 15, fontWeight: "700" },
  legSub: { fontSize: 13, marginTop: 1 },
  legShow: { fontSize: 13, fontWeight: "600" },
  legDivider: { position: "absolute", bottom: 0, left: 74, right: 0, height: StyleSheet.hairlineWidth },
});
