// Gekopieerd uit Ski-app/src/data/pois.ts — niet hier aanpassen, maar daar en opnieuw syncen.
import { VectorTile } from "@mapbox/vector-tile";
import { PbfReader } from "pbf";
import { tileRange } from "./offline";

/**
 * "Plekken" in een skigebied (restaurants, hutten, uitzichtpunten, toppen, ...), uit dezelfde
 * kaarttegels als de ondergrond. Heb je het gebied offline bewaard, dan werkt zoeken ook zonder bereik.
 */

export type PoiKind =
  | "restaurant"
  | "hut"
  | "cafe"
  | "bar"
  | "viewpoint"
  | "peak"
  | "station"
  | "toilets"
  | "parking"
  | "shop"
  | "medical"
  | "atm"
  | "bus"
  | "lodging"
  | "info"
  | "shelter";

export interface Poi {
  id: string;
  name: string;
  kind: PoiKind;
  lon: number;
  lat: number;
  /** Hoogte uit de kaartdata (alleen bij bergtoppen). */
  ele?: number;
  /** Ligt bij een piste of lift (binnen ~150 m): op de berg, niet in het dorp. */
  onSlope?: boolean;
  /** Naam van de dichtstbijzijnde piste of lift, als die dichtbij ligt. */
  near?: string;
}

/** Nederlandse naam per soort, plus woorden waarop je de hele soort vindt. */
export const POI_KINDS: Record<PoiKind, { label: string; words: string[] }> = {
  restaurant: {
    label: "Restaurant",
    words: ["restaurant", "eten", "lunch", "diner", "food", "pizza", "hut", "berghut", "alm", "hutte", "huette"],
  },
  hut: { label: "Berghut", words: ["hut", "berghut", "alm", "hutte", "huette", "eten", "lunch", "diner", "food"] },
  cafe: { label: "Café", words: ["cafe", "koffie", "coffee", "eten", "lunch", "diner"] },
  bar: { label: "Bar", words: ["bar", "apres", "apres-ski", "pub", "drinken", "kroeg"] },
  viewpoint: { label: "Uitzichtpunt", words: ["uitzicht", "uitzichtpunt", "viewpoint", "panorama"] },
  peak: { label: "Bergtop", words: ["top", "bergtop", "berg", "gipfel", "piek"] },
  station: { label: "Liftstation", words: ["station", "liftstation", "bergstation", "dalstation"] },
  toilets: { label: "Toilet", words: ["toilet", "wc", "plee"] },
  parking: { label: "Parkeerplaats", words: ["parkeren", "parkeerplaats", "parking", "auto"] },
  shop: { label: "Sportwinkel of skiverhuur", words: ["winkel", "verhuur", "skiverhuur", "rental", "sport", "shop"] },
  medical: { label: "Arts of apotheek", words: ["arts", "dokter", "ehbo", "apotheek", "ziekenhuis", "medisch"] },
  atm: { label: "Geldautomaat", words: ["geld", "pinautomaat", "geldautomaat", "atm", "bank"] },
  bus: { label: "Bushalte", words: ["bus", "bushalte", "skibus"] },
  lodging: { label: "Hotel of accommodatie", words: ["hotel", "pension", "slapen", "accommodatie", "chalet"] },
  info: { label: "Toeristenbureau", words: ["info", "informatie", "toeristenbureau"] },
  shelter: { label: "Schuilhut", words: ["schuilhut", "shelter"] },
};

/** OpenMapTiles-klasse en -subklasse naar een soort; null = niet interessant (afvalbak, hekje, ...). */
export function classify(cls: string, subclass: string): PoiKind | null {
  if (subclass === "alpine_hut" || subclass === "wilderness_hut") return "hut";
  switch (cls) {
    case "restaurant":
    case "fast_food":
      return "restaurant";
    case "cafe":
      return "cafe";
    case "bar":
    case "beer":
      return "bar";
    case "aerialway":
      return subclass === "station" ? "station" : null;
    case "toilets":
      return "toilets";
    case "parking":
      return "parking";
    case "doctors":
    case "hospital":
    case "pharmacy":
      return "medical";
    case "atm":
    case "bank":
      return "atm";
    case "bus":
      return "bus";
    case "lodging":
      return "lodging";
    case "shelter":
      return "shelter";
    case "attraction":
      return subclass === "viewpoint" ? "viewpoint" : null;
    case "information":
      return subclass === "office" ? "info" : null;
    case "shop":
    case "clothing_store":
      return subclass === "sports" || subclass === "ski" ? "shop" : null;
  }
  return null;
}

