import { describe, expect, it } from "vitest";
import type { Detail, FileSummary, Leg } from "./api";
import { applyModes, isMixed, legRange, legsOf, MODES, modeTotals, modeValues, setLegModes } from "./legs";

const legs: Leg[] = [
  { start: 0, end: 600_000, mode: "foot", distanceM: 700 },
  { start: 600_000, end: 1_800_000, mode: "vehicle", distanceM: 9000 },
];

describe("legs", () => {
  it("maps detail points to modes and ranges", () => {
    const detail = { time: [0, 300_000, 900_000, 1_800_000, null, 2_000_000] } as unknown as Detail;
    expect(modeValues(detail, legs)).toEqual([0, 0, MODES.indexOf("vehicle"), MODES.indexOf("vehicle"), null, null]);
    expect(legRange(detail, legs[1])).toEqual([2, 3]);
    expect(isMixed(legs)).toBe(true);
    expect(isMixed([legs[0]])).toBe(false);
  });

  it("sums modes inside the date filter", () => {
    const s = { legs, timeZone: "UTC" } as unknown as FileSummary;
    const t = modeTotals([s, s]);
    expect(t.vehicle).toEqual({ m: 18000, ms: 2_400_000 });
    expect(modeTotals([s], "1970-01-02", "").foot.m).toBe(0);
  });

  it("applies manual modes, splitting legs only where it matters", () => {
    // Sınırlar birkaç saniye oynasa da bölüm bütünüyle o türdür.
    expect(applyModes(legs, [{ from: 610_000, to: 1_790_000, mode: "train" }])).toEqual([legs[0], { ...legs[1], mode: "train" }]);
    const cut = applyModes(legs, [{ from: 1_200_000, to: 1_800_000, mode: "ferry" }]);
    expect(cut.map((l) => [l.mode, l.start, l.end, l.distanceM])).toEqual([
      ["foot", 0, 600_000, 700],
      ["vehicle", 600_000, 1_200_000, 4500],
      ["ferry", 1_200_000, 1_800_000, 4500],
    ]);
    // Komşusuyla aynı türe çevrilen bölüm onunla birleşir.
    expect(applyModes(legs, [{ from: 0, to: 600_000, mode: "vehicle" }])).toHaveLength(1);
    expect(applyModes(legs, [{ from: 5_000_000, to: 6_000_000, mode: "bike" }])).toBe(legs);
    const s = { legs, timeZone: "UTC" } as unknown as FileSummary;
    setLegModes([{ from: 600_000, to: 1_800_000, mode: "train" }]);
    expect(modeTotals([s]).train.m).toBe(9000);
    expect(legsOf(s)).toBe(legsOf(s));
    setLegModes([]);
    expect(legsOf(s)).toBe(legs);
  });
});
