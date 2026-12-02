import { useMemo, useState } from "react";
import { Alert, Pressable, StyleSheet, Switch, Text, TextInput, View } from "react-native";
import { distanceMeters } from "../../shared/data/elevation";
import { describeNear } from "../../shared/share";
import * as fmt from "../../shared/ui/format";
import { ago } from "../family/api";
import { useFamily } from "../family/FamilyProvider";
import { useLandmarks } from "../family/landmarks";
import { useApp } from "../state";
import { curve, R, useTheme } from "../theme";
import { haptic } from "../ui/haptics";
import { IconCheck, IconRoute, IconShare } from "../ui/icons";
import { Button, Card, Fine, Group, Notice, Row, SectionTitle, Title } from "../ui/kit";
import { SearchButton } from "../ui/SearchBar";
import { SkeletonList } from "../ui/Skeleton";
import { CloseButton } from "./Area";

export function FamilyHead() {
  const f = useFamily();
  const members = f.state?.members ?? [];
  return (
    <View style={styles.headRow}>
      <Title sub={f.state ? `Code ${f.state.group.code} · ${members.length} ${members.length === 1 ? "lid" : "leden"}` : "Samen op de kaart, met ontmoetingspunt en dagplanning"}>
        {f.state?.group.name ?? "Familie"}
      </Title>
      <View style={styles.headActions}>
        <SearchButton />
        <CloseButton onPress={() => f.setOpen(false)} label="Familie sluiten" />
      </View>
    </View>
  );
}

function Setup() {
  const f = useFamily();
  const { a } = useApp();
  const { c } = useTheme();
  const [name, setName] = useState(f.creds?.name ?? "");
  const [code, setCode] = useState(f.inviteCode ?? "");
  const [busy, setBusy] = useState(false);
  const run = async (fn: () => Promise<void>) => {
    if (!name.trim()) return Alert.alert("Vul je naam in");
    setBusy(true);
    await fn();
    setBusy(false);
  };
  return (
    <View>
      <Card style={{ gap: 8 }}>
        <Text style={[styles.intro, { color: c.ink2 }]}>• Zie elkaar live op de kaart</Text>
        <Text style={[styles.intro, { color: c.ink2 }]}>• Spreek een ontmoetingspunt af</Text>
        <Text style={[styles.intro, { color: c.ink2 }]}>• Maak samen een dagplanning</Text>
      </Card>
      <Text style={[styles.label, { color: c.ink2 }]}>Jouw naam</Text>
      <TextInput
        value={name}
        onChangeText={setName}
        onFocus={() => a.snapSheet("full")}
        placeholder="Bijv. Lisa"
        placeholderTextColor={c.ink3}
        style={[curve, styles.input, { borderColor: c.line, backgroundColor: c.paper, color: c.ink }]}
        maxLength={30}
        testID="family-name"
      />
      <SectionTitle>Meedoen met een groep</SectionTitle>
      <View style={{ flexDirection: "row", gap: 8 }}>
        <TextInput
          value={code}
          onChangeText={setCode}
          onFocus={() => a.snapSheet("full")}
          placeholder="K7P-4QX"
          placeholderTextColor={c.ink3}
          autoCapitalize="characters"
          autoCorrect={false}
          style={[curve, styles.input, styles.code, { flex: 1, borderColor: c.line, backgroundColor: c.paper, color: c.ink }]}
          maxLength={7}
        />
        <Button label="Doe mee" onPress={() => run(() => f.join(code, name.trim()))} disabled={busy || !code.trim()} />
      </View>
      {f.error ? <Notice>{f.error}</Notice> : null}
      <SectionTitle>Of begin zelf</SectionTitle>
      <Button kind="secondary" label={busy ? "Bezig…" : "Nieuwe groep maken"} onPress={() => run(() => f.create(name.trim()))} disabled={busy} testID="family-create" />
      <Fine>De groep bewaart alleen je naam, je laatste positie (hooguit 12 uur) en wat jullie delen. Na 30 dagen zonder gebruik wordt alles gewist.</Fine>
    </View>
  );
}

