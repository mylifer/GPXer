import { describe, expect, it } from "vitest";
import type { FileSummary } from "./api";
import { foldLine, icsEscape, icsFor, icsTime } from "./ics";

const rec = {
  path: "/k/a.gpx",
  fileName: "a.gpx",
  name: "İstanbul → Ankara",
  activity: "car",
  timeZone: "Europe/Istanbul",
  startPlace: "Kadıköy",
  endPlace: "Ankara",
  start: [29.03, 40.99],
  stats: { startTime: Date.parse("2024-06-01T05:30:00Z"), endTime: Date.parse("2024-06-01T10:00:00Z"), distanceM: 450_000, durationMs: 16_200_000 },
} as unknown as FileSummary;

describe("ics", () => {
  it("kayıt ve gezi etkinlikleri", () => {
    const out = icsFor([rec], { "/k/a.gpx": { tags: ["iş"], note: "Toplantı; erken", activity: null } }, [
      { key: "t1", label: "Ankara gezisi · 1–3.06", paths: ["/k/a.gpx"], start: rec.stats.startTime!, end: Date.parse("2024-06-03T15:00:00Z") },
    ], Date.parse("2024-07-01T00:00:00Z"));
    expect(out.startsWith("BEGIN:VCALENDAR\r\n")).toBe(true);
    expect(out.endsWith("END:VCALENDAR\r\n")).toBe(true);
    const flat = out.replace(/\r\n /g, "");
    expect(flat).toContain("DTSTART:20240601T053000Z");
    expect(flat).toContain("DTEND:20240601T100000Z");
    expect(flat).toContain("SUMMARY:🚗 İstanbul → Ankara");
    expect(flat).toContain("LOCATION:Kadıköy → Ankara");
    expect(flat).toContain("GEO:40.990000;29.030000");
    expect(flat).toContain("Toplantı\\; erken");
    expect(flat).toContain("DTSTART;VALUE=DATE:20240601");
    expect(flat).toContain("DTEND;VALUE=DATE:20240604");
    expect(flat).toContain("SUMMARY:🧳 Ankara gezisi");
    expect(out.match(/BEGIN:VEVENT/g)).toHaveLength(2);
    // Hiçbir satır 75 baytı aşmaz.
    for (const l of out.split("\r\n")) expect(new TextEncoder().encode(l).length).toBeLessThanOrEqual(75);
  });

  it("kaçış, katlama, zaman", () => {
    expect(icsEscape("a,b;c\\d\ne")).toBe("a\\,b\\;c\\\\d\\ne");
    expect(icsEscape("a\rb\r\nc")).toBe("a\\nb\\nc");
    const long = "DESCRIPTION:" + "ğ".repeat(60);
    const folded = foldLine(long);
    expect(folded.replace(/\r\n /g, "")).toBe(long);
    expect(icsTime(Date.UTC(2024, 0, 2, 3, 4, 5))).toBe("20240102T030405Z");
  });
});
