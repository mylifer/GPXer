import { describe, expect, it } from "vitest";
import type { DistrictFC } from "./regions";
import { distanceToPolygon, unvisitedDistricts } from "./districts";

const square = (x: number, y: number, s = 0.1) => [
  [
    [x, y],
    [x + s, y],
    [x + s, y + s],
    [x, y + s],
    [x, y],
  ],
];
const fc: DistrictFC = {
  type: "FeatureCollection",
  features: [
    ["Yakın", 29.2],
    ["Uzak", 30],
    ["Gezilen", 29.05],
    ["İçinde", 28.95],
  ].map(([ilce, x]) => ({
    type: "Feature",
    properties: { name: `${ilce}, Test`, ilce: ilce as string, il: "Test" },
    geometry: { type: "MultiPolygon", coordinates: [square(x as number, 41)] },
  })),
};

describe("gidilmemiş ilçeler", () => {
  it("çokgen uzaklığı: içinde 0, dışında en yakın kenara", () => {
    expect(distanceToPolygon(29.05, 41.05, [square(29, 41)])).toBe(0);
    // 0,1° doğuda: 41° enlemde ~8,4 km.
    const d = distanceToPolygon(29.2, 41.05, [square(29, 41)]);
    expect(d).toBeGreaterThan(8_000);
    expect(d).toBeLessThan(8_800);
  });

  it("gezilenler çıkar, kalanlar yakından uzağa sıralanır", () => {
    const list = unvisitedDistricts(fc, new Set(["Gezilen, Test"]), [29, 41.05]);
    expect(list.map((d) => d.ilce)).toEqual(["İçinde", "Yakın", "Uzak"]);
    expect(list[0].distM).toBe(0);
    expect(list[1].bbox).toEqual([29.2, 41, 29.3, 41.1]);
  });
});
