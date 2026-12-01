import * as Location from "expo-location";
import { useState } from "react";
import { Alert, Share } from "react-native";
import { describeNear, sharedLink } from "../../shared/share";
import { elevationSampler } from "../data/dem";
import * as famApi from "../family/api";
import { useFamily } from "../family/FamilyProvider";
import { useLandmarks } from "../family/landmarks";
import { useApp } from "../state";
import { useTheme, WEB_BASE } from "../theme";
import { IconLocate } from "../ui/icons";
import { Button } from "../ui/kit";

/** "Waar ben ik?": je plek in woorden ("Ik ben op rode piste 14, op 2.270 m") delen. */
export function WhereButton() {
  const { s, a } = useApp();
  const { c } = useTheme();
  const f = useFamily();
  const marks = useLandmarks();
  const [busy, setBusy] = useState(false);
  const run = async () => {
    setBusy(true);
    try {
      const perm = await Location.requestForegroundPermissionsAsync();
      if (perm.status !== "granted") return Alert.alert("Geen locatie", "Zet locatie aan voor de Skikaart in Instellingen.");
      const p = await Location.getCurrentPositionAsync({ accuracy: Location.Accuracy.High });
      const pos: [number, number] = [p.coords.longitude, p.coords.latitude];
      a.setUserPos(pos);
      a.flyTo(pos, 15);
      const desc = marks ? describeNear(pos[0], pos[1], marks) : null;
      let ele: number | null = null;
      try {
        ele = Math.round(await elevationSampler.elevation(pos[0], pos[1]));
      } catch {
        /* zonder hoogte */
      }
      const where = desc ?? (s.area ? `in ${s.area.n}` : "hier");
      const text = `Ik ben ${where}${ele !== null ? `, op ${ele.toLocaleString("nl-NL")} m` : ""}.`;
      const url = sharedLink(WEB_BASE, { kind: "waar", lon: pos[0], lat: pos[1], name: desc ? desc.replace(/^(bij|op) /, "") : "Hier", area: s.area?.id });
      if (f.creds) famApi.shareLocation(f.creds, { text, lon: pos[0], lat: pos[1], area: s.area?.id }).catch(() => {});
      await Share.share({ message: `${text} ${url}` });
    } catch {
      Alert.alert("Locatie bepalen lukte niet");
    } finally {
      setBusy(false);
    }
  };
  return (
    <Button
      kind="secondary"
      label={busy ? "Zoeken…" : "Waar ben ik?"}
      icon={<IconLocate size={16} color={c.focus} />}
      onPress={run}
      disabled={busy}
      style={{ flex: 1 }}
    />
  );
}
