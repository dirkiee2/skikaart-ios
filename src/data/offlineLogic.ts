import { DEM_ZOOM } from "../../shared/data/elevation";
import { tileRange } from "../../shared/data/offline";
import type { AreaData, SkiArea } from "../../shared/types";

export interface OfflineRecord {
  areaId: string;
  name: string;
  packId: string;
  savedAt: number;
  bytes: number;
  complete: boolean;
  /** Of plekken (hutten, restaurants enz.) lokaal bewaard zijn (undefined bij oudere v1.0-records). */
  placesOk?: boolean;
  /** Aantal hoogtetegels in het gebied en hoeveel daarvan niet konden worden geladen. */
  demTotal?: number;
  demFailed?: number;
  /** Tijdelijk nieuw kaartpakket tijdens bijwerken, zodat het oude bruikbaar blijft bij afbreken. */
  pendingPackId?: string;
}

export type OfflineProgress = { phase: "data" | "map"; percent: number; bytes: number };

export interface PackStatus {
  state: string;
  percentage: number;
  completedResourceSize: number;
}

export interface OfflineDeps {
  listRecords(): Promise<Record<string, OfflineRecord>>;
  writeRecords(all: Record<string, OfflineRecord>): Promise<void>;
  loadAreaData(area: SkiArea): Promise<AreaData>;
  loadPlaces(area: SkiArea, data: AreaData): Promise<unknown>;
  sampleElevation(lon: number, lat: number): Promise<number>;
  createPack(
    area: SkiArea,
    onProgress: (packId: string, status: PackStatus) => void,
    onError: (packId: string, err: Error) => void,
  ): Promise<string>;
  deletePack(packId: string): Promise<void>;
  removeListener(packId: string): void;
  now(): number;
}

/** Gebiedsgrenzen met een randje, zodat de dalen eromheen ook meegaan. */
export function offlineBounds(a: SkiArea): [number, number, number, number] {
  const [w, s, e, n] = a.b;
  const px = Math.max((e - w) * 0.15, 0.01);
  const py = Math.max((n - s) * 0.15, 0.007);
  return [w - px, s - py, e + px, n + py];
}

/** Welke aanvullende onderdelen bij een bewaard gebied ontbreken (leeg = alles compleet). */
export function offlineIssues(rec: OfflineRecord | null | undefined): string[] {
  if (!rec?.complete) return [];
  const issues: string[] = [];
  if (rec.placesOk === false) issues.push("plekken");
  const failed = rec.demFailed ?? 0;
  if (failed > 0) {
    issues.push(rec.demTotal ? `hoogtes (${failed} van ${rec.demTotal} tegels)` : "hoogtes");
  }
  return issues;
}

/** Of kaart, pistes én alle aanvullende onderdelen (plekken en hoogtes) bewaard zijn. */
export function isOfflineFull(rec: OfflineRecord | null | undefined): boolean {
  return !!rec?.complete && offlineIssues(rec).length === 0;
}

async function saveRecord(deps: OfflineDeps, r: OfflineRecord): Promise<void> {
  const all = await deps.listRecords();
  all[r.areaId] = r;
  await deps.writeRecords(all);
}

async function deleteRecord(deps: OfflineDeps, areaId: string): Promise<void> {
  const all = await deps.listRecords();
  if (!(areaId in all)) return;
  delete all[areaId];
  await deps.writeRecords(all);
}

async function fetchExtras(
  area: SkiArea,
  data: AreaData,
  onProgress: (p: OfflineProgress) => void,
  deps: OfflineDeps,
  opts: { skipPlaces?: boolean; skipDem?: boolean; existingDemTotal?: number } = {},
): Promise<{ placesOk: boolean; demTotal: number; demFailed: number }> {
  let placesOk = !!opts.skipPlaces;
  if (!opts.skipPlaces) {
    try {
      await deps.loadPlaces(area, data);
      placesOk = true;
    } catch {
      placesOk = false;
    }
  }
  if (opts.skipDem) {
    onProgress({ phase: "data", percent: 100, bytes: 0 });
    return { placesOk, demTotal: opts.existingDemTotal ?? 0, demFailed: 0 };
  }
  const dem = tileRange(offlineBounds(area), DEM_ZOOM);
  const demTotal = dem.length;
  let demFailed = 0;
  let done = 0;
  for (const [, x, y] of dem) {
    // Eén punt per tegel is genoeg: de sampler bewaart de hele tegel op het toestel.
    const lon = ((x + 0.5) / 2 ** DEM_ZOOM) * 360 - 180;
    const n = Math.PI - (2 * Math.PI * (y + 0.5)) / 2 ** DEM_ZOOM;
    const lat = (180 / Math.PI) * Math.atan(0.5 * (Math.exp(n) - Math.exp(-n)));
    try {
      await deps.sampleElevation(lon, lat);
    } catch {
      demFailed++;
    }
    onProgress({ phase: "data", percent: Math.round((++done / Math.max(1, demTotal)) * 100), bytes: 0 });
  }
  return { placesOk, demTotal, demFailed };
}

/**
 * Bewaart een gebied volledig offline. Bij verversen blijft het oude kaartpakket intact
 * totdat de vervanger 100% compleet is; mislukte aanvullende delen worden eerlijk vastgelegd.
 */
