import * as Location from "expo-location";
import { useMemo, useState } from "react";
import { StyleSheet, Text, View } from "react-native";
import { distanceMeters } from "../../shared/data/elevation";
import { nearestArea } from "../../shared/data/skiAreas";
import type { SkiArea } from "../../shared/types";
import * as fmt from "../../shared/ui/format";
import { areaPlace, composition } from "../../shared/ui/labels";
import { useApp } from "../state";
import { useTheme } from "../theme";
import { IconLocate } from "../ui/icons";
import { Button, Fine, Group, Notice, Row, SectionTitle, Title } from "../ui/kit";
import { SkeletonList } from "../ui/Skeleton";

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

export function AreaRow({
  area,
  sub,
  mix,
  last,
  onPress,
}: {
  area: SkiArea;
  sub?: string;
  mix?: boolean;
  last?: boolean;
  onPress: () => void;
}) {
  const { c } = useTheme();
  return (
    <Row
      testID={`area-${area.id}`}
      title={area.n}
      sub={sub ?? areaPlace(area)}
      below={mix ? <MixBar area={area} height={4} /> : undefined}
      chevron
      last={last}
      onPress={onPress}
      right={<Text style={[styles.km, { color: c.ink2 }]}>{fmt.km(area.km)}</Text>}
    />
  );
}

export function WelcomeHead() {
  return <Title sub="Zoek een skigebied of tik op een stip op de kaart.">Waar ga je skiën?</Title>;
}

export function WelcomeBody() {
  const { s, a } = useApp();
  const { c } = useTheme();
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
  if (!s.index) return <SkeletonList rows={6} />;
  return (
    <View>
      <Button
        label={near.status === "busy" ? "Locatie zoeken…" : "Skigebieden bij mij in de buurt"}
        kind="secondary"
        icon={<IconLocate size={16} color={c.focus} />}
        onPress={locate}
        disabled={near.status === "busy"}
        testID="locate-near"
      />
      {near.msg ? <Fine>{near.msg}</Fine> : null}
      {nearby.length ? (
        <>
          <SectionTitle>Dichtbij</SectionTitle>
          <Group>
            {nearby.map(({ area, km }, i) => (
              <AreaRow
                key={area.id}
                area={area}
                sub={`${fmt.distance(km * 1000)} · ${areaPlace(area)}`}
                last={i === nearby.length - 1}
                onPress={() => a.openArea(area)}
              />
            ))}
          </Group>
        </>
      ) : null}
      <SectionTitle>Grootste skigebieden</SectionTitle>
      <Group>
        {biggest.map((area, i) => (
          <AreaRow key={area.id} area={area} mix last={i === biggest.length - 1} onPress={() => a.openArea(area)} />
        ))}
      </Group>
      <Fine>Kaartgegevens © OpenStreetMap-bijdragers, OpenSkiMap.org en OpenFreeMap.</Fine>
    </View>
  );
}

const styles = StyleSheet.create({
  km: { fontSize: 15, fontWeight: "700", fontVariant: ["tabular-nums"] },
});
