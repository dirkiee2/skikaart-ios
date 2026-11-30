import { groupRuns, listedLifts, listedRuns, type RunGroup } from "../../shared/data/groups";
import { prepare, type SearchableArea } from "../../shared/data/skiAreas";
import type { AreaData, LiftFeature, SkiArea, SkiAreaIndex } from "../../shared/types";
import { WEB_BASE } from "../theme";
import { cachedJson, readJson } from "./storage";

let indexPromise: Promise<{ areas: SkiArea[]; byId: Map<string, SkiArea>; searchable: SearchableArea[] }> | null = null;

/** Alle skigebieden ter wereld (±4.000), uit de web-app; ook offline uit de bewaarde kopie. */
export function loadIndex() {
  indexPromise ??= cachedJson<SkiAreaIndex>(`${WEB_BASE}data/ski-areas.json`, "ski-areas.json").then((idx) => ({
    areas: idx.areas,
    byId: new Map(idx.areas.map((a) => [a.id, a])),
    searchable: prepare(idx.areas),
  }));
  indexPromise.catch(() => (indexPromise = null));
  return indexPromise;
}

export interface LoadedArea {
  area: SkiArea;
  data: AreaData;
  groups: Map<string, RunGroup>;
  runs: RunGroup[];
  lifts: LiftFeature[];
  fromCache: boolean;
}

const memory = new Map<string, LoadedArea>();

function prepareArea(area: SkiArea, data: AreaData, fromCache: boolean): LoadedArea {
  const groups = groupRuns(data);
  return { area, data, groups, runs: listedRuns(groups), lifts: listedLifts(data), fromCache };
}

/** Pistes, liften en stations van één gebied (vooraf berekend per gebied, ±30 kB). */
export async function loadArea(area: SkiArea): Promise<LoadedArea> {
  const known = memory.get(area.id);
  if (known) return known;
  const name = `areas/${area.id}.json`;
  let fromCache = false;
  let data: AreaData;
  try {
    data = await cachedJson<AreaData>(`${WEB_BASE}data/areas/${area.id}.json`, name);
  } catch (err) {
    const saved = await readJson<AreaData>(name);
    if (!saved) throw err;
    data = saved;
    fromCache = true;
  }
  const loaded = prepareArea(area, data, fromCache);
  memory.set(area.id, loaded);
  return loaded;
}
