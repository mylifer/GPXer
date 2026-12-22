import type { FileSummary } from "./api";
import { metersBetween } from "./geo";
import { segDist } from "./here";

export interface Leg {
  path: string;
  /** A'dan ayrılış ve B'ye varış anı. */
  leave: number;
  arrive: number;
  /** A'dan B'ye iz boyunca mesafe (m). */
  distanceM: number;
}

/** A'dan B'ye yapılan yolculuklar: iz A'nın `radiusM` yakınından geçip
 * daha sonra B'nin yakınına varıyorsa. A bölgesindeki son nokta ayrılış, B
 * bölgesine ilk giriş varış sayılır; bir kayıtta birden çok gidiş olabilir. */
export function legsBetween(
  files: FileSummary[],
  a: [number, number],
  b: [number, number],
  radiusM: number,
): Leg[] {
  const out: Leg[] = [];
  for (const s of files) {
    let leave: number | null = null;
    let distSinceLeave = 0;
    let prev: [number, number] | null = null;
    s.lines.forEach((line, li) => {
      const times = s.times[li];
      const visit = (p: [number, number], t: number | null | undefined) => {
        if (prev) distSinceLeave += metersBetween(prev, p);
        prev = p;
        if (t == null) return;
        if (metersBetween(p, a) <= radiusM) {
          leave = t;
          distSinceLeave = 0;
        } else if (leave != null && metersBetween(p, b) <= radiusM) {
          out.push({ path: s.path, leave, arrive: t, distanceM: distSinceLeave });
          leave = null;
        }
      };
      line.forEach((p, i) => {
        // İz sadeleştirilmiştir: düz yolda A ya da B iki nokta arasında kalabilir.
        // Uçları uzakta olan ama yakından geçen bölüme en yakın nokta eklenir.
        const q = line[i - 1];
        const t0 = times?.[i - 1];
        const t1 = times?.[i];
        if (q && t0 != null && t1 != null)
          [a, b]
            .map((c) => segDist(c[0], c[1], q, p))
            .filter((x) => x.d <= radiusM && x.f > 0 && x.f < 1)
            .sort((x, y) => x.f - y.f)
            .forEach(({ f }) => visit([q[0] + (p[0] - q[0]) * f, q[1] + (p[1] - q[1]) * f], t0 + (t1 - t0) * f));
        visit(p, t1);
      });
    });
  }
  return out.sort((x, y) => y.leave - x.leave);
}
