import { useEffect, useState } from "react";
import { Alert, Pressable, StyleSheet, Text, View } from "react-native";
import { estimateMB, listOffline, removeAreaOffline, saveAreaOffline, type OfflineProgress, type OfflineRecord } from "../data/offline";
import { useApp } from "../state";
import { C } from "../theme";

const dateNl = (ts: number) => new Date(ts).toLocaleDateString("nl-NL", { day: "numeric", month: "long" });
const mb = (bytes: number) => `${Math.max(1, Math.round(bytes / 1048576))} MB`;

/** Kaartje "Offline": bewaar het hele gebied, met voortgang; later bijwerken of verwijderen. */
export function OfflineCard() {
  const { s } = useApp();
  const area = s.area!;
  const [rec, setRec] = useState<OfflineRecord | null>(null);
  const [progress, setProgress] = useState<OfflineProgress | null>(null);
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

  const start = () => {
    setError(null);
    setProgress({ phase: "data", percent: 0, bytes: 0 });
    saveAreaOffline(area, setProgress).then(
      (r) => {
        setRec(r);
        setProgress(null);
      },
      (err: Error) => {
        setProgress(null);
        setError(`Bewaren is niet helemaal gelukt (${err.message}). Probeer het opnieuw met een goede verbinding.`);
      },
    );
  };

  const onPress = () => {
    if (progress) return;
    if (rec?.complete) {
      Alert.alert(`${area.n} is offline bewaard`, `Op ${dateNl(rec.savedAt)}, ${mb(rec.bytes)}.`, [
        { text: "Bijwerken", onPress: start },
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
        { text: "Bewaren", onPress: start },
      ]);
    }
  };

  let title: string;
  let sub: string;
  if (progress) {
    title = progress.phase === "data" ? `Pistes en hoogtes… ${progress.percent}%` : `Kaart downloaden… ${progress.percent}%`;
    sub = progress.phase === "map" && progress.bytes ? `${mb(progress.bytes)} binnen. Laat de app open.` : "Laat de app open.";
  } else if (rec?.complete) {
    title = "Offline bewaard";
    sub = `Op ${dateNl(rec.savedAt)} · ${mb(rec.bytes)} · tik om bij te werken`;
  } else {
    title = "Bewaar voor offline";
    sub = `Voor op de berg zonder bereik · ±${estimateMB(area)} MB`;
  }
  const pct = progress ? (progress.phase === "data" ? progress.percent * 0.15 : 15 + progress.percent * 0.85) : 0;

  return (
    <View style={{ marginBottom: 12 }}>
      <Pressable onPress={onPress} style={[styles.card, rec?.complete && !progress && styles.saved]} testID="offline-save">
        <Text style={styles.icon}>{rec?.complete && !progress ? "✓" : "↓"}</Text>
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
      {error ? <Text style={styles.error}>{error}</Text> : null}
    </View>
  );
}

const styles = StyleSheet.create({
  card: { flexDirection: "row", alignItems: "center", gap: 12, padding: 12, borderRadius: 14, backgroundColor: C.surface, borderWidth: 1, borderColor: C.line },
  saved: { backgroundColor: C.okBg, borderColor: "#bfe3cb" },
  icon: { width: 32, height: 32, borderRadius: 16, textAlign: "center", lineHeight: 32, fontSize: 18, fontWeight: "800", color: "#fff", backgroundColor: C.ink, overflow: "hidden" },
  title: { fontSize: 15, fontWeight: "700", color: C.ink },
  sub: { fontSize: 13, color: C.ink3, marginTop: 1 },
  track: { height: 6, borderRadius: 3, backgroundColor: C.track, marginTop: 8, overflow: "hidden" },
  bar: { height: 6, backgroundColor: C.ink },
  error: { marginTop: 6, fontSize: 13, color: C.warn },
});
