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

  it("kayıt boşluğunun üzerine düşmez", () => {
    // 0 ile 1 arası boşluk: ortası en yakın uca bağlanır, zaman uydurulmaz.
    const at = nearestOnTrack({ ...d, gapAfter: [0] }, 29.004, 41.0005)!;
    expect([29, 29.01]).toContain(at.lon);
    expect([0, 100_000]).toContain(at.time);
  });

  it("zamanı tek uçta olan adım", () => {
    expect(nearestOnTrack({ ...d, time: [null, 100_000, 200_000] }, 29.009, 41)!.time).toBe(100_000);
  });

  it("zamansız kayıt ve boş ayrıntı", () => {
    expect(nearestOnTrack({ ...d, time: [null, null, null] }, 29.005, 41)!.time).toBeNull();
    expect(nearestOnTrack({ lat: [], lon: [], time: [] }, 29, 41)).toBeNull();
  });
});
