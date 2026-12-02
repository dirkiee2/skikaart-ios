import { densify } from "../../shared/data/elevation";
import { currentVectorTemplate } from "../../shared/data/offline";
import { annotatePois, loadAreaPois, type Poi } from "../../shared/data/pois";
import type { AreaData, SkiArea } from "../../shared/types";
import { readJson, writeJson } from "./storage";

const memory = new Map<string, Poi[]>();

/** Hutten, restaurants, uitzichtpunten enz. van een gebied, uit de kaarttegels; bewaard op het toestel. */
export async function loadPlaces(area: SkiArea, data: AreaData): Promise<Poi[]> {
  const known = memory.get(area.id);
  if (known) return known;
  const name = `places/${area.id}.json`;
  try {
    const raw = await loadAreaPois(area.b, await currentVectorTemplate());
    const lines: { name: string; coords: [number, number][] }[] = [];
    for (const f of [...data.runs.features, ...data.lifts.features]) {
      if (f.properties.outside || f.geometry.type !== "LineString") continue;
      const p = f.properties;
      lines.push({ name: p.kind === "run" ? p.label || p.name : p.label, coords: densify(f.geometry.coordinates, 50).points as [number, number][] });
    }
    const list = annotatePois(raw, lines);
    memory.set(area.id, list);
    await writeJson(name, list);
    return list;
  } catch (err) {
    const saved = await readJson<Poi[]>(name);
    if (saved) {
      memory.set(area.id, saved);
      return saved;
    }
    throw err;
  }
}