function Avatar({ name, color, faded }: { name: string; color: string; faded?: boolean }) {
  const { c } = useTheme();
  return (
    <View style={[styles.avatar, { backgroundColor: color, borderColor: c.badgeRing, opacity: faded ? 0.45 : 1 }]}>
      <Text style={styles.avatarText}>{name.trim().charAt(0).toUpperCase() || "?"}</Text>
    </View>
  );
}

export function FamilyBody() {
  const f = useFamily();
  const { s, a } = useApp();
  const { c } = useTheme();
  const marks = useLandmarks();
  const fs = f.state;

  const members = useMemo(() => {
    if (!fs) return [];
    return fs.members.map((m) => {
      let where: string | undefined;
      if (m.pos) {
        where = (marks && describeNear(m.pos.lon, m.pos.lat, marks)) ?? undefined;
        if (!where && s.userPos && m.id !== fs.you) where = `${fmt.distance(distanceMeters(s.userPos, [m.pos.lon, m.pos.lat]))} van jou`;
        where ??= "op de kaart";
        where = where.charAt(0).toUpperCase() + where.slice(1);
      }
      return { ...m, where, you: m.id === fs.you };
    });
  }, [fs, marks, s.userPos]);

  if (!f.creds) return <Setup />;
  if (!fs) return <SkeletonList rows={4} />;
  const nameOf = (id: string) => fs.members.find((m) => m.id === id)?.name ?? "iemand";

  return (
    <View>
      {f.error ? <Notice>{f.error}</Notice> : null}
      <Button label="Nodig uit" icon={<IconShare size={16} color={c.primaryText} />} onPress={f.invite} testID="family-invite" />

      <SectionTitle>Ontmoetingspunt</SectionTitle>
      {fs.meet ? (
        <Card style={{ backgroundColor: c.dangerBg, borderColor: c.dangerBorder, gap: 10 }}>
          <Text style={[styles.meetTitle, { color: c.ink }]}>Verzamelen om {fs.meet.time}</Text>
          <Text style={[styles.meetSub, { color: c.ink2 }]}>
            {fs.meet.name} · gezet door {nameOf(fs.meet.by)}
          </Text>
          <View style={{ flexDirection: "row", gap: 8 }}>
            <Button
              label="Route hierheen"
              icon={<IconRoute />}
              style={{ flex: 1 }}
              onPress={() => {
                f.setOpen(false);
                a.openRoute({ label: fs.meet!.name, lon: fs.meet!.lon, lat: fs.meet!.lat });
              }}
              disabled={!s.loaded}
            />
            <Button kind="secondary" label="Verwijder" style={{ flex: 1 }} onPress={f.clearMeet} />
          </View>
        </Card>
      ) : (
        <Fine>Nog geen ontmoetingspunt. Kies een piste of lift en tik op “Ontmoetingspunt”.</Fine>
      )}

      <SectionTitle>Wie is waar</SectionTitle>
      <Group>
        {members.map((m, i) => (
          <Row
            key={m.id}
            left={<Avatar name={m.name} color={m.color} faded={!m.where} />}
            title={`${m.name}${m.you ? " (jij)" : ""}`}
            sub={m.where ? `${m.where}${m.pos ? ` · ${ago(m.pos.ts)}` : ""}` : "Locatie nog niet gedeeld"}
            chevron={!!m.pos}
            last={i === members.length - 1}
            onPress={() => {
              if (!m.pos) return;
              a.flyTo([m.pos.lon, m.pos.lat], 15);
              a.snapSheet("peek");
            }}
          />
        ))}
      </Group>

      <SectionTitle>Dagplanning</SectionTitle>
      {fs.plan.length ? (
        <Group>
          {fs.plan.map((p, i) => (
            <View key={p.id} style={styles.planRow}>
              <Pressable
                onPress={() => {
                  haptic.selection();
                  f.togglePlan(p.id);
                }}
                style={styles.checkHit}
                accessibilityRole="checkbox"
                accessibilityState={{ checked: p.done }}
                accessibilityLabel={p.label}
              >
                <View
                  style={[
                    curve,
                    styles.check,
                    {
                      borderColor: p.done ? c.ok : c.ink3,
                      backgroundColor: p.done ? c.ok : "transparent",
                    },
                  ]}
                >
                  {p.done ? <IconCheck size={14} color={c.primaryText} /> : null}
                </View>
              </Pressable>
              <Pressable
                style={{ flex: 1, paddingVertical: 8 }}
                onPress={() => {
                  a.flyTo([p.lon, p.lat], 15);
                  a.snapSheet("peek");
                }}
              >
                <Text style={[styles.planTitle, { color: p.done ? c.ink3 : c.ink }, p.done && styles.planDone]}>{p.label}</Text>
                <Text style={[styles.planSub, { color: c.ink3 }]}>van {nameOf(p.by)}</Text>
              </Pressable>
              <Button kind="quiet" label="Weg" onPress={() => f.removePlan(p.id)} />
              {i < fs.plan.length - 1 ? <View pointerEvents="none" style={[styles.planDivider, { backgroundColor: c.line }]} /> : null}
            </View>
          ))}
        </Group>
      ) : (
        <Fine>Nog niets gepland. Zet pistes of liften erop met “Op de dagplanning”.</Fine>
      )}

      <SectionTitle>Instellingen</SectionTitle>
      <Card style={styles.switchRow}>
        <Text style={[styles.switchText, { color: c.ink }]}>Deel mijn locatie met de familie zolang de app open is</Text>
        <Switch value={f.shareLocation} onValueChange={f.setShareLocation} trackColor={{ false: c.track, true: c.ok }} />
      </Card>
      <Fine>Meldingen werken in deze versie nog niet: daarvoor is een betaald Apple-ontwikkelaarsaccount nodig. Kijk daarom af en toe in dit scherm.</Fine>
      <Button
        kind="danger"
        label="Groep verlaten"
        style={{ marginTop: 14 }}
        onPress={() =>
          Alert.alert("Groep verlaten?", "Je kunt later opnieuw meedoen met de code.", [
            { text: "Annuleer", style: "cancel" },
            { text: "Verlaten", style: "destructive", onPress: () => void f.leave() },
          ])
        }
      />
    </View>
  );
}

