import { describe, expect, it } from "vitest";
import { filtersActive, resetFilters, type Filters } from "../prefs";
import { activeFilters } from "./activeFilters";

const none = resetFilters({ sort: "name" } as Filters);

describe("activeFilters", () => {
  it("filtre yokken boş; sıralama, arama metni ve tarihsizler etiket değildir", () => {
    expect(activeFilters({ ...none, query: "ev", includeUndated: true }, null)).toEqual([]);
  });

  it("listeyi daraltan her filtrenin kaldırılabilir bir etiketi vardır", () => {
    const all: Partial<Filters>[] = [
      { from: "2025-01-01" }, { to: "2025-01-01" }, { activity: "car" }, { tag: "iş" }, { person: "Ali" }, { source: "phone" }, { source: "other" },
      { overlap: true }, { minKm: 5 }, { maxKm: 5 }, { weekday: "weekend" }, { area: [1, 2, 3, 4] }, { route: "/a.gpx" },
    ];
    for (const patch of all) {
      const f = { ...none, ...patch };
      expect(filtersActive(f)).toBe(true);
      const list = activeFilters(f, null);
      expect(list).toHaveLength(1);
      expect(filtersActive({ ...f, ...list[0].clear })).toBe(false);
    }
    expect(activeFilters(Object.assign({}, none, ...all), "Ev → İş").map((x) => x.id)).toEqual([
      "date", "activity", "tag", "person", "source", "overlap", "km", "weekday", "area", "route",
    ]);
  });

  it("tarih ve mesafe aralığını yazar", () => {
    const label = (p: Partial<Filters>) => activeFilters({ ...none, ...p }, null)[0].label;
    expect(label({ from: "2025-01-01", to: "2025-12-31" })).toBe("01.01.2025 – 31.12.2025");
    expect(label({ from: "2025-01-01", to: "2025-01-01" })).toBe("01.01.2025");
    expect(label({ from: "2025-01-01" })).toBe("01.01.2025 ve sonrası");
    expect(label({ minKm: 5, maxKm: 40 })).toBe("5–40 km");
    expect(label({ maxKm: 40 })).toBe("En çok 40 km");
  });
});
