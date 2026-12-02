import { OfflineManager } from "@maplibre/maplibre-react-native";
import { Directory, File, Paths } from "expo-file-system";
import { tileRange } from "../../shared/data/offline";
import type { SkiArea } from "../../shared/types";
import { nativeBaseStyle } from "../map/nativeStyle";
import { loadArea } from "./areas";
import { elevationSampler } from "./dem";
import {
  isOfflineFull,
  offlineBounds,
  offlineIssues,
  removeAreaOfflineCore,
  retryOfflineMissingCore,
  saveAreaOfflineCore,
  type OfflineDeps,
  type OfflineProgress,
  type OfflineRecord,
} from "./offlineLogic";
import { loadPlaces } from "./places";
import { readJson, writeJson } from "./storage";

/**
 * "Bewaar voor offline": de kaart van een gebied (basiskaart en reliëf, zoom 10–15) gaat in de
 * offline-opslag van de kaartbibliotheek; pistes, plekken en hoogtegegevens in de eigen opslag.
 */

export { isOfflineFull, offlineBounds, offlineIssues, type OfflineProgress, type OfflineRecord };

const RECORDS = "offline-areas.json";
const MIN_ZOOM = 10;
const MAX_ZOOM = 15;

export async function listOffline(): Promise<Record<string, OfflineRecord>> {
  return (await readJson<Record<string, OfflineRecord>>(RECORDS)) ?? {};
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

/** Ruwe schatting in MB (vectortegels ±25 kB, reliëftegels ±60 kB). */
export function estimateMB(a: SkiArea): number {
  const b = offlineBounds(a);
  let tiles = 0;
  for (let z = MIN_ZOOM; z <= MAX_ZOOM; z++) tiles += tileRange(b, z).length;
  return Math.round((tiles * 85) / 1024);
}

const nativeDeps: OfflineDeps = {
  listRecords: listOffline,
  writeRecords: (all) => writeJson(RECORDS, all),
  loadAreaData: async (area) => (await loadArea(area)).data,
  loadPlaces,
  sampleElevation: (lon, lat) => elevationSampler.elevation(lon, lat),
  createPack: async (area, onProgress, onError) => {
    const pack = await OfflineManager.createPack(
      {
        mapStyle: styleFileUrl(),
        bounds: offlineBounds(area),
        minZoom: MIN_ZOOM,
        maxZoom: MAX_ZOOM,
        metadata: { areaId: area.id, name: area.n },
      },
      (p, status) => onProgress(p.id, status),
      (p, err) => onError(p.id, new Error(err.message)),
    );
    return pack.id;
  },
  deletePack: (packId) => OfflineManager.deletePack(packId),
  removeListener: (packId) => OfflineManager.removeListener(packId),
  now: () => Date.now(),
};

export function saveAreaOffline(area: SkiArea, onProgress: (p: OfflineProgress) => void): Promise<OfflineRecord> {
  return saveAreaOfflineCore(area, onProgress, nativeDeps);
}

export function retryOfflineMissing(area: SkiArea, onProgress: (p: OfflineProgress) => void): Promise<OfflineRecord> {
  return retryOfflineMissingCore(area, onProgress, nativeDeps);
}

export function removeAreaOffline(areaId: string): Promise<void> {
  return removeAreaOfflineCore(areaId, nativeDeps);
}