const styles = StyleSheet.create({
  headRow: { flexDirection: "row", alignItems: "flex-start", justifyContent: "space-between", gap: 12 },
  headActions: { flexDirection: "row", alignItems: "center", gap: 8 },
  intro: { fontSize: 15, fontWeight: "600" },
  label: { fontSize: 13, fontWeight: "700", marginTop: 6, marginBottom: 6, paddingHorizontal: 4 },
  input: { height: 48, borderRadius: R.button, borderWidth: StyleSheet.hairlineWidth, paddingHorizontal: 14, fontSize: 17 },
  code: { fontWeight: "800", letterSpacing: 2 },
  avatar: { width: 36, height: 36, borderRadius: 18, alignItems: "center", justifyContent: "center", borderWidth: 2 },
  avatarText: { color: "#fff", fontWeight: "800", fontSize: 15 },
  meetTitle: { fontSize: 17, fontWeight: "800", fontVariant: ["tabular-nums"] },
  meetSub: { fontSize: 14 },
  planRow: { flexDirection: "row", alignItems: "center", gap: 4, paddingLeft: 4, paddingRight: 4, minHeight: 54 },
  checkHit: { width: 44, height: 44, alignItems: "center", justifyContent: "center" },
  check: { width: 26, height: 26, borderRadius: 8, borderWidth: 2, alignItems: "center", justifyContent: "center" },
  planTitle: { fontSize: 16, fontWeight: "600" },
  planDone: { textDecorationLine: "line-through" },
  planSub: { fontSize: 13, marginTop: 1 },
  planDivider: { position: "absolute", bottom: 0, left: 52, right: 0, height: StyleSheet.hairlineWidth },
  switchRow: { flexDirection: "row", alignItems: "center", gap: 12 },
  switchText: { flex: 1, fontSize: 15, fontWeight: "600" },
});
