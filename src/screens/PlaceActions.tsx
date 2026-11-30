import { useState } from "react";
import { Pressable, Share, StyleSheet, Text, View } from "react-native";
import { sharedLink, suggestedMeetTime } from "../../shared/share";
import { useFamily } from "../family/FamilyProvider";
import { useApp } from "../state";
import { C, WEB_BASE } from "../theme";
import { Button, Card } from "../ui/kit";

export interface Place {
  name: string;
  lon: number;
  lat: number;
  kind: string;
}

/** Vijf snelle tijden vanaf nu, elk half uur. */
function quickTimes(now = new Date()): string[] {
  const first = suggestedMeetTime(now);
  const [h, m] = first.split(":").map(Number);
  return Array.from({ length: 5 }, (_, i) => {
    const t = h * 60 + m + i * 30;
    return `${String(Math.floor(t / 60) % 24).padStart(2, "0")}:${String(t % 60).padStart(2, "0")}`;
  });
}

/** Ontmoetingspunt, dagplanning en delen bij een piste, lift of punt. */
export function PlaceActions({ place }: { place: Place | null }) {
  const { s } = useApp();
  const f = useFamily();
  const [meet, setMeet] = useState(false);
  const [time, setTime] = useState(suggestedMeetTime());
  const [done, setDone] = useState<string | null>(null);
  if (!place) return null;
  const inGroup = !!f.state;
  const area = s.area?.id;

  const share = () =>
    Share.share({ message: `${place.name} (${s.area?.n ?? "Skikaart"}): ${sharedLink(WEB_BASE, { kind: "plek", lon: place.lon, lat: place.lat, name: place.name, area })}` });

  return (
    <View style={{ marginBottom: 12 }}>
      <View style={styles.row}>
        <Button kind="secondary" label="Ontmoetingspunt" onPress={() => setMeet(!meet)} style={{ flex: 1 }} />
        <Button kind="secondary" label="Deel" onPress={share} style={{ flex: 1 }} />
      </View>
      {inGroup ? (
        <Button
          kind="secondary"
          label="Op de dagplanning"
          style={{ marginTop: 8 }}
          onPress={async () => {
            if (await f.addPlan({ label: place.name, kind: place.kind, lon: place.lon, lat: place.lat, area })) setDone(`${place.name} staat op de dagplanning.`);
          }}
        />
      ) : null}
      {done ? <Text style={styles.done}>{done}</Text> : null}
      {meet ? (
        <Card style={{ marginTop: 10 }}>
          <Text style={styles.label}>Verzamelen om</Text>
          <View style={styles.times}>
            {quickTimes().map((t) => (
              <Pressable key={t} onPress={() => setTime(t)} style={[styles.time, time === t && styles.timeOn]}>
                <Text style={[styles.timeText, time === t && { color: "#fff" }]}>{t}</Text>
              </Pressable>
            ))}
          </View>
          {inGroup ? (
            <Button
              label="Zet voor de familie"
              onPress={async () => {
                if (await f.setMeet({ name: place.name, lon: place.lon, lat: place.lat, time, area })) {
                  setMeet(false);
                  setDone(`Ontmoetingspunt om ${time} staat bij de familie.`);
                }
              }}
              style={{ marginBottom: 8 }}
            />
          ) : null}
          <Button
            kind={inGroup ? "secondary" : "primary"}
            label="Deel via WhatsApp of Berichten"
            onPress={() =>
              Share.share({
                message: `Verzamelen om ${time} bij ${place.name} (${s.area?.n ?? ""}). Hier zie je je route en hoe laat je moet vertrekken: ${sharedLink(WEB_BASE, {
                  kind: "ontmoet",
                  lon: place.lon,
                  lat: place.lat,
                  name: place.name,
                  time,
                  area,
                })}`,
              })
            }
          />
        </Card>
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({
  row: { flexDirection: "row", gap: 8 },
  done: { marginTop: 8, color: C.ok, fontWeight: "600" },
  label: { fontSize: 13, fontWeight: "700", color: C.ink2, marginBottom: 8 },
  times: { flexDirection: "row", flexWrap: "wrap", gap: 8, marginBottom: 12 },
  time: { paddingHorizontal: 14, height: 40, borderRadius: 12, backgroundColor: C.paper, borderWidth: 1, borderColor: C.line, justifyContent: "center" },
  timeOn: { backgroundColor: C.ink, borderColor: C.ink },
  timeText: { fontSize: 16, fontWeight: "700", color: C.ink, fontVariant: ["tabular-nums"] },
});
