// Gekopieerd uit Ski-app/src/data/skiAreas.ts — niet hier aanpassen, maar daar en opnieuw syncen.
import type { SkiArea, SkiAreaIndex } from "../types";

export function normalize(s: string): string {
  return s
    .toLowerCase()
    .replace(/ß/g, "ss")
    .replace(/ø/g, "o")
    .replace(/ł/g, "l")
    .replace(/æ/g, "ae")
    .replace(/œ/g, "oe")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[^\p{L}\p{N}]+/gu, " ")
    .trim();
}

function expandUmlauts(s: string): string {
  return normalize(
    s
      .normalize("NFC")
      .toLowerCase()
      .replace(/ä/g, "ae")
      .replace(/ö/g, "oe")
      .replace(/ü/g, "ue"),
  );
}

const SYNONYM_GROUPS: readonly (readonly string[])[] = [
  ["3", "trois"],
  ["2", "deux"],
  ["st", "sankt", "saint"],
  ["tirol", "tyrol"],
];

const SYNONYMS = new Map<string, readonly string[]>();
const CANON_SYNONYM = new Map<string, string>();
for (const group of SYNONYM_GROUPS) {
  for (const w of group) {
    SYNONYMS.set(w, group);
    if (w !== group[0]) CANON_SYNONYM.set(w, group[0]);
  }
}

function canonicalizeSynonyms(s: string): string {
  return s
    .split(" ")
    .map((w) => CANON_SYNONYM.get(w) ?? w)
    .join(" ");
}

const regionNames = (() => {
  try {
    return new Intl.DisplayNames(["nl"], { type: "region" });
  } catch {
    return null;
  }
})();

/** Landen met skigebieden, voor als de browser of iOS-app geen Intl.DisplayNames heeft. */
const COUNTRY_NL: Record<string, string> = {
  AT: "Oostenrijk", CH: "Zwitserland", FR: "Frankrijk", IT: "Italië", DE: "Duitsland", AD: "Andorra", ES: "Spanje",
  SI: "Slovenië", SK: "Slowakije", CZ: "Tsjechië", PL: "Polen", NO: "Noorwegen", SE: "Zweden", FI: "Finland",
  BG: "Bulgarije", RO: "Roemenië", BA: "Bosnië en Herzegovina", RS: "Servië", GR: "Griekenland", TR: "Turkije",
  GE: "Georgië", RU: "Rusland", UA: "Oekraïne", US: "Verenigde Staten", CA: "Canada", JP: "Japan", KR: "Zuid-Korea",
  CN: "China", NZ: "Nieuw-Zeeland", AU: "Australië", AR: "Argentinië", CL: "Chili", LI: "Liechtenstein", BE: "België",
  NL: "Nederland", GB: "Verenigd Koninkrijk", IS: "IJsland", HR: "Kroatië", MK: "Noord-Macedonië", ME: "Montenegro",
  AL: "Albanië", LB: "Libanon", IR: "Iran", IN: "India", KZ: "Kazachstan", HU: "Hongarije", LT: "Litouwen", LV: "Letland",
  EE: "Estland", BY: "Wit-Rusland", AM: "Armenië", AZ: "Azerbeidzjan", MA: "Marokko", ZA: "Zuid-Afrika",
};

export function countryName(code: string): string {
  if (!code) return "";
  try {
    return regionNames?.of(code) ?? COUNTRY_NL[code] ?? code;
  } catch {
    return COUNTRY_NL[code] ?? code;
  }
}

export interface SearchableArea {
  area: SkiArea;
  name: string;
  haystack: string;
  altName?: string;
  altHaystack?: string;
  nameWords?: string[];
  words?: string[];
}

function uniqueWords(...texts: (string | undefined)[]): string[] {
  const set = new Set<string>();
  for (const text of texts) {
    if (!text) continue;
    for (const w of text.split(" ")) if (w) set.add(w);
  }
  return [...set];
}

export function prepare(areas: SkiArea[]): SearchableArea[] {
  return areas.map((area) => {
    const rawHaystack = [area.n, ...area.l, area.r, countryName(area.c), area.c].join(" ");
    const name = normalize(area.n);
    const haystack = normalize(rawHaystack);
    const expName = expandUmlauts(area.n);
    const expHaystack = expandUmlauts(rawHaystack);
    const altName = expName !== name ? expName : undefined;
    const altHaystack = expHaystack !== haystack ? expHaystack : undefined;
    return {
      area,
      name,
      haystack,
      altName,
      altHaystack,
      nameWords: uniqueWords(name, altName),
      words: uniqueWords(haystack, altHaystack),
    };
  });
}

