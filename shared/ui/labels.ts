// Gekopieerd uit Ski-app/src/ui/labels.ts — niet hier aanpassen, maar daar en opnieuw syncen.
import { DIFFICULTY_ORDER, PISTE_COLORS, difficultyStyle, type PisteColor } from "../difficulty";
import { countryName } from "../data/skiAreas";
import type { Difficulty, RunConvention, RunProps, SkiArea } from "../types";

/** Teksten en indelingen voor schermen, gedeeld door de web-app en de iPhone-app. */

export function areaPlace(a: SkiArea): string {
  return [countryName(a.c), a.r].filter(Boolean).join(", ");
}

/** Kilometers per pistekleur, samengevoegd volgens de conventie van het gebied. */
export function composition(a: SkiArea): { key: PisteColor; color: string; label: string; km: number }[] {
  const byColor = new Map<PisteColor, { key: PisteColor; color: string; label: string; km: number }>();
  for (const d of DIFFICULTY_ORDER) {
    const s = a.runs[d];
    if (!s || d === "other") continue;
    const st = difficultyStyle(d, a.rc);
    const cur = byColor.get(st.color);
    if (cur) cur.km += s[1];
    else byColor.set(st.color, { key: st.color, color: PISTE_COLORS[st.color], label: colorName(st.color, a.rc), km: s[1] });
  }
  return [...byColor.values()].filter((c) => c.km >= 0.1);
}

export function colorName(color: PisteColor, rc: RunConvention): string {
  if (color === "orange") return rc === "e" ? "Skiroute" : "Off-piste";
  return { green: "Groen", blue: "Blauw", red: "Rood", black: "Zwart", grey: "Overig" }[color];
}

const ADJECTIVE: Record<string, string> = { green: "Groene", blue: "Blauwe", red: "Rode", black: "Zwarte" };

export function runKind(p: Pick<RunProps, "pisteType" | "difficulty">, rc: RunConvention): string {
  switch (p.pisteType) {
    case "snow_park":
      return "Funpark";
    case "nordic":
      return "Langlaufloipe";
    case "sled":
      return "Rodelbaan";
    case "skitour":
      return "Toerskiroute";
    case "connection":
      return "Verbindingsweg";
  }
  const d = p.difficulty as Difficulty | "unknown";
  if (d === "unknown") return "Piste, moeilijkheid onbekend";
  const st = difficultyStyle(d, rc);
  if (d === "freeride" || d === "extreme") return rc === "e" ? "Skiroute, niet geprepareerd" : "Off-piste terrein";
  if (rc === "n" && d === "expert") return "Dubbel zwarte piste";
  if (d === "expert") return "Zwarte piste, zeer steil";
  return ADJECTIVE[st.color] ? `${ADJECTIVE[st.color]} piste` : "Piste";
}
