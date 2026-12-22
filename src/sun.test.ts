import { describe, expect, it } from "vitest";
import type { Detail } from "./api";
import { darkRuns, darkStats, sunAltitude, sunTimes } from "./sun";

const IST = { lat: 41.01, lon: 28.98 };
const min = (a: number, b: number) => Math.abs(a - b) / 60_000;

describe("güneş", () => {
  it("İstanbul'da gün doğumu ve batımı birkaç dakika içinde doğru", () => {
    // 21 Haziran 2024: doğuş 05:31, batış 20:40 (UTC+3) → 02:31Z / 17:40Z.
    const noon = Date.parse("2024-06-21T10:00:00Z");
    const { rise, set } = sunTimes(noon, IST.lat, IST.lon);
    expect(min(rise!, Date.parse("2024-06-21T02:31:00Z"))).toBeLessThan(5);
    expect(min(set!, Date.parse("2024-06-21T17:40:00Z"))).toBeLessThan(5);
    // 21 Aralık 2024: doğuş 08:23, batış 17:39 (UTC+3).
    const w = sunTimes(Date.parse("2024-12-21T10:00:00Z"), IST.lat, IST.lon);
    expect(min(w.rise!, Date.parse("2024-12-21T05:23:00Z"))).toBeLessThan(5);
    expect(min(w.set!, Date.parse("2024-12-21T14:39:00Z"))).toBeLessThan(5);
    // Öğlen yüksekte, gece yarısı altta.
    expect(sunAltitude(Date.parse("2024-06-21T10:10:00Z"), IST.lat, IST.lon)).toBeGreaterThan(70);
    expect(sunAltitude(Date.parse("2024-06-21T22:00:00Z"), IST.lat, IST.lon)).toBeLessThan(-20);
    // Kutup yazı: Tromsø'da haziranda batış yok.
    expect(sunTimes(Date.parse("2024-06-21T10:00:00Z"), 69.65, 18.96).set).toBeNull();
  });

  it("kaydın karanlık kısmı ve mesafesi", () => {
    // 16:40Z başlayan 2 saat, dakikada 1 km doğuya; batış ~17:40Z.
    const t0 = Date.parse("2024-06-21T16:40:00Z");
    const n = 121;
    const d = {
      time: Array.from({ length: n }, (_, i) => t0 + i * 60_000),
      lat: Array(n).fill(IST.lat),
      lon: Array.from({ length: n }, (_, i) => IST.lon + i * 0.0001),
      dist: Array.from({ length: n }, (_, i) => i * 1000),
    } as unknown as Detail;
    const runs = darkRuns(d);
    expect(runs).toHaveLength(1);
    // Batıştan (~17:40Z) sona: ~60 dk.
    expect(Math.abs(runs[0][0] - 60)).toBeLessThanOrEqual(3);
    const s = darkStats(d);
    expect(Math.abs(s.m - 60_000)).toBeLessThanOrEqual(3000);
    expect(Math.abs(s.ms - 3_600_000)).toBeLessThanOrEqual(180_000);
  });

  it("kayıt boşluğu (gece molası) karanlıkta geçen süreye sayılmaz", () => {
    // 23:00 ve 04:00 (İstanbul) arası boşluk.
    const ts = ["2024-06-21T20:00:00Z", "2024-06-21T20:01:00Z", "2024-06-22T01:00:00Z", "2024-06-22T01:01:00Z"].map(Date.parse);
    const d = { time: ts, lat: Array(4).fill(IST.lat), lon: Array(4).fill(IST.lon), dist: [0, 1000, 1000, 2000], gapAfter: [1] } as unknown as Detail;
    expect(darkRuns(d)).toEqual([
      [0, 1],
      [2, 3],
    ]);
    expect(darkStats(d).ms).toBe(120_000);
  });
});