function termMatchesText(text: string, term: string, wordStartOnly: boolean): boolean {
  if (wordStartOnly ? ` ${text}`.includes(` ${term}`) : text.includes(term)) return true;
  const syns = SYNONYMS.get(term);
  if (!syns) return false;
  const padded = ` ${text} `;
  return syns.some((s) => s !== term && padded.includes(` ${s} `));
}

function termMatchesItem(item: SearchableArea, term: string, wordStartOnly: boolean): boolean {
  if (termMatchesText(item.haystack, term, wordStartOnly)) return true;
  if (item.altHaystack && termMatchesText(item.altHaystack, term, wordStartOnly)) return true;
  return false;
}

function phraseScore(name: string, q: string, wordStartOnly: boolean): number {
  const padded = ` ${name} `;
  let best = 0;
  if (name === q) best = 120;
  else if (name.startsWith(`${q} `)) best = 100;
  else if (padded.includes(` ${q} `)) best = 90;
  else if (name.startsWith(q)) best = 70;
  else if (padded.includes(` ${q}`)) best = 60;
  else if (!wordStartOnly && name.includes(q)) best = 30;

  const canonName = canonicalizeSynonyms(name);
  const canonQ = canonicalizeSynonyms(q);
  if (canonName !== name || canonQ !== q) {
    let synScore = 0;
    if (canonName === canonQ) synScore = 120;
    else if (canonName.startsWith(`${canonQ} `)) synScore = 100;
    else if (` ${canonName} `.includes(` ${canonQ} `)) synScore = 90;
    if (synScore > best) best = synScore;
  }
  return best;
}

function termNameBonus(name: string, term: string): number {
  const padded = ` ${name} `;
  if (padded.includes(` ${term} `)) return 15;
  const syns = SYNONYMS.get(term);
  if (syns && syns.some((s) => s !== term && padded.includes(` ${s} `))) return 15;
  if (padded.includes(` ${term}`)) return 8;
  return 0;
}

function scoreItemForQuery(item: SearchableArea, q: string, wordStartOnly: boolean): number {
  const terms = q.split(" ");
  if (!terms.every((t) => termMatchesItem(item, t, wordStartOnly))) return -1;
  let score = phraseScore(item.name, q, wordStartOnly);
  if (item.altName) score = Math.max(score, phraseScore(item.altName, q, wordStartOnly));
  for (const t of terms) {
    let bonus = termNameBonus(item.name, t);
    if (item.altName) bonus = Math.max(bonus, termNameBonus(item.altName, t));
    score += bonus;
  }
  score += Math.min(40, Math.log10(1 + item.area.km) * 14);
  return score;
}

/** Controleert in O(n) of de Damerau-Levenshtein-afstand tussen a en b hoogstens 1 is. */
function editDistanceAtMost1(a: string, b: string): boolean {
  const la = a.length;
  const lb = b.length;
  if (Math.abs(la - lb) > 1) return false;
  if (a === b) return true;
  let i = 0;
  const min = Math.min(la, lb);
  while (i < min && a.charCodeAt(i) === b.charCodeAt(i)) i++;
  if (la === lb) {
    let j = i + 1;
    while (j < la && a.charCodeAt(j) === b.charCodeAt(j)) j++;
    if (j === la) return true;
    if (i + 1 < la && a.charCodeAt(i) === b.charCodeAt(i + 1) && a.charCodeAt(i + 1) === b.charCodeAt(i)) {
      let k = i + 2;
      while (k < la && a.charCodeAt(k) === b.charCodeAt(k)) k++;
      return k === la;
    }
    return false;
  }
  const longer = la > lb ? a : b;
  const shorter = la > lb ? b : a;
  for (let j = i; j < shorter.length; j++) {
    if (longer.charCodeAt(j + 1) !== shorter.charCodeAt(j)) return false;
  }
  return true;
}

/**
 * Zoekt skigebieden. Exacte woorden in de naam en grotere gebieden scoren hoger dan
 * deeltreffers of treffers in plaats/regio/land. Bij 0 treffers volgt (tenzij `wordStartOnly`)
 * een lichte typo-tolerante zoekslag (Damerau-Levenshtein <= 1 op termen >= 4 tekens).
 */
