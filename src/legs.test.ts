import { describe, expect, it } from "vitest";
import type { Detail, FileSummary, Leg } from "./api";
import { isMixed, legRange, modeTotals, modeValues } from "./legs";

const legs: Leg[] = [
  { start: 0, end: 600_000, mode: "foot", distanceM: 700 },
  { start: 600_000, end: 1_800_000, mode: "vehicle", distanceM: 9000 },
];

describe("legs", () => {
  it("maps detail points to modes and ranges", () => {
    const detail = { time: [0, 300_000, 900_000, 1_800_000, null, 2_000_000] } as unknown as Detail;
    expect(modeValues(detail, legs)).toEqual([0, 0, 2, 2, null, null]);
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
});
