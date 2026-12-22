/** Takvim (iCalendar, .ics) dışa aktarma: her kayıt saatli bir etkinlik,
 * geziler tüm gün süren etkinlikler. Google Takvim, Outlook ve Apple
 * Takvim'e içe aktarılabilir. RFC 5545. */
import type { FileMeta, FileSummary } from "./api";
import { activityOf } from "./types";
import { dayKey, fmtDistance, fmtDuration, tzOf } from "./format";
import type { Trip } from "./trips";

/** Metin değerinde ters bölü, noktalı virgül, virgül ve satır sonu kaçırılır. */
export const icsEscape = (s: string) => s.replace(/\\/g, "\\\\").replace(/;/g, "\\;").replace(/,/g, "\\,").replace(/\r\n|\r|\n/g, "\\n");

/** Satırlar 75 baytta katlanır (UTF-8 karakterleri bölünmeden). */
export function foldLine(line: string): string {
  const enc = new TextEncoder();
  const out: string[] = [];
  let cur = "";
  let bytes = 0;
  for (const ch of line) {
    const n = enc.encode(ch).length;
    const limit = out.length ? 74 : 75;
    if (bytes + n > limit) {
      out.push(cur);
      cur = "";
      bytes = 0;
    }
    cur += ch;
    bytes += n;
  }
  out.push(cur);
  return out.join("\r\n ");
}

const pad = (n: number) => String(n).padStart(2, "0");
/** UTC zaman: 20240601T083000Z */
export function icsTime(t: number): string {
  const d = new Date(t);
  return `${d.getUTCFullYear()}${pad(d.getUTCMonth() + 1)}${pad(d.getUTCDate())}T${pad(d.getUTCHours())}${pad(d.getUTCMinutes())}${pad(d.getUTCSeconds())}Z`;
}
/** "2024-06-01" → "20240601" */
const icsDate = (day: string) => day.replace(/-/g, "");
/** Ertesi gün (tüm gün etkinliklerinde DTEND hariç tutulur). */
function nextDay(day: string): string {
  const [y, m, d] = day.split("-").map(Number);
  const n = new Date(Date.UTC(y, m - 1, d + 1));
  return `${n.getUTCFullYear()}-${pad(n.getUTCMonth() + 1)}-${pad(n.getUTCDate())}`;
}

/** Kısa, kararlı kimlik (aynı kayıt yeniden aktarılınca takvim günceller). */
function uid(s: string): string {
  // İki ayrı 32 bitlik karma: binlerce kayıtta tek karma çakışabilir ve
  // takvim iki kaydı aynı etkinlik sayardı.
  let a = 2166136261;
  let b = 0x9747b28c;
  for (let i = 0; i < s.length; i++) {
    const c = s.charCodeAt(i);
    a = Math.imul(a ^ c, 16777619) >>> 0;
    b = Math.imul(b ^ c, 0x5bd1e995) >>> 0;
    b = (b ^ (b >>> 15)) >>> 0;
  }
  return `${a.toString(16)}${b.toString(16).padStart(8, "0")}-${s.length}@gpxer`;
}

export function icsFor(
  list: readonly FileSummary[],
  meta: Record<string, FileMeta> = {},
  trips: readonly Trip[] = [],
  now = Date.now(),
): string {
  const lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//GPXer//TR", "CALSCALE:GREGORIAN", "X-WR-CALNAME:GPXer"];
  const stamp = icsTime(now);
  const byPath = new Map(list.map((s) => [s.path, s]));
  for (const t of trips) {
    const recs = t.paths.map((p) => byPath.get(p)).filter((s): s is FileSummary => !!s);
    if (!recs.length) continue;
    const tz = tzOf(recs[0]);
    const km = recs.reduce((a, s) => a + s.stats.distanceM, 0);
    const from = dayKey(t.start, tz);
    const to = dayKey(t.end, tz);
    lines.push(
      "BEGIN:VEVENT",
      `UID:${uid(`trip:${t.key}`)}`,
      `DTSTAMP:${stamp}`,
      `DTSTART;VALUE=DATE:${icsDate(from)}`,
      `DTEND;VALUE=DATE:${icsDate(nextDay(to))}`,
      `SUMMARY:${icsEscape(`🧳 ${t.label.split(" · ")[0]}`)}`,
      `DESCRIPTION:${icsEscape(`${recs.length} kayıt · ${fmtDistance(km)}`)}`,
      "TRANSP:TRANSPARENT",
      "END:VEVENT",
    );
  }
  for (const s of list) {
    const t0 = s.stats.startTime;
    if (t0 == null) continue;
    const t1 = Math.max(s.stats.endTime ?? t0, t0 + 60_000);
    const m = meta[s.path];
    const a = activityOf(s.activity);
    const desc = [
      `${fmtDistance(s.stats.distanceM)} · ${fmtDuration(s.stats.durationMs)}`,
      m?.tags?.length ? `Etiketler: ${m.tags.join(", ")}` : "",
      m?.people?.length ? `Kişiler: ${m.people.join(", ")}` : "",
      m?.note ?? "",
      s.fileName,
    ].filter(Boolean);
    const where = [s.startPlace, s.endPlace].filter(Boolean);
    lines.push(
      "BEGIN:VEVENT",
      `UID:${uid(s.path)}`,
      `DTSTAMP:${stamp}`,
      `DTSTART:${icsTime(t0)}`,
      `DTEND:${icsTime(t1)}`,
      `SUMMARY:${icsEscape(`${a.icon} ${s.name || s.fileName}`)}`,
      ...(where.length ? [`LOCATION:${icsEscape(where[0] === where[1] ? where[0]! : where.join(" → "))}`] : []),
      ...(s.start ? [`GEO:${s.start[1].toFixed(6)};${s.start[0].toFixed(6)}`] : []),
      `DESCRIPTION:${icsEscape(desc.join("\n"))}`,
      "TRANSP:TRANSPARENT",
      "END:VEVENT",
    );
  }
  lines.push("END:VCALENDAR");
  return lines.map(foldLine).join("\r\n") + "\r\n";
}
