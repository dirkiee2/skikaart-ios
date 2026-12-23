import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import vm from "node:vm";
import { describe, expect, it } from "vitest";
import type { SkiCore as SkiCoreType } from "./entry";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "../..");
const bundlePath = resolve(root, "apple/Skikaart/Resources/SkiCore.js");
const fixturePath = resolve(here, "fixtures/mini-area.json");
const goldenPath = resolve(here, "fixtures/golden.json");

/** Deterministische hoogtemodel-functie (exact gelijk aan Swift in SkiCoreTests.swift). */
function syntheticElevation(_lon: number, lat: number): number {
  return 1500 + (lat - 47.0) * 40_000;
}

function loadBareCore(): typeof SkiCoreType {
  if (!existsSync(bundlePath)) {
    throw new Error("SkiCore.js ontbreekt; draai eerst `npm run build:core`.");
  }
  const code = readFileSync(bundlePath, "utf8");
  // Kale ECMAScript-sandbox (zonder TextDecoder, URLSearchParams, fetch, Buffer of console),
  // zoals een lege JavaScriptCore JSContext op iOS.
  const sandbox = vm.createContext({});
  vm.runInContext(code, sandbox, { filename: "SkiCore.js" });
  return (sandbox as unknown as { SkiCore: typeof SkiCoreType }).SkiCore;
}

function callAsync(core: typeof SkiCoreType, method: string, args: unknown[], elev = syntheticElevation): Promise<unknown> {
  return new Promise((resolvePromise, rejectPromise) => {
    core.callAsync(
      method,
      JSON.stringify(args),
      elev,
      (json) => resolvePromise(JSON.parse(json)),
      (err) => rejectPromise(new Error(err)),
    );
  });
}

function round(n: number, digits = 4): number {
  const f = 10 ** digits;
  return Math.round(n * f) / f;
}

