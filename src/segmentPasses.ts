/** Tekrarlanan yollar: seçilen bir parçadan (ör. işe giden yol, bir yokuş)
 * aynı yönde geçilen bütün anlar ve geçiş süreleri. Parça boyunca kontrol
 * noktaları alınır; kayıt bunların hepsinin yakınından sırayla, parçadan
 * fazla uzun olmayan bir yolla geçmişse geçiş sayılır. */
import type { FileSummary } from "./api";
import { resample } from "./geo";

export interface SegmentPass {
  path: string;
  /** Başlangıç ve bitiş noktasına en yakın olunan anlar (Unix ms). */
  start: number;
  end: number;
  durationMs: number;
}

type P = [number, number];

/** Kontrol noktası sayısı (uçlar dahil). */
const CHECKPOINTS = 8;
/** Geçişte izlenen yol parçanın en çok bu kadar katı (+ sabit pay) olabilir. */
const MAX_DETOUR = 1.6;
const DETOUR_PAD_M = 200;

const K = 111_320;

/** Noktanın doğru parçasına uzaklığı (m) ve parça üzerindeki oran. */
function segDist(p: P, a: P, b: P): { d: number; f: number } {
  const c = Math.cos((p[1] * Math.PI) / 180);
  const ax = (a[0] - p[0]) * K * c;
  const ay = (a[1] - p[1]) * K;
  const dx = (b[0] - a[0]) * K * c;
  const dy = (b[1] - a[1]) * K;
  const len2 = dx * dx + dy * dy;
  const f = len2 > 0 ? Math.max(0, Math.min(1, -(ax * dx + ay * dy) / len2)) : 0;
  return { d: Math.hypot(ax + f * dx, ay + f * dy), f };
}

const stepM = (a: P, b: P) => {
  const c = Math.cos((((a[1] + b[1]) / 2) * Math.PI) / 180);
  return Math.hypot((b[0] - a[0]) * K * c, (b[1] - a[1]) * K);
};

/** Parçanın uzunluğu (m). */
export function pathLength(seg: P[]): number {
  let m = 0;
  for (let i = 1; i < seg.length; i++) m += stepM(seg[i - 1], seg[i]);
  return m;
}

interface Hit {
  /** Çizgideki konum: bölüm sırası + oran. */
  pos: number;
  t: number | null;
}

/** `from` konumundan sonra noktanın `radius` içine giren ilk yaklaşımı;
 * yaklaşım boyunca en yakın olunan yer. `limit` konumunu aşan arama durur. */
function nextApproach(line: P[], times: (number | null)[], p: P, radius: number, from: number, limit: number): Hit | null {
  let best: { d: number; pos: number; i: number; f: number } | null = null;
  for (let i = Math.floor(from); i + 1 < line.length && i <= limit; i++) {
    const { d, f } = segDist(p, line[i], line[i + 1]);
    const pos = i + f;
    if (pos < from) continue;
    if (d <= radius) {
      if (!best || d < best.d) best = { d, pos, i, f };
    } else if (best) break;
  }
  if (!best) return null;
  const ta = times[best.i];
  const tb = times[best.i + 1];
  return { pos: best.pos, t: ta != null && tb != null ? ta + (tb - ta) * best.f : ta };
}

/** Çizgi boyunca kümülatif mesafe. */
function cumulative(line: P[]): number[] {
  const c = [0];
  for (let i = 1; i < line.length; i++) c.push(c[i - 1] + stepM(line[i - 1], line[i]));
  return c;
}
const at = (cum: number[], pos: number) => {
  const i = Math.min(Math.floor(pos), cum.length - 1);
  const j = Math.min(i + 1, cum.length - 1);
  return cum[i] + (cum[j] - cum[i]) * (pos - i);
};

/** Parçadan (aynı yönde) geçişler, en yeniden eskiye. */
export function segmentPasses(list: readonly FileSummary[], seg: P[], radiusM = 40): SegmentPass[] {
  const checks = resample([seg], CHECKPOINTS);
  if (!checks) return [];
  const a = checks[0];
  const b = checks[checks.length - 1];
  const maxPath = pathLength(seg) * MAX_DETOUR + DETOUR_PAD_M;
  const dLat = radiusM / 110_574;
  const dLon = (k: P) => radiusM / (K * Math.max(0.01, Math.cos((k[1] * Math.PI) / 180)));
  const inBox = (bb: [number, number, number, number], k: P) =>
    k[0] >= bb[0] - dLon(k) && k[0] <= bb[2] + dLon(k) && k[1] >= bb[1] - dLat && k[1] <= bb[3] + dLat;
  const out: SegmentPass[] = [];
  for (const s of list) {
    const bb = s.stats.bbox;
    if (!s.times.length || (bb && !(inBox(bb, a) && inBox(bb, b)))) continue;
    // Çizgiler (kayıt boşluklarında bölünmüş: tünel, sinyal kaybı) uç uca:
    // parça bir boşluğun iki yanına düşse de geçiş bulunur; sapma sınırı
    // boşluktaki atlamayı da sayar.
    const line: P[] = s.lines.flat();
    const times = s.lines.flatMap((l, li) => (s.times[li] ? s.times[li] : l.map(() => null)));
    (() => {
      if (line.length < 2) return;
      const cum = cumulative(line);
      let from = 0;
      for (;;) {
        const start = nextApproach(line, times, a, radiusM, from, Infinity);
        if (!start) return;
        // Sonraki aramalar bu yaklaşımın ötesinden.
        from = Math.floor(start.pos) + 1;
        const limitM = at(cum, start.pos) + maxPath;
        let limit = Math.floor(start.pos);
        while (limit + 1 < cum.length && cum[limit] <= limitM) limit++;
        let pos = start.pos;
        let end: Hit | null = null;
        for (let k = 1; k < checks.length; k++) {
          const h = nextApproach(line, times, checks[k], radiusM, pos, limit);
          if (!h) {
            end = null;
            break;
          }
          pos = h.pos;
          end = h;
        }
        if (!end || start.t == null || end.t == null || end.t <= start.t) continue;
        if (at(cum, end.pos) - at(cum, start.pos) > maxPath) continue;
        out.push({ path: s.path, start: start.t, end: end.t, durationMs: end.t - start.t });
        from = Math.max(from, Math.floor(end.pos) + 1);
      }
    })();
  }
  return out.sort((x, y) => y.start - x.start);
}
