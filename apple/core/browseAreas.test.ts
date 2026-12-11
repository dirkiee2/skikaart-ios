import { describe, expect, it } from "vitest";
import type { SkiArea } from "../../shared/types";
import { browseAreasInView } from "./browseAreas";

const area = (id: string, b: [number, number, number, number], p: [number, number], km = 10) =>
  ({ id, n: id, b, p, km }) as unknown as SkiArea;

// Groot gebied met het middelpunt ver van de oostrand (zoals de Zillertal Arena), een buurgebied met een
// ruwe omtrek die over die rand loopt (zoals KitzSki) en een gebied ver weg.
const groot = area("groot", [11.88, 47.13, 12.17, 47.32], [12.02, 47.23], 123);
const ruw = area("ruw", [12.04, 47.15, 12.61, 47.54], [12.32, 47.34], 186);
const ver = area("ver", [13.0, 47.0, 13.2, 47.2], [13.1, 47.1], 300);

/** Kaartbeeld van ongeveer zoom 14 rond een punt. */
const view = (lon: number, lat: number, half = 0.017): [number, number, number, number] => [
  lon - half,
  lat - half * 1.5,
  lon + half,
  lat + half * 1.5,
];

describe("browseAreasInView", () => {
  it("houdt een groot gebied vast als je inzoomt op zijn rand", () => {
    const ids = browseAreasInView([groot, ruw, ver], view(12.1, 47.2), 5).map((a) => a.id);
    expect(ids).toEqual(["groot"]);
  });

  it("neemt een gebied met een ruwe omtrek niet mee als zijn middelpunt ver weg ligt", () => {
    const ids = browseAreasInView([ruw, groot], view(12.16, 47.22), 5).map((a) => a.id);
    expect(ids).not.toContain("ruw");
  });

  it("laat de bestaande keuze staan als het gebied al meedoet", () => {
    const ids = browseAreasInView([groot, ruw], view(12.02, 47.23, 0.2), 5).map((a) => a.id);
    expect(ids[0]).toBe("ruw"); // grootste eerst, zoals in de gedeelde code
    expect(ids).toContain("groot");
  });

  it("respecteert uitsluiten en de limiet", () => {
    expect(browseAreasInView([groot, ruw], view(12.1, 47.2), 5, "groot")).toEqual([]);
    // Valt het eigen gebied buiten de limiet, dan gaat het toch voor.
    expect(browseAreasInView([groot, ruw], view(12.02, 47.23, 0.2), 1).map((a) => a.id)).toEqual(["groot"]);
  });

  it("geeft niets buiten elk gebied", () => {
    expect(browseAreasInView([groot, ruw, ver], view(14.0, 48.0), 5)).toEqual([]);
  });
});
