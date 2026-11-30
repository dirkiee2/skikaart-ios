import * as Location from "expo-location";
import * as Notifications from "expo-notifications";
import * as TaskManager from "expo-task-manager";
import { distanceMeters } from "../../shared/data/elevation";
import { readJson, writeJson } from "../data/storage";
import { WEB_BASE } from "../theme";
import type { Credentials } from "../family/api";
import type { TrackPoint } from "./stats";

/**
 * Skidag opnemen, ook met de telefoon in je zak (iOS-locatie op de achtergrond).
 * Elke batch posities komt in het dagbestand; tegelijk gaat je plek naar de familie
 * en kijkt de app of er nieuws is in de groep (dan volgt een melding op je telefoon).
 */

export const TRACK_TASK = "skikaart-track";

export interface DayFile {
  date: string;
  areaId: string | null;
  points: TrackPoint[];
}

export const today = (d = new Date()) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
const dayName = (date: string) => `days/${date}.json`;

export async function readDay(date: string): Promise<DayFile | null> {
  return readJson<DayFile>(dayName(date));
}

type Listener = (points: TrackPoint[]) => void;
const listeners = new Set<Listener>();
export function onNewPoints(fn: Listener): () => void {
  listeners.add(fn);
  return () => listeners.delete(fn);
}

let writing: Promise<void> = Promise.resolve();
let lastFamilySend: { ts: number; lon: number; lat: number } | null = null;
let lastFamilyPoll = 0;

async function append(points: TrackPoint[]): Promise<void> {
  const date = today();
  const state = await readJson<{ areaId: string | null }>("tracking.json");
  let day = await readDay(date);
  if (!day) {
    day = { date, areaId: state?.areaId ?? null, points: [] };
    const index = (await readJson<string[]>("days-index.json")) ?? [];
    if (!index.includes(date)) await writeJson("days-index.json", [...index, date]);
  }
  day.points.push(...points);
  await writeJson(dayName(date), day);
}

async function familyWork(last: TrackPoint): Promise<void> {
  const creds = await readJson<Credentials>("family.json");
  const prefs = await readJson<{ share: boolean }>("family-prefs.json");
  if (!creds) return;
  const now = Date.now();
  const auth = { authorization: `Bearer ${creds.memberId}.${creds.token}`, "content-type": "application/json" };
  const api = `${WEB_BASE}api/groups/${creds.code}`;
  if (prefs?.share !== false) {
    const moved = lastFamilySend ? distanceMeters([lastFamilySend.lon, lastFamilySend.lat], [last[1], last[2]]) : Infinity;
    if (!lastFamilySend || now - lastFamilySend.ts > 60_000 || (moved > 40 && now - lastFamilySend.ts > 15_000)) {
      lastFamilySend = { ts: now, lon: last[1], lat: last[2] };
      await fetch(`${api}/position`, { method: "POST", headers: auth, body: JSON.stringify({ lon: last[1], lat: last[2], acc: last[5] ?? undefined }) }).catch(() => {});
    }
  }
  // Nieuws in de groep (nieuw ontmoetingspunt, iemand deelt waar hij is): melding op de telefoon.
  if (now - lastFamilyPoll > 90_000) {
    lastFamilyPoll = now;
    try {
      const res = await fetch(`${api}/notifications`, { headers: auth });
      if (res.ok) {
        const { events } = (await res.json()) as { events: { id: number; text: string }[] };
        for (const e of events.slice(-3)) {
          await Notifications.scheduleNotificationAsync({ content: { title: "Skikaart", body: e.text }, trigger: null });
        }
      }
    } catch {
      /* geen bereik: volgende keer */
    }
  }
}

TaskManager.defineTask<{ locations: Location.LocationObject[] }>(TRACK_TASK, async ({ data, error }) => {
  if (error || !data?.locations?.length) return;
  const points: TrackPoint[] = data.locations.map((l) => [
    l.timestamp,
    l.coords.longitude,
    l.coords.latitude,
    l.coords.altitude ?? null,
    l.coords.speed ?? null,
    l.coords.accuracy ?? null,
  ]);
  writing = writing.then(() => append(points)).catch(() => {});
  await writing;
  for (const fn of listeners) fn(points);
  await familyWork(points[points.length - 1]).catch(() => {});
});

Notifications.setNotificationHandler({
  handleNotification: async () => ({ shouldShowBanner: true, shouldShowList: true, shouldPlaySound: true, shouldSetBadge: false }),
});

export async function isTracking(): Promise<boolean> {
  return Location.hasStartedLocationUpdatesAsync(TRACK_TASK).catch(() => false);
}

export type StartResult = "ok" | "no-permission" | "foreground-only";

export async function startTracking(areaId: string | null, { askNotifications = true } = {}): Promise<StartResult> {
  const fg = await Location.requestForegroundPermissionsAsync();
  if (fg.status !== "granted") return "no-permission";
  const bg = await Location.requestBackgroundPermissionsAsync().catch(() => ({ status: "denied" as const }));
  await writeJson("tracking.json", { areaId, startedAt: Date.now() });
  await Location.startLocationUpdatesAsync(TRACK_TASK, {
    accuracy: Location.Accuracy.BestForNavigation,
    distanceInterval: 8,
    timeInterval: 4000,
    activityType: Location.LocationActivityType.Fitness,
    pausesUpdatesAutomatically: false,
    showsBackgroundLocationIndicator: true,
  });
  // Meldingen (nieuws van de familie) pas vragen als het opnemen loopt.
  if (askNotifications) void Notifications.requestPermissionsAsync().catch(() => {});
  return bg.status === "granted" ? "ok" : "foreground-only";
}

export async function stopTracking(): Promise<void> {
  if (await isTracking()) await Location.stopLocationUpdatesAsync(TRACK_TASK);
}

export async function listDays(): Promise<string[]> {
  return ((await readJson<string[]>("days-index.json")) ?? []).sort().reverse();
}
