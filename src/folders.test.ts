import { describe, expect, it } from "vitest";
import { chooseMain, planOf, settingsOf } from "./folders";

describe("GPXer klasörü", () => {
  it("eski ayarlar kaydedilince aynı klasörler çalışmaya devam eder", () => {
    for (const s of [
      { watchedFolders: [], syncFolder: null },
      { watchedFolders: ["/garmin"], syncFolder: null },
      { watchedFolders: ["/telefon", "/garmin"], syncFolder: "/bulut" },
      { watchedFolders: ["/garmin", "/bulut"], syncFolder: "/bulut" },
    ]) {
      const out = settingsOf(planOf(s));
      expect([...out.watchedFolders].sort()).toEqual([...s.watchedFolders].sort());
      expect(out.syncFolder).toBe(s.syncFolder);
      expect(planOf(out)).toEqual(planOf(s));
    }
  });

  it("eski eşitleme klasörü GPXer klasörü olur", () => {
    expect(planOf({ watchedFolders: ["/garmin"], syncFolder: "/bulut" })).toEqual({ main: "/bulut", phone: false, computers: true, extra: ["/garmin"] });
  });

  it("ilk seçimde yalnızca telefon açılır, izlenen klasör iki kez yazılmaz", () => {
    const p = chooseMain(planOf({ watchedFolders: ["/gpxer", "/garmin"] }), "/gpxer");
    expect(p).toEqual({ main: "/gpxer", phone: true, computers: false, extra: ["/garmin"] });
    expect(settingsOf(p)).toEqual({ mainFolder: "/gpxer", watchedFolders: ["/gpxer", "/garmin"], syncFolder: null });
  });

  it("klasör değişince seçimler korunur, eskisi bırakılır", () => {
    const p = chooseMain({ main: "/eski", phone: false, computers: true, extra: ["/garmin"] }, "/yeni");
    expect(settingsOf(p)).toEqual({ mainFolder: "/yeni", watchedFolders: ["/garmin"], syncFolder: "/yeni" });
  });

  it("iki seçim de kapalıyken klasör unutulmaz", () => {
    const p = { main: "/gpxer", phone: false, computers: false, extra: [] };
    expect(planOf(settingsOf(p))).toEqual(p);
  });
});
