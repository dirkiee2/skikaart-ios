// Gekopieerd uit Ski-app/src/data/offline.ts — niet hier aanpassen, maar daar en opnieuw syncen.
import { DEM_TILE_URL } from "./elevation";

/**
 * "Bewaar voor offline": haalt alle kaartstukken van een gebied één keer op. De service
 * worker (zie vite.config.ts) bewaart ze, zodat de kaart op de berg zonder bereik werkt.
 */

export const TILEJSON_URL = "https://tiles.openfreemap.org/planet";
const GLYPH_URL = "https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf";
const FONTS = ["Noto Sans Regular", "Noto Sans Bold", "Noto Sans Italic"];
/** Latijn, Latijn uitgebreid (é, ö, ...), leestekens (–), en het ▲ bij bergtoppen. */
const GLYPH_RANGES = ["0-255", "256-511", "8192-8447", "9472-9727"];
const VECTOR_ZOOMS = [10, 11, 12, 13, 14];
const DEM_ZOOMS = [10, 11, 12, 13];
/** Gemeten gemiddelde grootte per tegel in de Alpen (bytes), voor de schatting vooraf. */
const AVG_BYTES: Record<string, number> = { v10: 108e3, v11: 66e3, v12: 31e3, v13: 14e3, v14: 8e3, d: 130e3, g: 90e3 };

type Bbox = [number, number, number, number];

export function tileRange(bbox: Bbox, z: number): [number, number, number][] {
  const n = 2 ** z;
  const x = (lon: number) => Math.min(n - 1, Math.max(0, Math.floor(((lon + 180) / 360) * n)));
  const y = (lat: number) => {
    const r = (lat * Math.PI) / 180;
    return Math.min(n - 1, Math.max(0, Math.floor(((1 - Math.log(Math.tan(r) + 1 / Math.cos(r)) / Math.PI) / 2) * n)));
  };
  const out: [number, number, number][] = [];
  for (let tx = x(bbox[0]); tx <= x(bbox[2]); tx++) for (let ty = y(bbox[3]); ty <= y(bbox[1]); ty++) out.push([z, tx, ty]);
  return out;
}

const fill = (template: string, [z, x, y]: [number, number, number]) =>
  template.replace("{z}", String(z)).replace("{x}", String(x)).replace("{y}", String(y));

export interface OfflinePlan {
  urls: string[];
  estimatedBytes: number;
}

/** Alle URL's die nodig zijn om de kaart binnen de bbox offline te tonen. */
export function planOfflineTiles(bbox: Bbox, vectorTemplate: string): OfflinePlan {
  const urls: string[] = [];
  let estimatedBytes = 0;
  for (const z of VECTOR_ZOOMS) {
    for (const t of tileRange(bbox, z)) urls.push(fill(vectorTemplate, t));
    estimatedBytes += tileRange(bbox, z).length * AVG_BYTES[`v${z}`];
  }
  for (const z of DEM_ZOOMS) {
    const tiles = tileRange(bbox, z);
    for (const t of tiles) urls.push(fill(DEM_TILE_URL, t));
    estimatedBytes += tiles.length * AVG_BYTES.d;
  }
  for (const font of FONTS) {
    for (const range of GLYPH_RANGES) {
      urls.push(GLYPH_URL.replace("{fontstack}", encodeURIComponent(font)).replace("{range}", range));
      estimatedBytes += AVG_BYTES.g;
    }
  }
  return { urls, estimatedBytes };
}

/** Kaartstukken rond de pistes en liften, met wat ruimte eromheen. */
export function offlineBbox(points: [number, number][], fallback: Bbox, pad = 0.25): Bbox {
  if (!points.length) return fallback;
  let [w, s, e, n] = [Infinity, Infinity, -Infinity, -Infinity];
  for (const [x, y] of points) {
    w = Math.min(w, x);
    s = Math.min(s, y);
    e = Math.max(e, x);
    n = Math.max(n, y);
  }
  const dx = Math.max(e - w, 0.02) * pad;
  const dy = Math.max(n - s, 0.02) * pad;
  return [w - dx, s - dy, e + dx, n + dy];
}

