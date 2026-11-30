import { useMemo, useState } from "react";
import { Alert, Pressable, StyleSheet, Switch, Text, TextInput, View } from "react-native";
import Svg, { Path } from "react-native-svg";
import { distanceMeters } from "../../shared/data/elevation";
import { describeNear } from "../../shared/share";
import * as fmt from "../../shared/ui/format";
import { ago } from "../family/api";
import { useFamily } from "../family/FamilyProvider";
import { useLandmarks } from "../family/landmarks";
import { useApp } from "../state";
import { C } from "../theme";
import { Button, Card, Fine, Notice, Row, SectionTitle, Title } from "../ui/kit";
import { CloseButton } from "./Area";

export function FamilyHead() {
  const f = useFamily();
  const members = f.state?.members ?? [];
  return (
    <View style={styles.headRow}>
      <Title sub={f.state ? `Code ${f.state.group.code} · ${members.length} ${members.length === 1 ? "lid" : "leden"}` : "Samen op de kaart, met ontmoetingspunt en dagplanning"}>
        {f.state?.group.name ?? "Familie"}
      </Title>
      <CloseButton onPress={() => f.setOpen(false)} label="Familie sluiten" />
    </View>
  );
}

function Setup() {
  const f = useFamily();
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
        <Text style={styles.intro}>• Zie elkaar live op de kaart</Text>
        <Text style={styles.intro}>• Spreek een ontmoetingspunt af</Text>
        <Text style={styles.intro}>• Maak samen een dagplanning</Text>
      </Card>
      <Text style={styles.label}>Jouw naam</Text>
      <TextInput value={name} onChangeText={setName} placeholder="Bijv. Lisa" placeholderTextColor={C.ink3} style={styles.input} maxLength={30} testID="family-name" />
      <SectionTitle>Meedoen met een groep</SectionTitle>
      <View style={{ flexDirection: "row", gap: 8 }}>
        <TextInput
          value={code}
          onChangeText={setCode}
          placeholder="K7P-4QX"
          placeholderTextColor={C.ink3}
          autoCapitalize="characters"
          autoCorrect={false}
          style={[styles.input, styles.code, { flex: 1 }]}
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
  return (
    <View style={[styles.avatar, { backgroundColor: color, opacity: faded ? 0.45 : 1 }]}>
      <Text style={styles.avatarText}>{name.trim().charAt(0).toUpperCase() || "?"}</Text>
    </View>
  );
}

export function FamilyBody() {
  const f = useFamily();
  const { s, a } = useApp();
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
  if (!fs) return <Notice busy>Familie laden…</Notice>;
  const nameOf = (id: string) => fs.members.find((m) => m.id === id)?.name ?? "iemand";

  return (
    <View>
      {f.error ? <Notice>{f.error}</Notice> : null}
      <Button label="Nodig uit" onPress={f.invite} testID="family-invite" />

      <SectionTitle>Ontmoetingspunt</SectionTitle>
      {fs.meet ? (
        <Card style={{ backgroundColor: "#fdf1f2", borderColor: "#f3c9ce", gap: 10 }}>
          <Text style={styles.meetTitle}>Verzamelen om {fs.meet.time}</Text>
          <Text style={styles.meetSub}>
            {fs.meet.name} · gezet door {nameOf(fs.meet.by)}
          </Text>
          <View style={{ flexDirection: "row", gap: 8 }}>
            <Button
              label="Route hierheen"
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
      {members.map((m) => (
        <Row
          key={m.id}
          left={<Avatar name={m.name} color={m.color} faded={!m.where} />}
          title={`${m.name}${m.you ? " (jij)" : ""}`}
          sub={m.where ? `${m.where}${m.pos ? ` · ${ago(m.pos.ts)}` : ""}` : "Locatie nog niet gedeeld"}
          onPress={() => {
            if (!m.pos) return;
            a.flyTo([m.pos.lon, m.pos.lat], 15);
            a.snapSheet("peek");
          }}
        />
      ))}

      <SectionTitle>Dagplanning</SectionTitle>
      {fs.plan.length ? (
        fs.plan.map((p) => (
          <View key={p.id} style={styles.planRow}>
            <Pressable onPress={() => f.togglePlan(p.id)} style={[styles.check, p.done && styles.checkOn]} accessibilityRole="checkbox" accessibilityState={{ checked: p.done }}>
              {p.done ? (
                <Svg width={16} height={16} viewBox="0 0 24 24">
                  <Path d="M5 12.5 9.5 17 19 7.5" stroke="#fff" strokeWidth={3} fill="none" strokeLinecap="round" />
                </Svg>
              ) : null}
            </Pressable>
            <Pressable
              style={{ flex: 1 }}
              onPress={() => {
                a.flyTo([p.lon, p.lat], 15);
                a.snapSheet("peek");
              }}
            >
              <Text style={[styles.planTitle, p.done && styles.planDone]}>{p.label}</Text>
              <Text style={styles.planSub}>van {nameOf(p.by)}</Text>
            </Pressable>
            <Button kind="quiet" label="Weg" onPress={() => f.removePlan(p.id)} />
          </View>
        ))
      ) : (
        <Fine>Nog niets gepland. Zet pistes of liften erop met “Op de dagplanning”.</Fine>
      )}

      <SectionTitle>Instellingen</SectionTitle>
      <Card style={styles.switchRow}>
        <Text style={styles.switchText}>Deel mijn locatie met de familie zolang de app open is</Text>
        <Switch value={f.shareLocation} onValueChange={f.setShareLocation} trackColor={{ true: C.ok }} />
      </Card>
      <Fine>Meldingen werken in deze versie nog niet: daarvoor is een betaald Apple-ontwikkelaarsaccount nodig. Kijk daarom af en toe in dit scherm.</Fine>
      <Button
        kind="danger"
        label="Groep verlaten"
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
  intro: { fontSize: 15, fontWeight: "600", color: C.ink2 },
  label: { fontSize: 13, fontWeight: "700", color: C.ink2, marginTop: 6, marginBottom: 6 },
  input: { height: 48, borderRadius: 12, borderWidth: 1, borderColor: C.line, backgroundColor: C.surface, paddingHorizontal: 12, fontSize: 17, color: C.ink },
  code: { fontWeight: "800", letterSpacing: 2 },
  avatar: { width: 36, height: 36, borderRadius: 18, alignItems: "center", justifyContent: "center", borderWidth: 3, borderColor: "#fff" },
  avatarText: { color: "#fff", fontWeight: "800", fontSize: 15 },
  meetTitle: { fontSize: 17, fontWeight: "800", color: C.ink },
  meetSub: { fontSize: 14, color: C.ink2 },
  planRow: { flexDirection: "row", alignItems: "center", gap: 10, paddingVertical: 8, borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: C.line },
  check: { width: 28, height: 28, borderRadius: 9, borderWidth: 2, borderColor: "#b5c3d2", alignItems: "center", justifyContent: "center" },
  checkOn: { backgroundColor: C.ok, borderColor: C.ok },
  planTitle: { fontSize: 16, fontWeight: "600", color: C.ink },
  planDone: { textDecorationLine: "line-through", color: C.ink3 },
  planSub: { fontSize: 13, color: C.ink3 },
  switchRow: { flexDirection: "row", alignItems: "center", gap: 12 },
  switchText: { flex: 1, fontSize: 15, fontWeight: "600", color: C.ink },
});