export async function saveAreaOfflineCore(
  area: SkiArea,
  onProgress: (p: OfflineProgress) => void,
  deps: OfflineDeps,
): Promise<OfflineRecord> {
  const existing = (await deps.listRecords())[area.id] ?? null;

  // Eventueel achtergebleven pakket van een eerder afgebroken verversing opruimen.
  if (existing?.pendingPackId && existing.pendingPackId !== existing.packId) {
    await deps.deletePack(existing.pendingPackId).catch(() => {});
  }
  let validOld: OfflineRecord | null = null;
  if (existing?.complete && existing.packId) {
    validOld = { ...existing, pendingPackId: undefined };
    if (existing.pendingPackId) await saveRecord(deps, validOld);
  } else if (existing?.packId) {
    await deps.deletePack(existing.packId).catch(() => {});
  }

  // 1. Pistes, liften, plekken en hoogtegegevens (voor profielen en de routeplanner).
  onProgress({ phase: "data", percent: 0, bytes: 0 });
  const data = await deps.loadAreaData(area);
  const { placesOk, demTotal, demFailed } = await fetchExtras(area, data, onProgress, deps);

  // 2. De kaart zelf: nieuw pakket naast het oude downloaden; oude pas weggooien als de nieuwe klaar is.
  return new Promise<OfflineRecord>((resolve, reject) => {
    let settled = false;
    let newPackId = "";

    const cleanupFailed = async (packId: string) => {
      if (packId) {
        deps.removeListener(packId);
        if (packId !== validOld?.packId) await deps.deletePack(packId).catch(() => {});
      }
      if (validOld) {
        await saveRecord(deps, { ...validOld, pendingPackId: undefined });
      } else {
        await deleteRecord(deps, area.id);
      }
    };

    const finish = (packId: string, status: PackStatus) => {
      if (settled) return;
      settled = true;
      deps.removeListener(packId);
      const completed: OfflineRecord = {
        areaId: area.id,
        name: area.n,
        packId,
        savedAt: deps.now(),
        bytes: status.completedResourceSize,
        complete: true,
        placesOk,
        demTotal,
        demFailed,
      };
      void saveRecord(deps, completed)
        .then(async () => {
          if (validOld?.packId && validOld.packId !== packId) {
            await deps.deletePack(validOld.packId).catch(() => {});
          }
          resolve(completed);
        })
        .catch(reject);
    };

    const fail = (packId: string, err: Error) => {
      if (settled) return;
      settled = true;
      void cleanupFailed(packId || newPackId).finally(() => reject(err));
    };

    deps
      .createPack(
        area,
        (packId, status) => {
          newPackId = packId;
          onProgress({ phase: "map", percent: Math.round(status.percentage), bytes: status.completedResourceSize });
          if (status.state === "complete" || status.percentage >= 100) finish(packId, status);
        },
        (packId, err) => fail(packId, err),
      )
      .then(
        (packId) => {
          newPackId = packId;
          if (settled) return;
          if (validOld) {
            void saveRecord(deps, { ...validOld, pendingPackId: packId });
          } else {
            void saveRecord(deps, {
              areaId: area.id,
              name: area.n,
              packId,
              savedAt: deps.now(),
              bytes: 0,
              complete: false,
              placesOk,
              demTotal,
              demFailed,
            });
          }
        },
        (err: unknown) => fail("", err instanceof Error ? err : new Error(String(err))),
      );
  });
}

/**
 * Herstelt gericht ontbrekende plekken en/of hoogtetegels zonder het al complete
 * kaartpakket opnieuw te downloaden. Valt terug op volledig bewaren als de kaart ontbreekt.
 */
export async function retryOfflineMissingCore(
  area: SkiArea,
  onProgress: (p: OfflineProgress) => void,
  deps: OfflineDeps,
): Promise<OfflineRecord> {
  const existing = (await deps.listRecords())[area.id] ?? null;
  if (!existing?.complete || !existing.packId) {
    return saveAreaOfflineCore(area, onProgress, deps);
  }
  onProgress({ phase: "data", percent: 0, bytes: 0 });
  const data = await deps.loadAreaData(area);
  const skipPlaces = existing.placesOk === true;
  const skipDem = existing.demTotal !== undefined && (existing.demFailed ?? 0) === 0;
  const { placesOk, demTotal, demFailed } = await fetchExtras(area, data, onProgress, deps, {
    skipPlaces,
    skipDem,
    existingDemTotal: existing.demTotal,
  });
  const updated: OfflineRecord = {
    ...existing,
    savedAt: deps.now(),
    placesOk,
    demTotal,
    demFailed,
    pendingPackId: undefined,
  };
  await saveRecord(deps, updated);
  return updated;
}

export async function removeAreaOfflineCore(areaId: string, deps: Pick<OfflineDeps, "listRecords" | "writeRecords" | "deletePack">): Promise<void> {
  const all = await deps.listRecords();
  const r = all[areaId];
  if (r?.packId) await deps.deletePack(r.packId).catch(() => {});
  if (r?.pendingPackId && r.pendingPackId !== r.packId) await deps.deletePack(r.pendingPackId).catch(() => {});
  delete all[areaId];
  await deps.writeRecords(all);
}