/** Plekken uit één vectortegel. */
export function poisFromTile(buf: ArrayBuffer | Uint8Array, z: number, x: number, y: number): Poi[] {
  const tile = new VectorTile(new PbfReader(buf));
  const out: Poi[] = [];
  const poiLayer = tile.layers.poi;
  for (let i = 0; i < (poiLayer?.length ?? 0); i++) {
    const f = poiLayer!.feature(i);
    const p = f.properties as Record<string, string | number | boolean>;
    const kind = classify(String(p.class ?? ""), String(p.subclass ?? ""));
    if (!kind || f.type !== 1) continue;
    const [lon, lat] = (f.toGeoJSON(x, y, z).geometry as GeoJSON.Point).coordinates;
    const name = String(p.name ?? "").trim();
    out.push({ id: `${kind}:${f.id ?? `${z}/${x}/${y}/${i}`}`, name: name || POI_KINDS[kind].label, kind, lon, lat });
  }
  const peakLayer = tile.layers.mountain_peak;
  for (let i = 0; i < (peakLayer?.length ?? 0); i++) {
    const f = peakLayer!.feature(i);
    const p = f.properties as Record<string, string | number>;
    const name = String(p.name ?? "").trim();
    if (!name || f.type !== 1) continue;
    const [lon, lat] = (f.toGeoJSON(x, y, z).geometry as GeoJSON.Point).coordinates;
    out.push({ id: `peak:${f.id ?? `${z}/${x}/${y}/${i}`}`, name, kind: "peak", lon, lat, ele: typeof p.ele === "number" ? Math.round(p.ele) : undefined });
  }
  return out;
}

/** Zelfde soort en (bijna) dezelfde naam binnen ~80 m: één plek (komt voor op tegelranden en bij dubbele invoer). */
export function dedupePois(pois: Poi[]): Poi[] {
  const out: Poi[] = [];
  for (const p of pois) {
    const dup = out.find(
      (q) => q.kind === p.kind && q.name === p.name && Math.abs(q.lon - p.lon) < 0.0011 && Math.abs(q.lat - p.lat) < 0.0008,
    );
    if (!dup) out.push(p);
  }
  return out;
}

type Bbox = [number, number, number, number];

/** Leest alle plekken binnen de bbox uit de kaarttegels (zoom 14), via de cache van de service worker. */
export async function loadAreaPois(bbox: Bbox, vectorTemplate: string, signal?: AbortSignal): Promise<Poi[]> {
  const tiles = tileRange(bbox, 14);
  const all: Poi[] = [];
  let next = 0;
  let failed = 0;
  const worker = async () => {
    while (next < tiles.length) {
      const [z, x, y] = tiles[next++];
      const url = vectorTemplate.replace("{z}", String(z)).replace("{x}", String(x)).replace("{y}", String(y));
      try {
        const res = await fetch(url, { signal });
        if (!res.ok) {
          failed++;
          continue;
        }
        all.push(...poisFromTile(new Uint8Array(await res.arrayBuffer()), z, x, y));
      } catch (err) {
        if (signal?.aborted) throw err;
        failed++;
      }
    }
  };
  await Promise.all(Array.from({ length: 6 }, worker));
  if (failed === tiles.length) throw new Error("Kaarttegels niet bereikbaar");
  return dedupePois(all.filter((p) => p.lon >= bbox[0] && p.lon <= bbox[2] && p.lat >= bbox[1] && p.lat <= bbox[3]));
}