const NO_SW_ERROR =
  "Offline bewaren werkt alleen in Safari of Chrome (niet in een in-app browser). Herlaad de pagina en probeer het opnieuw.";

/** Alleen wat via de service worker loopt wordt bewaard: wacht (kort) tot die de pagina beheert. */
async function waitForServiceWorker(timeoutMs = 8000, signal?: AbortSignal): Promise<void> {
  const sw = typeof navigator !== "undefined" ? navigator.serviceWorker : undefined;
  if (sw?.controller) return;
  if (sw) {
    const reg = await sw.getRegistration().catch(() => undefined);
    if (reg && !sw.controller) {
      await new Promise<void>((resolve, reject) => {
        if (signal?.aborted) {
          reject(signal.reason ?? new DOMException("Gestopt", "AbortError"));
          return;
        }
        const onController = () => (cleanup(), resolve());
        const onAbort = () => (cleanup(), reject(signal?.reason ?? new DOMException("Gestopt", "AbortError")));
        const timer = setTimeout(() => (cleanup(), resolve()), timeoutMs);
        const cleanup = () => {
          clearTimeout(timer);
          sw.removeEventListener("controllerchange", onController);
          signal?.removeEventListener("abort", onAbort);
        };
        sw.addEventListener("controllerchange", onController, { once: true });
        signal?.addEventListener("abort", onAbort, { once: true });
      });
    }
  }
  if (!sw?.controller && !__DEV__) {
    throw new Error(NO_SW_ERROR);
  }
}

let templatePromise: Promise<string> | null = null;

/** De actuele tegel-URL van OpenFreeMap (verandert ongeveer wekelijks). */
export function currentVectorTemplate(): Promise<string> {
  templatePromise ??= fetch(TILEJSON_URL)
    .then((r) => r.json())
    .then((j: { tiles: string[] }) => j.tiles[0]);
  templatePromise.catch(() => (templatePromise = null));
  return templatePromise;
}

// ---------- Welke gebieden zijn bewaard ----------

export interface OfflineRecord {
  id: string;
  name: string;
  savedAt: number;
  bbox: Bbox;
  template: string;
  failed: number;
  /** Waarom het eerste mislukte stuk mislukte (voor de melding en om te kunnen helpen). */
  reason?: string;
}

const KEY = "ski-app:offline";

export function listOffline(): OfflineRecord[] {
  try {
    return JSON.parse(localStorage.getItem(KEY) ?? "[]");
  } catch {
    return [];
  }
}

export function getOffline(id: string): OfflineRecord | null {
  return listOffline().find((r) => r.id === id) ?? null;
}

export function removeOffline(id: string): void {
  try {
    localStorage.setItem(KEY, JSON.stringify(listOffline().filter((r) => r.id !== id)));
  } catch {
    /* geen opslag beschikbaar */
  }
}

function putOffline(rec: OfflineRecord): void {
  try {
    localStorage.setItem(KEY, JSON.stringify([rec, ...listOffline().filter((r) => r.id !== rec.id)]));
  } catch {
    /* geen opslag beschikbaar */
  }
}

export interface SaveProgress {
  done: number;
  total: number;
  failed: number;
}

const wait = (ms: number, signal?: AbortSignal) =>
  new Promise<void>((resolve, reject) => {
    const t = setTimeout(resolve, ms);
    signal?.addEventListener("abort", () => (clearTimeout(t), reject(signal.reason)), { once: true });
  });

/**
 * Haalt één stuk op, met tot drie nieuwe pogingen: ook op een goede mobiele verbinding mislukt
 * soms een losse aanvraag. Geeft null terug als het gelukt is, anders de reden.
 */