describe("SkiCore (kale JavaScriptCore-sandbox & gouden uitkomsten)", () => {
  it("draait zonder Web-API-globals en levert exacte gouden uitkomsten", async () => {
    const core = loadBareCore();
    const fixture = JSON.parse(readFileSync(fixturePath, "utf8"));

    const loadedAreaCount = core.loadAreas(JSON.stringify(fixture.areas));
    const searchIschgl = JSON.parse(core.searchAreas("ischgl", 10)).map((a: { id: string }) => a.id);
    const nearest = JSON.parse(core.nearestArea(10.295, 47.008));
    const nearby = JSON.parse(core.nearbyAreas("ischgl-mini", 6, 25)).map((a: { id: string }) => a.id);
    const placeText = core.areaPlace(JSON.stringify(fixture.areas[0]));
    const comp = JSON.parse(core.composition(JSON.stringify(fixture.areas[0])));

    const loadSummary = JSON.parse(core.loadArea("ischgl-mini", JSON.stringify(fixture.areaData), null, "e"));
    const runs = JSON.parse(core.listedRuns());
    const lifts = JSON.parse(core.listedLifts());
    const filteredRedRuns = JSON.parse(core.filterRuns("rood")).map((r: { key: string }) => r.key);
    const filteredLifts = JSON.parse(core.filterLifts("flimjoch")).map((l: { id: string }) => l.id);

    const profile14 = (await callAsync(core, "profileStatsForRun", ["14", true])) as {
      length: number;
      top: number;
      bottom: number;
      vertical: number;
      avgGradient: number;
      maxGradient: number;
      series: { distances: number[]; heights: number[] };
    };
    const start14 = await callAsync(core, "runStartEndpoint", ["14"]);
    const bottomA1 = await callAsync(core, "liftBottomEndpoint", ["l-a1"]);

    const routeAll = (await callAsync(core, "planRoute", [
      { label: "Dalstation", lon: 10.29, lat: 47.0 },
      { label: "Pardatschgrat", lon: 10.302, lat: 47.02 },
      "all",
    ])) as { ok: boolean; result?: { seconds: number }; legs?: { kind: string; meters: number }[] };

    const routeDownEasy = (await callAsync(core, "planRoute", [
      { label: "Top", lon: 10.302, lat: 47.02 },
      { label: "Dal", lon: 10.29, lat: 47.0 },
      "easy",
    ])) as { ok: boolean; result?: { seconds: number }; legs?: { kind: string; hardest?: string; meters: number }[] };

    const annotatedPois = JSON.parse(core.annotatePois(JSON.stringify(fixture.pois), 150));
    const searchedPois = JSON.parse(core.searchPois(JSON.stringify(annotatedPois), "eten", 10, 10.295, 47.012));

    const link = core.sharedLink(
      "https://ski-app.skikaart.workers.dev/",
      JSON.stringify({ kind: "ontmoet", lon: 10.295, lat: 47.012, name: "Idalp Restaurant", area: "ischgl-mini", time: "12:30" }),
    );
    const parsedLink = JSON.parse(core.parseShared(link.split("#")[1] ?? ""));

    const style = JSON.parse(core.nativeBaseStyle());
    const diffBlue = JSON.parse(core.difficultyStyle("easy", "e"));
    const liftLabel = core.liftTypeLabel("chair_lift", 8);
    const tiles12 = JSON.parse(core.tileRange(JSON.stringify(fixture.areas[0].b), 12));

    const actual = {
      loadedAreaCount,
      searchIschgl,
      nearestAreaId: nearest?.area?.id ?? null,
      nearby,
      placeText,
      compositionKeys: comp.map((c: { key: string; km: number }) => ({ key: c.key, km: c.km })),
      loadSummary,
      runKeys: runs.map((r: { key: string }) => r.key),
      liftIds: lifts.map((l: { id: string }) => l.id),
      filteredRedRuns,
      filteredLifts,
      profile14: {
        length: round(profile14.length, 2),
        top: round(profile14.top, 2),
        bottom: round(profile14.bottom, 2),
        vertical: round(profile14.vertical, 2),
        avgGradient: round(profile14.avgGradient, 2),
        pointCount: profile14.series.distances.length,
      },
      start14,
      bottomA1,
      routeAll: {
        ok: routeAll.ok,
        seconds: round(routeAll.result?.seconds ?? 0, 1),
        legKinds: (routeAll.legs ?? []).map((l) => l.kind),
      },
      routeDownEasy: {
        ok: routeDownEasy.ok,
        seconds: round(routeDownEasy.result?.seconds ?? 0, 1),
        legKinds: (routeDownEasy.legs ?? []).map((l) => l.kind),
        hardest: routeDownEasy.legs?.find((l) => l.kind === "ski")?.hardest ?? null,
      },
      annotatedOnSlopeIds: annotatedPois.filter((p: { onSlope?: boolean }) => p.onSlope).map((p: { id: string }) => p.id),
      searchedPoiIds: searchedPois.map((p: { id: string }) => p.id),
      sharedLink: link,
      parsedLink,
      baseStyleHasContours: "contours" in style.sources,
      baseStyleLayerCount: style.layers.length,
      diffBlue,
      liftLabel,
      tiles12Count: tiles12.length,
    };

    if (process.env.UPDATE_GOLDEN === "1" || !existsSync(goldenPath)) {
      writeFileSync(goldenPath, `${JSON.stringify(actual, null, 2)}\n`, "utf8");
    }

    const expected = JSON.parse(readFileSync(goldenPath, "utf8"));
    expect(actual).toEqual(expected);

    // Extra sanity assertions zodat de gouden uitkomst niet per ongeluk leeg is.
    expect(actual.loadedAreaCount).toBe(2);
    expect(actual.runKeys).toEqual(["1", "14", "34"]);
    expect(actual.liftIds).toEqual(["l-a1", "l-b2"]);
    expect(actual.filteredRedRuns).toEqual(["14"]);
    expect(actual.routeAll.ok).toBe(true);
    expect(actual.routeAll.legKinds).toEqual(["lift", "lift"]);
    expect(actual.routeDownEasy.ok).toBe(true);
    expect(actual.routeDownEasy.legKinds).toEqual(["ski"]);
    expect(actual.baseStyleHasContours).toBe(false);
    expect(actual.parsedLink?.kind).toBe("ontmoet");
    expect(actual.parsedLink?.time).toBe("12:30");
  });

  it("levert kaartbronnen voor meerdere gebieden zonder de geladen gebiedsstatus te wijzigen", () => {
    const core = loadBareCore();
    const fixture = JSON.parse(readFileSync(fixturePath, "utf8"));
    core.loadAreas(JSON.stringify(fixture.areas));
    core.loadArea("ischgl-mini", JSON.stringify(fixture.areaData), null, "e");
    const runsBefore = core.listedRuns();

    const entries = [{ area: fixture.areas[0], data: fixture.areaData }];
    const merged = JSON.parse(core.mergedAreasGeoJSON(JSON.stringify(entries)));
    const runs = JSON.parse(merged.runs);
    const lifts = JSON.parse(merged.lifts);
    expect(runs.features.length).toBe(fixture.areaData.runs.features.length);
    expect(lifts.features.length).toBe(fixture.areaData.lifts.features.length);
    for (const f of runs.features) {
      expect(f.properties.area).toBe(fixture.areas[0].id);
      expect(f.properties.selKey).toBe(`${fixture.areas[0].id}|${f.properties.group}`);
      expect(typeof f.properties.color).toBe("string");
    }
    expect(core.listedRuns()).toBe(runsBefore);

    const places = JSON.parse(core.placesGeoJSON(JSON.stringify(fixture.pois), "ischgl-mini"));
    expect(places.features.length).toBeGreaterThan(0);
    for (const f of places.features) {
      expect(f.properties.icon).toBe(`poi-${f.properties.kind}`);
      expect(f.properties.area).toBe("ischgl-mini");
    }

    const style = JSON.parse(core.fullNativeMapStyle("e"));
    const placesLayer = style.layers.find((l: { id: string }) => l.id === "places-dots");
    const placesDetailLayer = style.layers.find((l: { id: string }) => l.id === "places-dots-detail");
    expect(placesLayer.type).toBe("symbol");
    expect(placesLayer.layout["icon-image"]).toEqual(["get", "icon"]);
    expect(placesDetailLayer.type).toBe("symbol");

    const darkStyle = JSON.parse(core.fullNativeMapStyle("e", true));
    const darkBg = darkStyle.layers.find((l: { id: string }) => l.id === "background");
    const darkLifts = darkStyle.layers.find((l: { id: string }) => l.id === "lift-lines");
    expect(darkBg.paint["background-color"]).toBe("#0f1722");
    expect(darkLifts.paint["line-color"]).toBe("#d0dae6");

    const tilePlan = JSON.parse(core.areaPoiTiles(JSON.stringify(fixture.areas[0].b), 10.295, 47.01, 14, 160));
    expect(tilePlan.tiles.length).toBeGreaterThan(0);
    expect(tilePlan.truncated).toBe(false);

    const extraPois = [
      { id: "r1", name: "Paznauner Thaya", kind: "restaurant", lon: 10.283, lat: 46.982, onSlope: true },
      { id: "r2", name: "Höllboden", kind: "restaurant", lon: 10.305, lat: 46.976, onSlope: true },
      { id: "pl1", name: "Idalpe", kind: "place", lon: 10.312, lat: 46.981, onSlope: true },
      { id: "sh1", name: "Ski Rental", kind: "shop", lon: 10.291, lat: 47.012, onSlope: false },
    ];
    const tajaHits = JSON.parse(core.searchPois(JSON.stringify(extraPois), "paznauner taja", 10, null, null));
    expect(tajaHits.map((p: { id: string }) => p.id)).toContain("r1");
    const hoellHits = JSON.parse(core.searchPois(JSON.stringify(extraPois), "hoellboden", 10, null, null));
    expect(hoellHits.map((p: { id: string }) => p.id)).toContain("r2");
    const idalpeHits = JSON.parse(core.searchPois(JSON.stringify(extraPois), "idalpe", 10, null, null));
    expect(idalpeHits[0]?.id).toBe("pl1");
    expect(core.poiKindLabel("place")).toBe("Buurtschap of gebiedsdeel");

    // Geskiede pistes (#7) + kaartlaag
    const skiedLayer = style.layers.find((l: { id: string }) => l.id === "skied-runs-glow");
    expect(skiedLayer?.source).toBe("skied-runs");
    const skiedGeo = JSON.parse(core.skiedRunsGeoJSON(JSON.stringify(["14", "1"])));
    expect(skiedGeo.features.length).toBe(2);

    // Automatische piste- & liftherkenning (#3)
    const segInputs = [
      {
        id: "lift-1",
        kind: "lift",
        coords: [
          [10.2901, 47.0002],
          [10.2925, 47.0061],
          [10.2949, 47.0119],
        ],
      },
      {
        id: "run-1",
        kind: "run",
        coords: [
          [10.3019, 47.0198],
          [10.2991, 47.0161],
          [10.2952, 47.0122],
        ],
      },
      {
        id: "run-offpiste",
        kind: "run",
        coords: [
          [10.35, 47.05],
          [10.36, 47.06],
          [10.37, 47.07],
        ],
      },
    ];
    const matched = JSON.parse(core.matchTrackSegments(JSON.stringify(segInputs)));
    expect(matched.length).toBe(2);
    expect(matched.find((m: { segmentId: string }) => m.segmentId === "lift-1")?.name).toBe("Silvrettabahn");
    expect(matched.find((m: { segmentId: string }) => m.segmentId === "run-1")?.key).toBe("14");
    expect(matched.find((m: { segmentId: string }) => m.segmentId === "run-1")?.ref).toBe("14");

    // Ook zonder geladen gebied via matchTrackSegmentsWithAreaData
    core.clearLoadedArea();
    const matchedOffline = JSON.parse(
      core.matchTrackSegmentsWithAreaData(JSON.stringify(fixture.areaData), "e", JSON.stringify(segInputs)),
    );
    expect(matchedOffline.length).toBe(2);
    expect(matchedOffline.find((m: { segmentId: string }) => m.segmentId === "run-1")?.key).toBe("14");
  });

  it("native stijl bevat de vullaag van de pistekiezer onder de pistenamen", () => {
    const core = loadBareCore();
    for (const dark of [false, true]) {
      const style = JSON.parse(core.fullNativeMapStyle("e", dark));
      expect(style.sources["run-fill"].type).toBe("geojson");
      const ids = style.layers.map((l: { id: string }) => l.id);
      const at = (id: string) => ids.indexOf(id);
      expect(at("run-casing")).toBeGreaterThanOrEqual(0);
      expect(at("run-fill-casing")).toBeGreaterThan(at("run-casing"));
      for (const l of style.layers.slice(at("run-casing") + 1, at("run-fill-casing"))) {
        expect(l.type).not.toBe("symbol");
      }
      for (const id of ["peaks", "places"]) {
        if (at(id) >= 0) expect(at("run-fill-points")).toBeLessThan(at(id));
      }
      expect(at("run-fill")).toBe(at("run-fill-casing") + 1);
      expect(at("run-fill-points")).toBe(at("run-fill") + 1);
      expect(at("run-fill-points")).toBeLessThan(at("run-labels"));
      const fill = style.layers[at("run-fill")];
      expect(fill.paint["line-color"]).toEqual(["get", "color"]);
      expect(style.layers[at("run-fill-points")].paint["circle-radius"]).toEqual(["match", ["get", "role"], "start", 6, 4.5]);
    }
  });
});

