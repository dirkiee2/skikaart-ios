import { useEffect, useState } from "react";
import { Alert, Pressable, StyleSheet, Text, View } from "react-native";
import {
  estimateMB,
  isOfflineFull,
  listOffline,
  offlineIssues,
  removeAreaOffline,
  retryOfflineMissing,
  saveAreaOffline,
  type OfflineProgress,
  type OfflineRecord,
} from "../data/offline";
import { useApp } from "../state";
import { C } from "../theme";

const dateNl = (ts: number) => new Date(ts).toLocaleDateString("nl-NL", { day: "numeric", month: "long" });
const mb = (bytes: number) => `${Math.max(1, Math.round(bytes / 1048576))} MB`;

/** Kaartje "Offline": bewaar het hele gebied, met voortgang; later bijwerken, aanvullen of verwijderen. */
export function OfflineCard() {
  const { s } = useApp();
  const area = s.area!;
  const [rec, setRec] = useState<OfflineRecord | null>(null);
  const [progress, setProgress] = useState<OfflineProgress | null>(null);
  const [mode, setMode] = useState<"full" | "missing">("full");
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let alive = true;
    setRec(null);
    setProgress(null);
    setError(null);
    listOffline().then((all) => alive && setRec(all[area.id] ?? null));
    return () => {
      alive = false;
    };
  }, [area.id]);

  const runSave = (onlyMissing: boolean) => {
    const hadValid = rec?.complete ? rec : null;
    setMode(onlyMissing ? "missing" : "full");
    setError(null);
    setProgress({ phase: "data", percent: 0, bytes: 0 });
    const task = onlyMissing ? retryOfflineMissing(area, setProgress) : saveAreaOffline(area, setProgress);
    task.then(
      (r) => {
        setRec(r);
        setProgress(null);
      },
      (err: Error) => {
        setProgress(null);
        if (hadValid) {
          setError(`Bijwerken is niet gelukt (${err.message}). Je eerder bewaarde versie van ${dateNl(hadValid.savedAt)} blijft gewoon werken.`);
        } else {
          setError(`Bewaren is niet helemaal gelukt (${err.message}). Probeer het opnieuw met een goede verbinding.`);
        }
      },
    );
  };

  const issues = offlineIssues(rec);
  const isFull = isOfflineFull(rec);
  const isPartial = !!rec?.complete && issues.length > 0;

  const onPress = () => {
    if (progress) return;
    if (isPartial && rec) {
      Alert.alert(
        `${area.n} is gedeeltelijk offline bewaard`,
        `Kaart en pistes staan op je toestel (${mb(rec.bytes)}), maar ${issues.join(" en ")} misten. Je kunt alleen de ontbrekende delen opnieuw ophalen.`,
        [
          { text: "Ontbrekende delen opnieuw", onPress: () => runSave(true) },
          { text: "Alles bijwerken", onPress: () => runSave(false) },
          {
            text: "Verwijderen",
            style: "destructive",
            onPress: () => removeAreaOffline(area.id).then(() => setRec(null)),
          },
          { text: "Sluiten", style: "cancel" },
        ],
      );
    } else if (isFull && rec) {
      Alert.alert(`${area.n} is offline bewaard`, `Op ${dateNl(rec.savedAt)}, ${mb(rec.bytes)} (kaart, pistes, plekken en hoogtes).`, [
        { text: "Bijwerken", onPress: () => runSave(false) },
        {
          text: "Verwijderen",
          style: "destructive",
          onPress: () => removeAreaOffline(area.id).then(() => setRec(null)),
        },
        { text: "Sluiten", style: "cancel" },
      ]);
    } else {
      Alert.alert(`${area.n} offline bewaren?`, `Kaart, reliëf, pistes, liften, plekken en hoogtes. Ongeveer ${estimateMB(area)} MB; doe dit op wifi.`, [
        { text: "Annuleer", style: "cancel" },
        { text: "Bewaren", onPress: () => runSave(false) },
      ]);
    }
  };

  let title: string;
  let sub: string;
  if (progress) {
    if (mode === "missing") {
      title = `Ontbrekende gegevens ophalen… ${progress.percent}%`;
      sub = "Kaart blijft bewaard; laat de app even open.";
    } else {
      title = progress.phase === "data" ? `Pistes en hoogtes… ${progress.percent}%` : `Kaart downloaden… ${progress.percent}%`;
      sub = progress.phase === "map" && progress.bytes ? `${mb(progress.bytes)} binnen. Laat de app open.` : "Laat de app open.";
    }
  } else if (isPartial && rec) {
    title = "Gedeeltelijk offline bewaard";
    sub = `Kaart en pistes staan erop; ${issues.join(" en ")} misten · tik om aan te vullen`;
  } else if (isFull && rec) {
    title = "Offline bewaard";
    sub = `Op ${dateNl(rec.savedAt)} · ${mb(rec.bytes)} · kaart, pistes, plekken en hoogtes`;
  } else {
    title = "Bewaar voor offline";
    sub = `Voor op de berg zonder bereik · ±${estimateMB(area)} MB`;
  }

  const pct = progress
    ? mode === "missing"
      ? progress.percent
      : progress.phase === "data"
        ? progress.percent * 0.15
        : 15 + progress.percent * 0.85
    : 0;

  return (
    <View style={{ marginBottom: 12 }}>
      <Pressable
        onPress={onPress}
        accessibilityRole="button"
        style={[styles.card, isFull && !progress && styles.saved, isPartial && !progress && styles.partial]}
        testID="offline-save"
      >
        <Text style={[styles.icon, isPartial && !progress && styles.iconWarn]}>
          {isFull && !progress ? "✓" : isPartial && !progress ? "!" : "↓"}
        </Text>
        <View style={{ flex: 1 }}>
          <Text style={styles.title}>{title}</Text>
          <Text style={styles.sub}>{sub}</Text>
          {progress ? (
            <View style={styles.track}>
              <View style={[styles.bar, { width: `${Math.min(100, pct)}%` }]} />
            </View>
          ) : null}
        </View>
      </Pressable>
      {error ? (
        <View style={styles.errorRow}>
          <Text style={styles.error}>{error}</Text>
          <Pressable
            onPress={() => runSave(isPartial)}
            accessibilityRole="button"
            style={styles.retryBtn}
            testID="offline-retry"
          >
            <Text style={styles.retryText}>Opnieuw</Text>
          </Pressable>
        </View>
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({
  card: { flexDirection: "row", alignItems: "center", gap: 12, padding: 12, borderRadius: 14, backgroundColor: C.surface, borderWidth: 1, borderColor: C.line },
  saved: { backgroundColor: C.okBg, borderColor: "#bfe3cb" },
  partial: { backgroundColor: C.warnBg, borderColor: "#f2cfa0" },
  icon: { width: 32, height: 32, borderRadius: 16, textAlign: "center", lineHeight: 32, fontSize: 18, fontWeight: "800", color: "#fff", backgroundColor: C.ink, overflow: "hidden" },
  iconWarn: { backgroundColor: C.warn },
  title: { fontSize: 15, fontWeight: "700", color: C.ink },
  sub: { fontSize: 13, color: C.ink3, marginTop: 1 },
  track: { height: 6, borderRadius: 3, backgroundColor: C.track, marginTop: 8, overflow: "hidden" },
  bar: { height: 6, backgroundColor: C.ink },
  errorRow: { flexDirection: "row", alignItems: "center", gap: 10, marginTop: 6 },
  error: { flex: 1, fontSize: 13, color: C.warn },
  retryBtn: { minHeight: 36, justifyContent: "center", paddingHorizontal: 12, borderRadius: 10, backgroundColor: C.warnBg },
  retryText: { fontSize: 13, fontWeight: "700", color: C.warn },
});
