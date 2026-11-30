// Gekopieerd uit Ski-app/src/ui/profileShape.ts — niet hier aanpassen, maar daar en opnieuw syncen.
import type { ProfileSeries } from "../data/elevation";

/**
 * Vorm van het hoogteprofiel: steilheidsklassen en schaal. Gedeeld door de web-app
 * (views.ts) en de iPhone-app, zodat beide dezelfde grafiek tekenen.
 */

export const STEEPNESS = [
  { max: 15, label: "tot 15%", fill: "#dfe7f0" },
  { max: 30, label: "15–30%", fill: "#a7bbd3" },
  { max: 45, label: "30–45%", fill: "#6a88ad" },
  { max: Infinity, label: "vanaf 45%", fill: "#2c4a70" },
] as const;

export const steepClass = (g: number) => STEEPNESS.findIndex((c) => g < c.max);

export const PROFILE = { w: 340, h: 136, l: 42, r: 10, t: 10, b: 24 } as const;

export function niceStep(range: number): number {
  for (const s of [25, 50, 100, 200, 250, 500]) if (range / s <= 4) return s;
  return 1000;
}

/** [begin, eind]-indexen van de doorlopende stukken van een profiel. */
export function profileSegments(n: number, breaks: number[]): [number, number][] {
  const starts = [0, ...breaks.filter((b) => b > 0 && b < n)];
  return starts.map((b, k) => [b, (starts[k + 1] ?? n) - 1] as [number, number]).filter(([i, j]) => j > i);
}

/** Korter dan dit (m) en een steilheidsklasse telt niet als eigen stuk: dat is ruis van het hoogtemodel. */
export const MIN_STEEP_RUN = 60;

/**
 * Stukken met dezelfde steilheidsklasse tussen index i en j. Hele korte stukjes krijgen de
 * klasse van hun buren, zodat er geen dunne streepjes in de grafiek komen.
 */
export function steepRuns(series: Pick<ProfileSeries, "distances" | "gradients">, i: number, j: number): { c: number; i: number; j: number }[] {
  const d = series.distances;
  const runs: { c: number; i: number; j: number }[] = [];
  for (let k = i; k < j; k++) {
    const c = steepClass(series.gradients[k]);
    const prev = runs[runs.length - 1];
    if (prev && prev.c === c) prev.j = k + 1;
    else runs.push({ c, i: k, j: k + 1 });
  }
  // Korte stukjes opgaan in het langste buurstuk, tot er niets meer verandert.
  for (let changed = true; changed && runs.length > 1; ) {
    changed = false;
    for (let k = 0; k < runs.length; k++) {
      const r = runs[k];
      if (d[r.j] - d[r.i] >= MIN_STEEP_RUN) continue;
      const left = runs[k - 1];
      const right = runs[k + 1];
      const into = !left ? right : !right ? left : d[left.j] - d[left.i] >= d[right.j] - d[right.i] ? left : right;
      if (into === left) left.j = r.j;
      else right.i = r.i;
      runs.splice(k, 1);
      changed = true;
      break;
    }
  }
  // Buren met dezelfde klasse samenvoegen.
  return runs.reduce<{ c: number; i: number; j: number }[]>((out, r) => {
    const prev = out[out.length - 1];
    if (prev && prev.c === r.c) prev.j = r.j;
    else out.push({ ...r });
    return out;
  }, []);
}