it("toont geen half hoogteprofiel als een hoogtetegel ontbreekt", async () => {
  const core = loadBareCore();
  const { areas, areaData } = JSON.parse(readFileSync(fixturePath, "utf8"));
  core.loadAreas(JSON.stringify(areas));
  core.loadArea(areas[0].id, JSON.stringify(areaData), null, "e");
  const lift = areaData.lifts.features[0];
  const calls: [string, unknown[]][] = [["profileStatsForRun", ["14", true]], ["profileStatsForLift", [lift.properties.id]]];
  for (const [method, args] of calls) {
    let asked = 0;
    // Alleen de eerste hoogte ontbreekt: vroeger werd dat een val van ruim duizend meter.
    expect(await callAsync(core, method, args, (lon, lat) => (asked++ === 0 ? 0 : syntheticElevation(lon, lat)))).toBeNull();
    expect(await callAsync(core, method, args, () => 0)).toBeNull();
    // Na het laden van de tegel is het profiel compleet.
    expect(await callAsync(core, method, args)).not.toBeNull();
  }
});

it("telt de pistes van een gebied zoals de pistelijst, zonder het geladen gebied te wijzigen", () => {
  const core = loadBareCore();
  const { areas, areaData } = JSON.parse(readFileSync(fixturePath, "utf8"));
  const data = JSON.stringify(areaData);
  expect(core.loadAreas(JSON.stringify(areas))).toBeGreaterThan(0);
  const before = JSON.parse(core.runKeysWithAreaData(data, null));
  expect(core.listedRuns()).toBe("[]");
  core.loadArea(areas[0].id, data, null, "e");
  expect(before.length).toBeGreaterThan(0);
  expect(before).toEqual(JSON.parse(core.listedRuns()).map((r: { key: string }) => r.key));
});

