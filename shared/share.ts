// Gekopieerd uit Ski-app/src/share.ts — niet hier aanpassen, maar daar en opnieuw syncen.
import { distanceMeters } from "./data/elevation";
import type { MaxDifficulty } from "./data/routing";

/**
 * Delen via WhatsApp, Berichten, ...: links die de app op de juiste plek openen. Alles staat
 * achter de # in de link, dus er gaat niets naar een server.
 */

export type SharedKind = "plek" | "waar" | "ontmoet";

export interface SharedPlace {
  kind: SharedKind;
  lon: number;
  lat: number;
  name: string;
  /** Skigebied-id, zodat de ontvanger meteen het juiste gebied krijgt. */
  area?: string;
  /** Tijd "HH:MM" (ontmoetingspunt). */
  time?: string;
}

export interface SharedRoute {
  kind: "route";
  from: { lon: number; lat: number; name: string };
  to: { lon: number; lat: number; name: string };
  area?: string;
  max?: MaxDifficulty;
}

export type Shared = SharedPlace | SharedRoute;

const coord = (lon: number, lat: number) => `${lon.toFixed(5)},${lat.toFixed(5)}`;

function parseCoord(s: string | null): { lon: number; lat: number } | null {
  if (!s) return null;
  const [lon, lat] = s.split(",").map(Number);
  if (!Number.isFinite(lon) || !Number.isFinite(lat) || Math.abs(lat) > 90 || Math.abs(lon) > 180) return null;
  return { lon, lat };
}

/** Maakt de link; `base` is het adres van de app (zonder #). */
export function sharedLink(base: string, s: Shared): string {
  const p = new URLSearchParams();
  if (s.kind === "route") {
    p.set("route", `${coord(s.from.lon, s.from.lat)};${coord(s.to.lon, s.to.lat)}`);
    p.set("van", s.from.name);
    p.set("naar", s.to.name);
    if (s.max) p.set("voorkeur", s.max);
  } else {
    p.set(s.kind, coord(s.lon, s.lat));
    p.set("naam", s.name);
    if (s.time) p.set("tijd", s.time);
  }
  if (s.area) p.set("gebied", s.area);
  return `${base}#${p.toString()}`;
}

const MAX_VALUES = new Set<MaxDifficulty>(["easy", "easy-strict", "intermediate", "all"]);

/** Leest een gedeelde link terug (het deel na de #), of null. */
export function parseShared(hash: string): Shared | null {
  const p = new URLSearchParams(hash.replace(/^#/, ""));
  const area = p.get("gebied") ?? undefined;
  const route = p.get("route");
  if (route) {
    const [a, b] = route.split(";");
    const from = parseCoord(a);
    const to = parseCoord(b);
    if (!from || !to) return null;
    const max = p.get("voorkeur") as MaxDifficulty | null;
    return {
      kind: "route",
      from: { ...from, name: (p.get("van") || "Beginpunt").slice(0, 80) },
      to: { ...to, name: (p.get("naar") || "Bestemming").slice(0, 80) },
      area,
      max: max && MAX_VALUES.has(max) ? max : undefined,
    };
  }
  for (const kind of ["ontmoet", "waar", "plek"] as const) {
    const c = parseCoord(p.get(kind));
    if (!c) continue;
    const time = p.get("tijd");
    return {
      kind,
      ...c,
      name: (p.get("naam") || (kind === "waar" ? "Hier" : "Gedeelde plek")).slice(0, 80),
      area,
      time: time && /^\d{1,2}:\d{2}$/.test(time) ? time : undefined,
    };
  }
  return null;
}

export interface Landmark {
  kind: "bottom" | "top" | "run" | "place";
  label: string;
  lon: number;
  lat: number;
}

/** "bij het bergstation van Olympique", "op Rode piste 14", "bij Alp Trida", of null als er niets dichtbij is. */
export function describeNear(lon: number, lat: number, marks: Landmark[]): string | null {
  const LIMIT: Record<Landmark["kind"], number> = { bottom: 120, top: 120, place: 120, run: 80 };
  const ORDER: Record<Landmark["kind"], number> = { top: 0, bottom: 0, place: 1, run: 2 };
  let best: { m: Landmark; d: number } | null = null;
  for (const m of marks) {
    const d = distanceMeters([lon, lat], [m.lon, m.lat]);
    if (d > LIMIT[m.kind]) continue;
    // Stations en plekken gaan voor een piste die er net zo dichtbij ligt.
    if (!best || ORDER[m.kind] < ORDER[best.m.kind] || (ORDER[m.kind] === ORDER[best.m.kind] && d < best.d)) best = { m, d };
  }
  if (!best) return null;
  const { m } = best;
  if (m.kind === "top") return `bij het bergstation van ${m.label}`;
  if (m.kind === "bottom") return `bij het dalstation van ${m.label}`;
  if (m.kind === "place") return `bij ${m.label}`;
  return `op ${m.label}`;
}

/** Deelmenu van de telefoon, of anders kopiëren. */
export async function shareText(text: string, url: string, title = "Skikaart"): Promise<"shared" | "copied" | "cancelled" | "failed"> {
  if (navigator.share) {
    try {
      await navigator.share({ title, text, url });
      return "shared";
    } catch (err) {
      if ((err as DOMException)?.name === "AbortError") return "cancelled";
    }
  }
  try {
    await navigator.clipboard.writeText(`${text} ${url}`);
    return "copied";
  } catch {
    return "failed";
  }
}

/** De volgende hele of halve tijd, minstens een kwartier vanaf nu ("12:30"). */
export function suggestedMeetTime(now = new Date()): string {
  const t = new Date(now.getTime() + 15 * 60_000);
  const m = t.getMinutes();
  t.setMinutes(m <= 30 ? 30 : 60, 0, 0);
  return `${String(t.getHours()).padStart(2, "0")}:${String(t.getMinutes()).padStart(2, "0")}`;
}

/** Vertrektijd ("12:08") om op tijd te zijn, of null als de tijd al voorbij is. */
export function leaveBy(meetTime: string, travelSeconds: number, now = new Date()): { at: string; late: boolean } {
  const [h, m] = meetTime.split(":").map(Number);
  const meet = new Date(now);
  meet.setHours(h, m, 0, 0);
  const leave = new Date(meet.getTime() - travelSeconds * 1000);
  return {
    at: `${String(leave.getHours()).padStart(2, "0")}:${String(leave.getMinutes()).padStart(2, "0")}`,
    late: leave.getTime() < now.getTime(),
  };
}
