import { describe, expect, it } from "vitest";
import type { Bookmark, FileSummary } from "./api";
import { visitedBookmarks } from "./bookmarks";

const mark = (id: string, lon: number, lat: number) => ({ id, name: id, lon, lat }) as unknown as Bookmark;
const rec = (line: [number, number][], times: (number | null)[]) =>
  ({ path: "x", lines: [line], times: [times], stats: { startTime: times[0], bbox: null } }) as unknown as FileSummary;

describe("visitedBookmarks", () => {
  it("sadeleştirilmiş düz yolun ortasından geçişi de sayar; ilk an seçilir", () => {
    const road: [number, number][] = [[29, 41], [29.05, 41]];
    const v = visitedBookmarks(
      [mark("orta", 29.025, 41.001), mark("uzak", 29.025, 41.02)],
      [rec(road, [9_000_000, 9_600_000]), rec(road, [1_000_000, 1_600_000]), rec(road, [null, null])],
    );
    expect([...v.keys()]).toEqual(["orta"]);
    expect(v.get("orta")).toBeCloseTo(1_300_000, -3);
    expect(visitedBookmarks([mark("orta", 29.025, 41)], [rec(road, [null, null])]).get("orta")).toBe(0);
  });
});