describe("Routes met harde grenzen", () => {
  function oneRun(difficulty: string, pisteType = "downhill") {
    const core = loadBareCore();
    const { areas, areaData } = JSON.parse(readFileSync(fixturePath, "utf8"));
    const run = areaData.runs.features[0];
    Object.assign(run.properties, { difficulty, pisteType });
    areaData.runs.features = [run];
    areaData.lifts.features = [];
    core.loadAreas(JSON.stringify(areas));
    core.loadArea(areas[0].id, JSON.stringify(areaData), null, "e");
    const top = { lon: 10.295, lat: 47.012 };
    const bottom = { lon: 10.29, lat: 47 };
    return (mode: string, uphill = false, elev = syntheticElevation) =>
      new Promise<{ ok: boolean; error?: string }>((resolve, reject) => {
        const points = uphill ? [bottom, top] : [top, bottom];
        core.callAsync("planRoute", JSON.stringify([...points, mode]), elev,
          (json) => resolve(JSON.parse(json)), (err) => reject(new Error(err)));
      });
  }
  it.each(["intermediate", "advanced", "unknown", "freeride", "extreme"])("sluit %s uit bij alleen blauw", async (difficulty) => {
    expect((await oneRun(difficulty)("easy-strict")).ok).toBe(false);
  });
  it("verbergt geen moeilijke verbinding en laat geen freeride toe bij Snelste", async () => {
    expect((await oneRun("advanced", "connection")("easy-strict")).ok).toBe(false);
    expect((await oneRun("advanced")("intermediate")).ok).toBe(false);
    expect((await oneRun("freeride")("all")).ok).toBe(false);
  });
  it("herberekent bij ontbrekende en herstelde hoogtes", async () => {
    const plan = oneRun("easy");
    expect((await plan("easy-strict", true, () => 0)).error).toBe("missing-elevation");
    expect((await plan("easy-strict", true)).ok).toBe(false);
    expect((await plan("easy-strict")).ok).toBe(true);
    expect((await plan("easy-strict", false, () => 0)).ok).toBe(false);
  });
});

