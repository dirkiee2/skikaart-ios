import { OfflineManager, type OfflinePackStatus } from "@maplibre/maplibre-react-native";
import { Directory, File, Paths } from "expo-file-system";
import { DEM_ZOOM } from "../../shared/data/elevation";
import { tileRange } from "../../shared/data/offline";
import type { SkiArea } from "../../shared/types";
import { nativeBaseStyle } from "../map/nativeStyle";
import { elevationSampler } from "./dem";
import { loadArea } from "./areas";
import { loadPlaces } from "./places";
import { readJson, writeJson } from "./storage";

/**
 * "Bewaar voor offline": de kaart van een gebied (basiskaart en reliëf, zoom 10–15) gaat in de
 * offline-opslag van de kaartbibliotheek; pistes, plekken en hoogtegegevens in de eigen opslag.
 */

export interface OfflineRecord {
  areaId: string;
  name: string;
  packId: string;
  savedAt: number;
  bytes: number;
  complete: boolean;
}

export type OfflineProgress = { phase: "data" | "map"; percent: number; bytes: number };

const RECORDS = "offline-areas.json";
const MIN_ZOOM = 10;
const MAX_ZOOM = 15;

export async function listOffline(): Promise<Record<string, OfflineRecord>> {
  return (await readJson<Record<string, OfflineRecord>>(RECORDS)) ?? {};
}

async function saveRecord(r: OfflineRecord): Promise<void> {
  const all = await listOffline();
  all[r.areaId] = r;
  await writeJson(RECORDS, all);
}

/** De kaartstijl als bestand: de offline-opslag wil een stijl-adres, geen object. */
function styleFileUrl(): string {
  const dir = new Directory(Paths.document, "skikaart");
  if (!dir.exists) dir.create({ intermediates: true, idempotent: true });
  const f = new File(dir, "style.json");
  if (!f.exists) f.create({ overwrite: true });
  f.writeSync(JSON.stringify(nativeBaseStyle()));
  return f.uri;
}

/** Gebiedsgrenzen met een randje, zodat de dalen eromheen ook meegaan. */
export function offlineBounds(a: SkiArea): [number, number, number, number] {
  const [w, s, e, n] = a.b;
  const px = Math.max((e - w) * 0.15, 0.01);
  const py = Math.max((n - s) * 0.15, 0.007);
  return [w - px, s - py, e + px, n + py];
}

/** Ruwe schatting in MB (vectortegels ±25 kB, reliëftegels ±60 kB). */
export function estimateMB(a: SkiArea): number {
  const b = offlineBounds(a);
  let tiles = 0;
  for (let z = MIN_ZOOM; z <= MAX_ZOOM; z++) tiles += tileRange(b, z).length;
  return Math.round((tiles * 85) / 1024);
}

export async function saveAreaOffline(area: SkiArea, onProgress: (p: OfflineProgress) => void): Promise<OfflineRecord> {
  // 1. Pistes, liften, plekken en hoogtegegevens (voor profielen en de routeplanner).
  onProgress({ phase: "data", percent: 0, bytes: 0 });
  const loaded = await loadArea(area);
  await loadPlaces(area, loaded.data).catch(() => []);
  const dem = tileRange(offlineBounds(area), DEM_ZOOM);
  let done = 0;
  for (const [, x, y] of dem) {
    // Eén punt per tegel is genoeg: de sampler bewaart de hele tegel op het toestel.
    const lon = ((x + 0.5) / 2 ** DEM_ZOOM) * 360 - 180;
    const n = Math.PI - (2 * Math.PI * (y + 0.5)) / 2 ** DEM_ZOOM;
    const lat = (180 / Math.PI) * Math.atan(0.5 * (Math.exp(n) - Math.exp(-n)));
    await elevationSampler.elevation(lon, lat).catch(() => 0);
    onProgress({ phase: "data", percent: Math.round((++done / dem.length) * 100), bytes: 0 });
  }

  // 2. De kaart zelf. Een oud pakket van dit gebied eerst weg.
  const old = (await listOffline())[area.id];
  if (old) await OfflineManager.deletePack(old.packId).catch(() => {});
  const record: OfflineRecord = { areaId: area.id, name: area.n, packId: "", savedAt: Date.now(), bytes: 0, complete: false };

  return new Promise<OfflineRecord>((resolve, reject) => {
    let settled = false;
    const finish = (status: OfflinePackStatus) => {
      if (settled) return;
      settled = true;
      record.bytes = status.completedResourceSize;
      record.complete = true;
      record.savedAt = Date.now();
      void saveRecord(record).then(() => resolve(record));
    };
    OfflineManager.createPack(
      { mapStyle: styleFileUrl(), bounds: offlineBounds(area), minZoom: MIN_ZOOM, maxZoom: MAX_ZOOM, metadata: { areaId: area.id, name: area.n } },
      (pack, status) => {
        record.packId = pack.id;
        onProgress({ phase: "map", percent: Math.round(status.percentage), bytes: status.completedResourceSize });
        if (status.state === "complete" || status.percentage >= 100) finish(status);
      },
      (_pack, err) => {
        if (settled) return;
        settled = true;
        void saveRecord(record);
        reject(new Error(err.message));
      },
    ).then((pack) => {
      record.packId = pack.id;
      void saveRecord(record);
    }, (err) => {
      if (!settled) {
        settled = true;
        reject(err);
      }
    });
  });
}

export async function removeAreaOffline(areaId: string): Promise<void> {
  const all = await listOffline();
  const r = all[areaId];
  if (r?.packId) await OfflineManager.deletePack(r.packId).catch(() => {});
  delete all[areaId];
  await writeJson(RECORDS, all);
}
