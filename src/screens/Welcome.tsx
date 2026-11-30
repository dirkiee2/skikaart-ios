import * as Location from "expo-location";
import { useMemo, useState } from "react";
import { StyleSheet, Text, View } from "react-native";
import { nearestArea } from "../../shared/data/skiAreas";
import { distanceMeters } from "../../shared/data/elevation";
import { areaPlace, composition } from "../../shared/ui/labels";
import * as fmt from "../../shared/ui/format";
import type { SkiArea } from "../../shared/types";
import { useApp } from "../state";
import { C } from "../theme";
import { IconLocate } from "../ui/icons";
import { Button, Fine, Notice, Row, SectionTitle, Title } from "../ui/kit";

export function MixBar({ area, height = 6 }: { area: SkiArea; height?: number }) {
  const comp = composition(area);
  const total = comp.reduce((s, c) => s + c.km, 0) || 1;
  return (
    <View style={{ flexDirection: "row", height, borderRadius: height / 2, overflow: "hidden", gap: 2 }}>
      {comp.map((c) => (
        <View key={c.key} style={{ flex: c.km / total, backgroundColor: c.color }} />
      ))}
    </View>
  );
}

export function AreaRow({ area, sub, onPress }: { area: SkiArea; sub?: string; onPress: () => void }) {
  return (
    <Row
      testID={`area-${area.id}`}
      title={area.n}
      sub={sub ?? areaPlace(area)}
      onPress={onPress}
      right={<Text style={styles.km}>{fmt.km(area.km)}</Text>}
    />
  );
}

export function WelcomeHead() {
  return <Title sub="Zoek een skigebied of tik op een stip op de kaart.">Waar ga je skiën?</Title>;
}

export function WelcomeBody() {
  const { s, a } = useApp();
  const [near, setNear] = useState<{ status: "idle" | "busy" | "error"; msg?: string }>({ status: "idle" });
  const biggest = useMemo(() => (s.index ? [...s.index.areas].sort((x, y) => y.km - x.km).slice(0, 15) : []), [s.index]);
  const nearby = useMemo(() => {
    if (!s.index || !s.userPos) return [];
    const pos = s.userPos;
    return s.index.areas
      .map((area) => ({ area, km: distanceMeters(pos, area.p) / 1000 }))
      .sort((x, y) => x.km - y.km)
      .slice(0, 6);
  }, [s.index, s.userPos]);

  const locate = async () => {
    setNear({ status: "busy" });
    try {
      const perm = await Location.requestForegroundPermissionsAsync();
      if (perm.status !== "granted") return setNear({ status: "error", msg: "Geen toestemming voor je locatie. Zet die aan in Instellingen › Skikaart." });
      const p = await Location.getCurrentPositionAsync({ accuracy: Location.Accuracy.Balanced });
      const pos = [p.coords.longitude, p.coords.latitude];
      a.setUserPos(pos);
      setNear({ status: "idle" });
      const hit = s.index && nearestArea(s.index.areas, pos[0], pos[1]);
      if (hit?.inside) a.openArea(hit.area);
      else a.flyTo(pos, 8);
    } catch {
      setNear({ status: "error", msg: "Je locatie bepalen lukte niet." });
    }
  };

  if (s.indexError)
    return (
      <View>
        <Notice>{s.indexError}</Notice>
        <Button label="Opnieuw proberen" onPress={a.retryIndex} />
      </View>
    );
  if (!s.index) return <Notice busy>Skigebieden laden…</Notice>;
  return (
    <View>
      <Button
        label={near.status === "busy" ? "Locatie zoeken…" : "Skigebieden bij mij in de buurt"}
        kind="secondary"
        icon={<IconLocate size={16} />}
        onPress={locate}
        disabled={near.status === "busy"}
        testID="locate-near"
      />
      {near.msg ? <Fine>{near.msg}</Fine> : null}
      {nearby.length ? (
        <>
          <SectionTitle>Dichtbij</SectionTitle>
          {nearby.map(({ area, km }) => (
            <AreaRow key={area.id} area={area} sub={`${fmt.distance(km * 1000)} · ${areaPlace(area)}`} onPress={() => a.openArea(area)} />
          ))}
        </>
      ) : null}
      <SectionTitle>Grootste skigebieden</SectionTitle>
      {biggest.map((area) => (
        <View key={area.id}>
          <AreaRow area={area} onPress={() => a.openArea(area)} />
          <View style={{ marginTop: -10, marginBottom: 8 }}>
            <MixBar area={area} height={4} />
          </View>
        </View>
      ))}
      <Fine>Kaartgegevens © OpenStreetMap-bijdragers, OpenSkiMap.org en OpenFreeMap.</Fine>
    </View>
  );
}

const styles = StyleSheet.create({
  km: { fontSize: 16, fontWeight: "700", color: C.ink2, fontVariant: ["tabular-nums"] },
});