const norm = (s: string) =>
  s
    .toLowerCase()
    .replace(/ß/g, "ss")
    .replace(/ø/g, "o")
    .replace(/ł/g, "l")
    .replace(/æ/g, "ae")
    .replace(/œ/g, "oe")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/['’`´]/g, "")
    .replace(/[^\p{L}\p{N}]+/gu, " ")
    .trim();

/** Hemelsbrede afstand in meters tussen een plek en `[lon, lat]`. */
export function poiDistanceMeters(p: { lon: number; lat: number }, from: [number, number]): number {
  const cos = Math.cos((((p.lat + from[1]) / 2) * Math.PI) / 180);
  return Math.hypot((p.lon - from[0]) * 111_320 * cos, (p.lat - from[1]) * 110_540);
}

const RESTAURANT_HUT_WORDS = new Set(["hut", "berghut", "alm", "hutte", "huette"]);

/** Zoeken op naam (beste treffers eerst) of op soort ("restaurant", "uitzicht", "wc"). */
export function searchPois(pois: Poi[], query: string, limit = 40, from?: [number, number] | null): Poi[] {
  const q = norm(query);
  if (q.length < 2) return [];
  const matchesWord = (w: string) => {
    const nw = norm(w);
    return q.length >= 3 ? nw.startsWith(q) : nw === q;
  };
  const kinds = new Set(
    (Object.keys(POI_KINDS) as PoiKind[]).filter((k) => [POI_KINDS[k].label, ...POI_KINDS[k].words].some(matchesWord)),
  );
  // Als "restaurant" alleen via een hut-woord ("hut", "berghut") matcht, beperken we dat tot restaurants op de berg.
  const restaurantHutOnly =
    kinds.has("restaurant") &&
    ![POI_KINDS.restaurant.label, ...POI_KINDS.restaurant.words.filter((w) => !RESTAURANT_HUT_WORDS.has(w))].some(matchesWord);

  const terms = q.split(" ");
  const scored: { p: Poi; s: number; d: number }[] = [];
  for (const p of pois) {
    // Een naamloze plek heet "Restaurant" of "Toilet": die vind je via de soort, niet als naamtreffer.
    const n = p.name === POI_KINDS[p.kind].label ? "" : norm(p.name);
    let s = 0;
    if (!n) s = 0;
    else if (n === q) s = 5;
    else if (n.startsWith(q)) s = 4;
    else if (` ${n}`.includes(` ${q}`)) s = 3;
    else if (n.includes(q)) s = 2;
    else if (terms.length > 1 && terms.every((t) => n.includes(t))) {
      s = terms.every((t) => ` ${n}`.includes(` ${t}`)) ? 3 : 2;
    }
    // Zoek je op een soort ("restaurant"), dan telt de soort en niet het woord in de naam;
    // zo komen bergrestaurants vóór dorpsrestaurants die toevallig "Restaurant …" heten.
    // Sterke naamtreffers (s >= 3) van een andere soort degraderen we echter niet.
    if (kinds.size) {
      const kindMatch = kinds.has(p.kind) && !(p.kind === "restaurant" && restaurantHutOnly && p.onSlope === false);
      s = kindMatch ? 2 : s >= 3 ? s : Math.min(s, 1);
    }
    if (s > 0) {
      const d = from ? poiDistanceMeters(p, from) + (p.onSlope ? 0 : 400) : 0;
      scored.push({ p, s, d });
    }
  }
  // Bij gelijke score: met `from` primair op effectieve afstand; anders eerst op de berg, dan plekken met een echte naam.
  const generic = (p: Poi) => (p.name === POI_KINDS[p.kind].label ? 1 : 0);
  const valley = (p: Poi) => (p.onSlope ? 0 : 1);
  if (from) {
    return scored
      .sort((a, b) => b.s - a.s || a.d - b.d || generic(a.p) - generic(b.p) || a.p.name.localeCompare(b.p.name, "nl"))
      .slice(0, limit)
      .map((x) => x.p);
  }
  return scored
    .sort((a, b) => b.s - a.s || valley(a.p) - valley(b.p) || generic(a.p) - generic(b.p) || a.p.name.localeCompare(b.p.name, "nl"))
    .slice(0, limit)
    .map((x) => x.p);
}

/**
 * Markeert plekken die bij een piste of lift liggen (binnen `maxMeters`) en onthoudt de naam
 * van de dichtstbijzijnde. Pistes/liften als lijnen met een naam; punten om de ~50 m volstaan.
 */
export function annotatePois(pois: Poi[], lines: { name: string; coords: [number, number][] }[], maxMeters = 150): Poi[] {
  const CELL = 0.005; // ~400-550 m
  const grid = new Map<string, { x: number; y: number; name: string }[]>();
  for (const l of lines) {
    for (const [x, y] of l.coords) {
      const k = `${Math.floor(x / CELL)}:${Math.floor(y / CELL)}`;
      if (!grid.has(k)) grid.set(k, []);
      grid.get(k)!.push({ x, y, name: l.name });
    }
  }
  return pois.map((p) => {
    const cos = Math.cos((p.lat * Math.PI) / 180);
    let best = Infinity;
    let name = "";
    const cx = Math.floor(p.lon / CELL);
    const cy = Math.floor(p.lat / CELL);
    for (let dx = -1; dx <= 1; dx++) {
      for (let dy = -1; dy <= 1; dy++) {
        for (const q of grid.get(`${cx + dx}:${cy + dy}`) ?? []) {
          const d = Math.hypot((q.x - p.lon) * 111_320 * cos, (q.y - p.lat) * 110_540);
          if (d < best) {
            best = d;
            name = q.name;
          }
        }
      }
    }
    return best <= maxMeters ? { ...p, onSlope: true, near: name || undefined } : { ...p, onSlope: false };
  });
}
