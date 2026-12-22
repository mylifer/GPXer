import { describe, expect, it } from "vitest";
import { nearestOnTrack } from "./geo";

describe("nearestOnTrack", () => {
  const d = { lat: [41, 41, 41], lon: [29, 29.01, 29.02], time: [0, 100_000, 200_000] };

  it("iki nokta arasına izdüşür; zamanı ara değerler", () => {
    const at = nearestOnTrack(d, 29.005, 41.0005)!;
    expect(at.lon).toBeCloseTo(29.005, 6);
    expect(at.lat).toBeCloseTo(41, 6);
    expect(at.time).toBe(50_000);
    expect(at.distM).toBeGreaterThan(50);
    expect(at.distM).toBeLessThan(60);
  });

  it("izin dışında en yakın uca bağlanır", () => {
    const at = nearestOnTrack(d, 29.03, 41)!;
    expect(at.lon).toBeCloseTo(29.02, 6);
    expect(at.time).toBe(200_000);
  });

  it("zamansız kayıt ve boş ayrıntı", () => {
    expect(nearestOnTrack({ ...d, time: [null, null, null] }, 29.005, 41)!.time).toBeNull();
    expect(nearestOnTrack({ lat: [], lon: [], time: [] }, 29, 41)).toBeNull();
  });
});