it("toont ook naamloze stukken op de kaart en beperkt de zoom tot het gekozen gebied", () => {
  const core = loadBareCore();
  const { areas, areaData } = JSON.parse(readFileSync(fixturePath, "utf8"));
  const part = areaData.runs.features[0];
  Object.assign(part.properties, { label: "", name: "", ref: "", difficulty: "novice" });
  part.geometry = { type: "LineString", coordinates: [[10.29, 47.01], [10.3, 47]] };
  const outside = structuredClone(part);
  Object.assign(outside.properties, { id: "extra", outside: true });
  outside.geometry.coordinates[0] = [11, 48];
  areaData.runs.features = [part, outside];
  core.loadAreas(JSON.stringify(areas));
  core.loadArea(areas[0].id, JSON.stringify(areaData), null, "e");
  const color = JSON.parse(core.difficultyStyle("novice", "e")).hex;
  expect(JSON.parse(core.listedRuns())).toEqual([]);
  expect(JSON.parse(core.colorBounds(areas[0].id, color))).toEqual([10.29, 47, 10.3, 47.01]);
  expect(JSON.parse(core.colorBounds(areas[1].id, color))).toBeNull();
  expect(JSON.parse(core.colorBounds(areas[0].id, "#000000"))).toBeNull();
});

it("kiest bij een offline download de tegels van het te bewaren gebied", () => {
  const { areas, areaData } = JSON.parse(readFileSync(fixturePath, "utf8"));
  const core = loadBareCore();
  core.loadAreas(JSON.stringify(areas));
  core.loadArea(areas[0].id, JSON.stringify(areaData), null, "e");
  const plan = (data?: string) => JSON.parse(core.areaPoiTiles(JSON.stringify(areas[0].b), 10.295, 47.01, 14, 160, data));
  const original = plan();
  const smallerArea = structuredClone(areaData);
  smallerArea.stations.features = [];
  smallerArea.lifts.features = [];
  smallerArea.runs.features = [areaData.runs.features[0]];
  const download = plan(JSON.stringify(smallerArea));
  expect(download.tiles.length).toBeGreaterThan(0);
  expect(download.tiles.length).toBeLessThan(original.tiles.length);
  expect(plan()).toEqual(original);
});
