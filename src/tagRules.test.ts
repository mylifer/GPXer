import { describe, expect, it } from "vitest";
import type { FileSummary, NamedPlace } from "./api";
import { applyDiff, diffRules, newRule, ruleMatches, sanitizeRules, tagsToAdd } from "./tagRules";

const home: NamedPlace = { id: "ev", name: "Ev", lat: 40.98, lon: 29.06, radiusM: 200 };
const work: NamedPlace = { id: "is", name: "İş", lat: 41.08, lon: 29.01, radiusM: 200 };
const places = [home, work];

const rec = (path: string, start: string, from: [number, number], to: [number, number], km: number, extra: Partial<FileSummary> = {}) =>
  ({
    path,
    start: from,
    end: to,
    timeZone: "Europe/Istanbul",
    activity: "car",
    startPlace: "Kadıköy",
    endPlace: "Sarıyer",
    visits: [],
    stats: { startTime: Date.parse(start), distanceM: km * 1000 },
    ...extra,
  }) as unknown as FileSummary;

// 2024-06-03 Pazartesi; 2024-06-08 Cumartesi.
const monday = rec("/a.gpx", "2024-06-03T06:30:00Z", [29.0601, 40.9801], [29.0101, 41.0801], 14);
const saturday = rec("/b.gpx", "2024-06-08T06:30:00Z", [29.0601, 40.9801], [29.0101, 41.0801], 14);
const trip = rec("/c.gpx", "2024-06-09T06:30:00Z", [29.0601, 40.9801], [29.06, 40.18], 250, {
  visits: [[0, "TR", "Bursa"]],
});

describe("etiket kuralları", () => {
  it("evden işe hafta içi", () => {
    const r = { ...newRule("işe gidiş"), from: "ev", to: "is", days: [1, 2, 3, 4, 5] };
    expect(ruleMatches(r, monday, places)).toBe(true);
    expect(ruleMatches(r, saturday, places)).toBe(false);
    expect(ruleMatches(r, trip, places)).toBe(false);
  });

  it("mesafe ve geçilen yer; koşulsuz ya da etiketsiz kural uygulanmaz", () => {
    expect(ruleMatches({ ...newRule("gezi"), minKm: 100, text: "bursa" }, trip, places)).toBe(true);
    expect(ruleMatches({ ...newRule("gezi"), minKm: 100 }, monday, places)).toBe(false);
    expect(ruleMatches({ ...newRule("kısa"), maxKm: 20 }, monday, places)).toBe(true);
    expect(ruleMatches(newRule("boş"), monday, places)).toBe(false);
    expect(ruleMatches({ ...newRule(""), minKm: 1 }, monday, places)).toBe(false);
  });

  it("zaten etiketli kayda yeniden eklenmez", () => {
    const r = { ...newRule("işe gidiş"), from: "ev" };
    const add = tagsToAdd([r], [monday, saturday, trip], places, (p) => (p === "/b.gpx" ? ["işe gidiş"] : []));
    expect([...add]).toEqual([["işe gidiş", ["/a.gpx", "/c.gpx"]]]);
  });

  it("etiket büyük/küçük harf ayırmadan karşılaştırılır; tanınmayan saat dilimi çökertmez", () => {
    const r = { ...newRule("İşe gidiş"), from: "ev" };
    const add = tagsToAdd([r], [monday], places, () => ["işe gidiş"]);
    expect(add.size).toBe(0);
    const odd = { ...monday, timeZone: "Bogus/Zone" } as FileSummary;
    expect(() => ruleMatches({ ...newRule("x"), days: [1, 2, 3, 4, 5, 6, 7] }, odd, places)).not.toThrow();
  });

  it("bozuk kayıtlı kurallar ayıklanır", () => {
    const ok = sanitizeRules([{ id: "x", tag: "t", days: [1, 9, "a"], minKm: -3, activity: "boat" }, { tag: 3 }, null]);
    expect(ok).toHaveLength(1);
    expect(ok![0]).toMatchObject({ days: [1], minKm: 0, activity: "", from: "" });
    expect(sanitizeRules("x")).toBeNull();
  });
});

describe("kural listesi değişiklikleri", () => {
  it("yalnızca değişen gönderilir; araya giren kurallar korunur", () => {
    const a = { ...newRule("a"), id: "1" };
    const b = { ...newRule("b"), id: "2" };
    const d = diffRules([a, b], [{ ...a, minKm: 2 }]);
    expect(d).toEqual({ upsert: [{ ...a, minKm: 2 }], remove: ["2"] });
    // Bu arada eşitlemeyle "3" gelmiş.
    const c = { ...newRule("c"), id: "3" };
    expect(applyDiff([a, b, c], d).map((r) => [r.id, r.minKm])).toEqual([["1", 2], ["3", 0]]);
    // Yalnızca zaman damgası farklıysa değişiklik yok.
    expect(diffRules([a], [{ ...a, updated: 5 }])).toEqual({ upsert: [], remove: [] });
  });
});
