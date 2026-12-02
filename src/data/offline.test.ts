import { describe, expect, it, vi } from "vitest";
import type { AreaData, SkiArea } from "../../shared/types";
import {
  isOfflineFull,
  offlineIssues,
  removeAreaOfflineCore,
  retryOfflineMissingCore,
  saveAreaOfflineCore,
  type OfflineDeps,
  type OfflineRecord,
} from "./offlineLogic";

const AREA: SkiArea = {
  id: "ischgl",
  n: "Ischgl / Samnaun",
  c: "AT",
  r: "Tirol",
  l: ["Ischgl"],
  p: [10.29, 46.97],
  b: [10.28, 46.96, 10.30, 46.98],
  km: 239,
  lifts: 45,
  lt: { gondola: 6, chair_lift: 25 },
  rc: "e",
  runs: { easy: [10, 47], intermediate: [30, 143], advanced: [12, 49] },
};

const EMPTY_DATA: AreaData = {
  runs: { type: "FeatureCollection", features: [] },
  lifts: { type: "FeatureCollection", features: [] },
  stations: { type: "FeatureCollection", features: [] },
};

function makeHarness(initial: Record<string, OfflineRecord> = {}) {
  let store: Record<string, OfflineRecord> = structuredClone(initial);
  const deletedPacks: string[] = [];
  const removedListeners: string[] = [];
  let packSeq = 0;

  const deps: OfflineDeps = {
    listRecords: async () => structuredClone(store),
    writeRecords: async (all) => {
      store = structuredClone(all);
    },
    loadAreaData: vi.fn(async () => EMPTY_DATA),
    loadPlaces: vi.fn(async () => []),
    sampleElevation: vi.fn(async () => 2200),
    createPack: vi.fn(async (_area, onProgress) => {
      const id = `pack-${++packSeq}`;
      queueMicrotask(() => onProgress(id, { state: "complete", percentage: 100, completedResourceSize: 42_000_000 }));
      return id;
    }),
    deletePack: vi.fn(async (id) => {
      deletedPacks.push(id);
    }),
    removeListener: vi.fn((id) => {
      removedListeners.push(id);
    }),
    now: () => 1_700_000_000_000,
  };

  return {
    deps,
    getStore: () => store,
    deletedPacks,
    removedListeners,
  };
}

describe("offlineLogic", () => {
  it("bewaart een nieuw gebied volledig en meldt geen ontbrekende onderdelen", async () => {
    const h = makeHarness();
    const rec = await saveAreaOfflineCore(AREA, () => {}, h.deps);

    expect(rec.complete).toBe(true);
    expect(rec.placesOk).toBe(true);
    expect(rec.demFailed).toBe(0);
    expect(rec.demTotal).toBeGreaterThan(0);
    expect(offlineIssues(rec)).toEqual([]);
    expect(isOfflineFull(rec)).toBe(true);
    expect(h.deletedPacks).toEqual([]);
    expect(h.removedListeners).toEqual(["pack-1"]);
  });

  it("meldt eerlijk wanneer plekken of hoogtetegels gedeeltelijk mislukken", async () => {
    const h = makeHarness();
    vi.mocked(h.deps.loadPlaces).mockRejectedValueOnce(new Error("offline"));
    let calls = 0;
    vi.mocked(h.deps.sampleElevation).mockImplementation(async () => {
      if (++calls === 1) throw new Error("tile 503");
      return 2100;
    });

    const rec = await saveAreaOfflineCore(AREA, () => {}, h.deps);

    expect(rec.complete).toBe(true);
    expect(rec.placesOk).toBe(false);
    expect(rec.demFailed).toBe(1);
    expect(isOfflineFull(rec)).toBe(false);
    expect(offlineIssues(rec)).toEqual(["plekken", `hoogtes (1 van ${rec.demTotal} tegels)`]);
  });

  it("behoudt het oude geldige kaartpakket wanneer verversen halverwege mislukt", async () => {
    const old: OfflineRecord = {
      areaId: AREA.id,
      name: AREA.n,
      packId: "pack-oud",
      savedAt: 1_600_000_000_000,
      bytes: 38_000_000,
      complete: true,
      placesOk: true,
      demTotal: 4,
      demFailed: 0,
    };
    const h = makeHarness({ [AREA.id]: old });
    vi.mocked(h.deps.createPack).mockImplementationOnce(async (_area, _onProgress, onError) => {
      const id = "pack-nieuw-kapot";
      queueMicrotask(() => onError(id, new Error("verbinding verbroken")));
      return id;
    });

    await expect(saveAreaOfflineCore(AREA, () => {}, h.deps)).rejects.toThrow("verbinding verbroken");

    // Het oude pakket mag NOOIT zijn verwijderd; het mislukte nieuwe pakket wél opgeruimd.
    expect(h.deletedPacks).toEqual(["pack-nieuw-kapot"]);
    expect(h.removedListeners).toEqual(["pack-nieuw-kapot"]);
    expect(h.getStore()[AREA.id]).toEqual({ ...old, pendingPackId: undefined });
  });

  it("verwijdert het oude kaartpakket pas nadat het nieuwe pakket 100% klaar is", async () => {
    const order: string[] = [];
    const old: OfflineRecord = {
      areaId: AREA.id,
      name: AREA.n,
      packId: "pack-oud",
      savedAt: 1_600_000_000_000,
      bytes: 38_000_000,
      complete: true,
    };
    const h = makeHarness({ [AREA.id]: old });
    const origWrite = h.deps.writeRecords;
    h.deps.writeRecords = async (all) => {
      if (all[AREA.id]?.packId === "pack-1" && all[AREA.id]?.complete) order.push("save-new");
      await origWrite(all);
    };
    h.deps.deletePack = async (id) => {
      order.push(`delete-${id}`);
    };

    const rec = await saveAreaOfflineCore(AREA, () => {}, h.deps);
    expect(rec.packId).toBe("pack-1");
    expect(order).toEqual(["save-new", "delete-pack-oud"]);
  });

  it("herstelt gericht alleen ontbrekende plekken/hoogtes zonder het kaartpakket opnieuw te downloaden", async () => {
    const partial: OfflineRecord = {
      areaId: AREA.id,
      name: AREA.n,
      packId: "pack-goed",
      savedAt: 1_600_000_000_000,
      bytes: 40_000_000,
      complete: true,
      placesOk: false,
      demTotal: 4,
      demFailed: 2,
    };
    const h = makeHarness({ [AREA.id]: partial });

    const rec = await retryOfflineMissingCore(AREA, () => {}, h.deps);

    expect(h.deps.createPack).not.toHaveBeenCalled();
    expect(h.deletedPacks).toEqual([]);
    expect(rec.packId).toBe("pack-goed");
    expect(rec.bytes).toBe(40_000_000);
    expect(rec.placesOk).toBe(true);
    expect(rec.demFailed).toBe(0);
    expect(isOfflineFull(rec)).toBe(true);
  });

  it("ruimt zowel het actieve als een achtergebleven pending-pakket op bij verwijderen", async () => {
    const h = makeHarness({
      [AREA.id]: {
        areaId: AREA.id,
        name: AREA.n,
        packId: "pack-actief",
        pendingPackId: "pack-wees",
        savedAt: 1_600_000_000_000,
        bytes: 40_000_000,
        complete: true,
      },
    });

    await removeAreaOfflineCore(AREA.id, h.deps);
    expect(h.deletedPacks).toEqual(["pack-actief", "pack-wees"]);
    expect(h.getStore()[AREA.id]).toBeUndefined();
  });
});
