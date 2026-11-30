import { describe, expect, it } from "vitest";
import { analyzeDay, type TrackPoint } from "./stats";

/** Lijn van (lon0,lat0,h0) naar (lon1,lat1,h1) in `secs` seconden, een punt per 5 s. */
function leg(t0: number, from: [number, number, number], to: [number, number, number], secs: number): TrackPoint[] {
  const out: TrackPoint[] = [];
  const n = Math.round(secs / 5);
  for (let i = 0; i <= n; i++) {
    const f = i / n;
    out.push([t0 + i * 5000, from[0] + (to[0] - from[0]) * f, from[1] + (to[1] - from[1]) * f, from[2] + (to[2] - from[2]) * f, null, 5]);
  }
  return out;
}

describe("analyzeDay", () => {
  // Lift 6 min omhoog (400 m), even wachten, 4 min afdaling (400 m omlaag, ±1,7 km), twee keer.
  const day: TrackPoint[] = [];
  let t = Date.UTC(2026, 1, 10, 9);
  const bottom: [number, number, number] = [10.3, 46.96, 1800];
  const top: [number, number, number] = [10.3, 46.975, 2200];
  for (let r = 0; r < 2; r++) {
    day.push(...leg(t, bottom, top, 360));
    t += 365_000;
    day.push(...leg(t, top, top, 120)); // stilstaan bovenaan
    t += 125_000;
    // Afdaling met een bocht via het midden, terug naar het dalstation.
    day.push(...leg(t, top, [10.31, 46.967, 2000], 120));
    t += 125_000;
    day.push(...leg(t, [10.31, 46.967, 2000], bottom, 120));
    t += 125_000;
    day.push(...leg(t, bottom, bottom, 90));
    t += 95_000;
  }

  it("telt afdalingen en liftritten", () => {
    const s = analyzeDay(day);
    expect(s.runs).toHaveLength(2);
    expect(s.lifts).toHaveLength(2);
  });

  it("rekent kilometers, hoogtemeters en topsnelheid", () => {
    const s = analyzeDay(day);
    // Elke afdaling ±2,3 km met een bocht, 400 m omlaag.
    expect(s.skiMeters).toBeGreaterThan(4000);
    expect(s.skiMeters).toBeLessThan(5000);
    expect(s.vertical).toBeGreaterThan(650);
    expect(s.vertical).toBeLessThan(820);
    // ±2,3 km in 4 min ≈ 9,5 m/s.
    expect(s.topSpeed).toBeGreaterThan(6);
    expect(s.topSpeed).toBeLessThan(12);
    expect(s.maxAlt).toBeCloseTo(2200, 0);
  });

  it("negeert een GPS-sprong en onnauwkeurige punten", () => {
    const noisy = [...day];
    noisy.splice(30, 0, [noisy[29][0] + 1000, 11.5, 47.5, 2000, null, 5]); // 100 km verderop
    noisy.splice(40, 0, [noisy[39][0] + 1000, 10.4, 46.9, 1000, null, 300]); // slechte meting
    const s = analyzeDay(noisy);
    expect(s.runs).toHaveLength(2);
    expect(s.topSpeed).toBeLessThan(12);
  });

  it("geeft lege statistieken bij te weinig punten", () => {
    expect(analyzeDay([]).runs).toEqual([]);
  });
});
