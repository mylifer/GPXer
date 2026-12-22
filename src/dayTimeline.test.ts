import { describe, expect, it } from "vitest";
import type { FileSummary } from "./api";
import { dayTimeline } from "./dayTimeline";
import { setTzMode } from "./format";

const H = 3_600_000;
const M = 60_000;

describe("dayTimeline", () => {
  it("splits a day into stops, moves and unrecorded time", () => {
    setTzMode("record");
    // İstanbul 1 Mayıs 2023: 08:00–18:00 kayıt; 12:00–13:00 mola. (UTC+3)
    const day0 = Date.UTC(2023, 4, 1, 5);
    const s = {
      path: "a",
      timeZone: "Europe/Istanbul",
      stats: { startTime: day0, endTime: day0 + 10 * H },
      stops: [{ lat: 40, lon: 30, start: day0 + 4 * H, durationMs: H }],
      hours: Array.from({ length: 10 }, (_, k) => [day0 + k * H, k === 4 ? 0 : 50_000, k === 4 ? 0 : H]),
      visits: [
        [day0, "TR", "İstanbul"],
        [day0 + 4 * H, "TR", "Bolu"],
        [day0 + 9 * H, "TR", "Ankara"],
      ],
      gaps: [],
    } as unknown as FileSummary;
    const items = dayTimeline([s, { ...s, path: "kopya" }], "2023-05-01", []);
    expect(items.map((x) => x.kind)).toEqual(["none", "move", "stop", "move", "none"]);
    const [, m1, st, m2] = items;
    expect(st.kind === "stop" && st.place).toBe("Bolu");
    expect(m1.kind === "move" && Math.round(m1.distanceM / 1000)).toBe(200);
    expect(m1.kind === "move" && m1.from).toBe("İstanbul");
    expect(m2.kind === "move" && m2.to).toBe("Ankara");
    expect(st.end - st.start).toBe(60 * M);
    setTzMode("local");
  });
});

describe("dayTimeline: saat dilimi ve ayrı etkinlikler", () => {
  const rec = (path: string, zone: string, start: number, end: number, hours: [number, number, number][]) =>
    ({ path, timeZone: zone, stats: { startTime: start, endTime: end }, stops: [], hours, visits: [], gaps: [] }) as unknown as FileSummary;
  const moved = (items: ReturnType<typeof dayTimeline>) => items.reduce((a, x) => a + (x.kind === "move" ? x.distanceM : 0), 0);

  it("günü, o gün kaydı olanın diliminde gösterir", () => {
    setTzMode("record");
    const ist = Date.UTC(2024, 4, 1, 6);
    // Tokyo'da 10 Mayıs 03:00–05:00 = 9 Mayıs 18:00–20:00 UTC.
    const tyo = Date.UTC(2024, 4, 9, 18);
    const a = rec("a", "Europe/Istanbul", ist, ist + H, [[ist, 5_000, H]]);
    const b = rec("b", "Asia/Tokyo", tyo, tyo + 2 * H, [[tyo, 5_000, H], [tyo + H, 5_000, H]]);
    expect(Math.round(moved(dayTimeline([a, b], "2024-05-10", [])))).toBe(10_000);
  });

  it("aynı saatteki ayrı etkinlikler toplanır", () => {
    setTzMode("record");
    const h = Date.UTC(2024, 4, 1, 8);
    const ride = rec("r", "UTC", h + 5 * M, h + 30 * M, [[h, 8_000, 25 * M]]);
    const run = rec("k", "UTC", h + 35 * M, h + 55 * M, [[h, 3_000, 20 * M]]);
    expect(Math.round(moved(dayTimeline([ride, run], "2024-05-01", [])))).toBe(11_000);
  });

  it("yarım saatlik dilimde gece yarısını aşan saat iki güne bölünür", () => {
    setTzMode("record");
    // Hindistan'da gece yarısı 18:30 UTC.
    const h = Date.UTC(2024, 4, 1, 18);
    const s = rec("in", "Asia/Kolkata", h, h + H, [[h, 10_000, H]]);
    expect(Math.round(moved(dayTimeline([s], "2024-05-01", [])))).toBe(5_000);
    expect(Math.round(moved(dayTimeline([s], "2024-05-02", [])))).toBe(5_000);
  });
});
