import { useEffect, useState } from "react";
import { densify } from "../../shared/data/elevation";
import { sampleEndHeights } from "../../shared/data/routing";
import type { Landmark } from "../../shared/share";
import { runKind } from "../../shared/ui/labels";
import { elevationSampler } from "../data/dem";
import { useApp } from "../state";

/** Herkenningspunten in het gebied ("bij het bergstation van …", "op rode piste 14"). */
export function useLandmarks(): Landmark[] | null {
  const { s, mapData } = useApp();
  const [marks, setMarks] = useState<Landmark[] | null>(null);
  useEffect(() => {
    if (!mapData || !s.area) return setMarks(null);
    let alive = true;
    const rc = s.area.rc;
    sampleEndHeights(mapData, (lon, lat) => elevationSampler.elevation(lon, lat)).then((heights) => {
      const out: Landmark[] = [];
      for (const f of mapData.lifts.features) {
        const c = f.geometry.coordinates;
        const { start, end } = heights(c);
        const label = f.properties.label || "de lift";
        const [bottom, top] = start <= end ? [c[0], c[c.length - 1]] : [c[c.length - 1], c[0]];
        out.push({ kind: "bottom", label, lon: bottom[0], lat: bottom[1] }, { kind: "top", label, lon: top[0], lat: top[1] });
      }
      for (const f of mapData.runs.features) {
        if (f.geometry.type !== "LineString" || f.properties.outside || !(f.properties.name || f.properties.ref)) continue;
        const label = `${runKind(f.properties, rc)} ${f.properties.label}`;
        for (const p of densify(f.geometry.coordinates, 40).points) out.push({ kind: "run", label, lon: p[0], lat: p[1] });
      }
      if (alive) setMarks(out);
    });
    return () => {
      alive = false;
    };
  }, [mapData, s.area]);
  return marks;
}