export async function fetchForOffline(
  url: string,
  { signal, fetcher = fetch, delays = [500, 1500, 4000] }: { signal?: AbortSignal; fetcher?: typeof fetch; delays?: number[] } = {},
): Promise<string | null> {
  let reason = "";
  for (let attempt = 0; attempt <= delays.length; attempt++) {
    if (attempt > 0) await wait(delays[attempt - 1], signal);
    try {
      const res = await fetcher(url, { signal, mode: "cors" });
      await res.arrayBuffer();
      // 404 bij hoogtetegels boven zee of op de rand is normaal: geen fout.
      if (res.ok || res.status === 404) return null;
      reason = `server gaf status ${res.status}`;
      if (res.status < 500 && res.status !== 429) return reason; // opnieuw proberen helpt dan niet
    } catch (err) {
      if (signal?.aborted) throw err;
      reason = err instanceof Error && err.message ? err.message : "verbinding mislukt";
    }
  }
  return reason;
}

/** Haalt alle stukken op (6 tegelijk). Mislukte stukken tellen we, zodat de gebruiker het opnieuw kan proberen. */
export async function saveOffline(
  area: { id: string; name: string },
  bbox: Bbox,
  {
    onProgress,
    signal,
    preserveWorking,
  }: { onProgress?: (p: SaveProgress) => void; signal?: AbortSignal; preserveWorking?: boolean } = {},
): Promise<OfflineRecord> {
  // Vraag de browser om de opslag niet op te ruimen als er ruimte nodig is.
  if (typeof navigator !== "undefined") navigator.storage?.persist?.().catch(() => {});
  await waitForServiceWorker(8000, signal);
  const template = await currentVectorTemplate();
  const { urls } = planOfflineTiles(bbox, template);
  const progress: SaveProgress = { done: 0, total: urls.length, failed: 0 };
  onProgress?.({ ...progress });
  let next = 0;
  let reason: string | undefined;
  const worker = async () => {
    while (next < urls.length) {
      if (signal?.aborted) throw signal.reason ?? new DOMException("Gestopt", "AbortError");
      const url = urls[next++];
      const failure = await fetchForOffline(url, { signal });
      if (failure) {
        progress.failed++;
        reason ??= `${failure} (${new URL(url).hostname})`;
      }
      progress.done++;
      onProgress?.({ ...progress });
    }
  };
  await Promise.all(Array.from({ length: 6 }, worker));
  const rec: OfflineRecord = { id: area.id, name: area.name, savedAt: Date.now(), bbox, template, failed: progress.failed, reason };
  const prev = preserveWorking ? getOffline(area.id) : null;
  if (!(prev && prev.failed === 0 && rec.failed > 0)) {
    putOffline(rec);
  }
  return rec;
}

/** Controleert of een bewaard gebied een verouderde kaartversie heeft (zonder direct te downloaden). */
export async function hasStaleOffline(): Promise<boolean> {
  if (typeof navigator !== "undefined" && navigator.onLine === false) return false;
  const saved = listOffline().filter((r) => r.template);
  if (!saved.length) return false;
  try {
    const template = await currentVectorTemplate();
    return saved.some((r) => r.template !== template);
  } catch {
    return false;
  }
}

/**
 * OpenFreeMap brengt ongeveer wekelijks een nieuwe kaartversie uit met nieuwe tegel-URL's.
 * Online halen we die voor bewaarde gebieden alvast op, zodat ze offline blijven werken.
 */
export async function refreshStaleOffline(): Promise<void> {
  if (typeof navigator !== "undefined" && navigator.onLine === false) return;
  const stale = listOffline().filter((r) => r.template);
  if (!stale.length) return;
  const template = await currentVectorTemplate();
  for (const rec of stale) {
    if (rec.template === template) continue;
    await saveOffline({ id: rec.id, name: rec.name }, rec.bbox, { preserveWorking: true }).catch(() => {});
  }
}
