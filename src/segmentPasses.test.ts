import { describe, expect, it } from "vitest";
import type { FileSummary } from "./api";
import { pathLength, segmentPasses } from "./segmentPasses";

const LAT = 41;
const M_LON = 1 / (111_320 * Math.cos((LAT * Math.PI) / 180));
const M_LAT = 1 / 111_320;
type P = [number, number];
const pt = (xM: number, yM = 0): P => [29 + xM * M_LON, LAT + yM * M_LAT];

/** (x, y) metre noktalarından, saniyede `v` metreyle giden kayıt. */
function rec(path: string, ptsM: [number, number][], t0: number, v = 10, pauses: Record<number, number> = {}): FileSummary {
  const line = ptsM.map(([x, y]) => pt(x, y));
  const times: number[] = [t0];
  for (let i = 1; i < line.length; i++) {
    const d = Math.hypot(ptsM[i][0] - ptsM[i - 1][0], ptsM[i][1] - ptsM[i - 1][1]);
    times.push(times[i - 1] + (d / v) * 1000 + (pauses[i] ?? 0));
  }
  const lons = line.map((p) => p[0]);
  const lats = line.map((p) => p[1]);
  return {
    path,
    lines: [line],
    times: [times],
    stats: { bbox: [Math.min(...lons), Math.min(...lats), Math.max(...lons), Math.max(...lats)] },
  } as unknown as FileSummary;
}
const along = (x0: number, x1: number, y = 0, step = 50): [number, number][] => {
  const n = Math.round(Math.abs(x1 - x0) / step);
  return Array.from({ length: n + 1 }, (_, k) => [x0 + ((x1 - x0) * k) / n, y]);
};

const seg: P[] = along(0, 2000, 0, 100).map(([x]) => pt(x));

describe("tekrarlanan yol geçişleri", () => {
  it("aynı yönde geçişleri süreleriyle bulur", () => {
    const plain = rec("/a", along(-500, 2500), 1_000_000);
    const reverse = rec("/b", along(2500, -500), 2_000_000);
    // Ortada 300 m kuzeyden dolanan başka yol.
    const detour = rec("/c", [...along(-500, 600), ...along(700, 1300, 300), ...along(1400, 2500)], 3_000_000);
    // Gidip dönüp yeniden gider: iki geçiş.
    const twice = rec("/d", [...along(-500, 2500), ...along(2500, -500, 20), ...along(-500, 2500)], 4_000_000);
    // Yolun ortasında 10 dakika mola.
    const pause = rec("/e", along(-500, 2500), 9_000_000, 10, { 30: 600_000 });
    const res = segmentPasses([plain, reverse, detour, twice, pause], seg);
    expect(res.map((r) => r.path)).toEqual(["/e", "/d", "/d", "/a"]);
    const a = res.find((r) => r.path === "/a")!;
    expect(a.durationMs).toBeCloseTo(200_000, -3);
    expect(res[0].durationMs).toBeCloseTo(800_000, -3);
    expect(pathLength(seg)).toBeCloseTo(2000, -1);
  });

  it("kayıt boşluğunun iki yanına düşen parça da bulunur", () => {
    const whole = rec("/h", along(-500, 2500), 5_000_000);
    // 1000 m'de bölünmüş çizgi (tünel): ikinci yarı 5 dk sonra.
    const k = whole.lines[0].findIndex((p) => p[0] >= pt(1000)[0]);
    const t = whole.times[0];
    const split = {
      ...whole,
      lines: [whole.lines[0].slice(0, k), whole.lines[0].slice(k)],
      times: [t.slice(0, k), t.slice(k).map((x) => (x == null ? x : x + 300_000))],
    } as FileSummary;
    const res = segmentPasses([split], seg);
    expect(res).toHaveLength(1);
    expect(res[0].durationMs).toBeCloseTo(500_000, -3);
  });

  it("zamansız ya da uzaktaki kayıtlar atlanır", () => {
    const far = rec("/f", along(-500, 2500, 5000), 0);
    const timeless = { ...rec("/g", along(-500, 2500), 0), times: [] };
    expect(segmentPasses([far, timeless], seg)).toEqual([]);
  });
});
