/** Güneşin konumu (çevrimdışı, ~1° doğruluk): kaydın gece kısımları, gün
 * doğumu ve batımı. Gün batımından doğuma kadar "karanlık" sayılır. */
import type { Detail, FileSummary } from "./api";

const RAD = Math.PI / 180;
/** Gün doğumu / batımı eşiği: kırılma ve güneş yarıçapı payı. */
export const HORIZON_DEG = -0.833;

/** Güneşin ufka göre yüksekliği (derece). */
export function sunAltitude(t: number, lat: number, lon: number): number {
  const d = t / 86_400_000 + 2440587.5 - 2451545.0;
  const g = (357.529 + 0.98560028 * d) * RAD;
  const q = 280.459 + 0.98564736 * d;
  const L = (q + 1.915 * Math.sin(g) + 0.02 * Math.sin(2 * g)) * RAD;
  const e = (23.439 - 0.00000036 * d) * RAD;
  const ra = Math.atan2(Math.cos(e) * Math.sin(L), Math.cos(L));
  const dec = Math.asin(Math.sin(e) * Math.sin(L));
  const gmst = (18.697374558 + 24.06570982441908 * d) * 15;
  const h = (gmst + lon) * RAD - ra;
  const phi = lat * RAD;
  return Math.asin(Math.sin(phi) * Math.sin(dec) + Math.cos(phi) * Math.cos(dec) * Math.cos(h)) / RAD;
}

export const isDark = (t: number, lat: number, lon: number) => sunAltitude(t, lat, lon) < HORIZON_DEG;

/** Ayrıntıdaki karanlık nokta aralıkları (örnek sıraları, uçlar dahil). */
export function darkRuns(d: Detail): [number, number][] {
  const out: [number, number][] = [];
  // Kayıt boşluğunda (gece duraklaması gibi) aralık kesilir: aradaki süre
  // ve atlama karanlıkta gidilmiş sayılmaz.
  const gaps = new Set(d.gapAfter ?? []);
  let start = -1;
  for (let i = 0; i < d.time.length; i++) {
    if (start >= 0 && gaps.has(i - 1)) {
      out.push([start, i - 1]);
      start = -1;
    }
    const t = d.time[i];
    const dark = t != null && isDark(t, d.lat[i], d.lon[i]);
    if (dark && start < 0) start = i;
    if (!dark && start >= 0) {
      out.push([start, i - 1]);
      start = -1;
    }
  }
  if (start >= 0) out.push([start, d.time.length - 1]);
  return out.filter(([a, b]) => b > a);
}

/** Karanlıkta gidilen mesafe (m) ve geçen süre (ms): iki ucu da karanlık
 * adımlar. */
export function darkStats(d: Detail): { m: number; ms: number } {
  let m = 0;
  let ms = 0;
  for (const [a, b] of darkRuns(d)) {
    m += d.dist[b] - d.dist[a];
    ms += (d.time[b] ?? 0) - (d.time[a] ?? 0);
  }
  return { m, ms };
}

/** Kayıtların karanlıkta geçen mesafesi (özet çizgilerinden, yaklaşık). */
export function darkDistance(list: readonly FileSummary[], inWin?: (t: number, s: FileSummary) => boolean): number {
  let m = 0;
  for (const s of list) {
    s.lines.forEach((line, li) => {
      const times = s.times[li];
      if (!times) return;
      // Her noktanın güneş hesabı bir kez (sonraki adımda önceki uç).
      const darkAt = (i: number) => {
        const t = times[i];
        return t != null && isDark(t, line[i][1], line[i][0]);
      };
      let prevDark = line.length ? darkAt(0) : false;
      for (let i = 1; i < line.length; i++) {
        const wasDark = prevDark;
        prevDark = darkAt(i);
        const t0 = times[i - 1];
        if (!wasDark || !prevDark || t0 == null || (inWin && !inWin(t0, s))) continue;
        const [a, b] = [line[i - 1], line[i]];
        const c = Math.cos(((a[1] + b[1]) / 2) * RAD);
        m += Math.hypot((b[0] - a[0]) * 111_320 * c, (b[1] - a[1]) * 110_574);
      }
    });
  }
  return m;
}

/** `t` anını içeren 24 saat içinde (t-12 sa … t+12 sa) gün doğumu ve batımı;
 * kutup gecesi ya da gündüzünde null. Dakika adımıyla aranır. */
export function sunTimes(t: number, lat: number, lon: number): { rise: number | null; set: number | null } {
  const step = 60_000;
  let rise: number | null = null;
  let set: number | null = null;
  let prev = sunAltitude(t - 12 * 3_600_000, lat, lon);
  for (let x = t - 12 * 3_600_000 + step; x <= t + 12 * 3_600_000; x += step) {
    const a = sunAltitude(x, lat, lon);
    if (prev < HORIZON_DEG && a >= HORIZON_DEG && rise == null) rise = x;
    if (prev >= HORIZON_DEG && a < HORIZON_DEG && set == null) set = x;
    prev = a;
  }
  return { rise, set };
}