export function searchAreas(
  index: SearchableArea[],
  query: string,
  limit = 20,
  opts?: { wordStartOnly?: boolean },
): SkiArea[] {
  const q = normalize(query);
  if (!q) return [];
  const wordStartOnly = !!opts?.wordStartOnly;
  const qAlt = expandUmlauts(query);
  const queries = qAlt !== q ? [q, qAlt] : [q];

  const scored: { area: SkiArea; score: number }[] = [];
  for (const item of index) {
    let best = -1;
    for (const candidate of queries) {
      const s = scoreItemForQuery(item, candidate, wordStartOnly);
      if (s > best) best = s;
    }
    if (best >= 0) scored.push({ area: item.area, score: best });
  }

  if (scored.length === 0 && !wordStartOnly) {
    const terms = q.split(" ");
    if (terms.some((t) => t.length >= 4)) {
      for (const item of index) {
        const nameWords = item.nameWords ?? uniqueWords(item.name, item.altName);
        const words = item.words ?? uniqueWords(item.haystack, item.altHaystack);
        let score = 0;
        let matched = true;
        for (const t of terms) {
          if (termMatchesText(item.name, t, true) || (item.altName && termMatchesText(item.altName, t, true))) {
            score += 70;
          } else if (t.length >= 4 && nameWords.some((w) => editDistanceAtMost1(t, w))) {
            score += 45;
          } else if (termMatchesItem(item, t, false)) {
            score += 25;
          } else if (t.length >= 4 && words.some((w) => editDistanceAtMost1(t, w))) {
            score += 15;
          } else {
            matched = false;
            break;
          }
        }
        if (matched) {
          score += Math.min(40, Math.log10(1 + item.area.km) * 14);
          scored.push({ area: item.area, score });
        }
      }
    }
  }

  scored.sort((a, b) => b.score - a.score);
  return scored.slice(0, limit).map((s) => s.area);
}

/**
 * Het skigebied waar je in staat (bij overlap: het dichtstbijzijnde middelpunt),
 * anders het gebied met het dichtstbijzijnde middelpunt.
 */
export function nearestArea(areas: SkiArea[], lon: number, lat: number): { area: SkiArea; km: number; inside: boolean } | null {
  let best: { area: SkiArea; km: number; inside: boolean } | null = null;
  const cos = Math.cos((lat * Math.PI) / 180);
  for (const a of areas) {
    const inside = lon >= a.b[0] && lon <= a.b[2] && lat >= a.b[1] && lat <= a.b[3];
    const km = Math.hypot((a.p[0] - lon) * 111.32 * cos, (a.p[1] - lat) * 111.32);
    if (!best || (inside && !best.inside) || (inside === best.inside && km < best.km)) best = { area: a, km, inside };
  }
  return best;
}

/** Buitenringen van een gebiedsgrens: [[lon, lat], ...] per ring. */
export type AreaShape = [number, number][][];

/** Ligt het punt binnen (een van) de ringen? (even-oneven-regel) */
export function pointInShape(shape: AreaShape, lon: number, lat: number): boolean {
  return shape.some((ring) => {
    let inside = false;
    for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      const [xi, yi] = ring[i];
      const [xj, yj] = ring[j];
      if (yi > lat !== yj > lat && lon < ((xj - xi) * (lat - yi)) / (yj - yi) + xi) inside = !inside;
    }
    return inside;
  });
}

let shapesPromise: Promise<Record<string, AreaShape>> | null = null;

/** Gebiedsgrenzen (apart bestand, pas geladen als je een gebied opent). */
export async function loadAreaShape(id: string): Promise<AreaShape | null> {
  shapesPromise ??= fetch(`${"https://ski-app.dirkduijvenbode.workers.dev/"}data/ski-area-shapes.json`).then((r) => {
    if (!r.ok) throw new Error(`Gebiedsgrenzen laden mislukt (status ${r.status})`);
    return r.json() as Promise<Record<string, AreaShape>>;
  });
  shapesPromise.catch(() => (shapesPromise = null));
  try {
    return (await shapesPromise)[id] ?? null;
  } catch {
    return null;
  }
}

let indexPromise: Promise<SkiAreaIndex> | null = null;

export function loadSkiAreaIndex(): Promise<SkiAreaIndex> {
  indexPromise ??= fetch(`${"https://ski-app.dirkduijvenbode.workers.dev/"}data/ski-areas.json`).then((r) => {
    if (!r.ok) throw new Error(`Skigebieden laden mislukt (status ${r.status})`);
    return r.json() as Promise<SkiAreaIndex>;
  });
  indexPromise.catch(() => (indexPromise = null));
  return indexPromise;
}
