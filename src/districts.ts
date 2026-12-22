/** Gidilmemiş ilçeler: gezilen ilçeler dışındakiler, bir yere uzaklığına göre. */
import type { DistrictFC } from "./regions";

export interface DistrictTarget {
  /** "İlçe, İl" (bölge anahtarındaki ad). */
  key: string;
  ilce: string;
  il: string;
  /** Yere en yakın sınır noktasına uzaklık (m); içindeyse 0. */
  distM: number;
  /** Haritada göstermek için sınır kutusu [batı, güney, doğu, kuzey]. */
  bbox: [number, number, number, number];
}

const R = 6_371_000;
const rad = Math.PI / 180;

function inRing(x: number, y: number, ring: number[][]): boolean {
  let inside = false;
  for (let i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    const [xi, yi] = ring[i];
    const [xj, yj] = ring[j];
    if (yi > y !== yj > y && x < ((xj - xi) * (y - yi)) / (yj - yi) + xi) inside = !inside;
  }
  return inside;
}

/** Noktanın çokgene uzaklığı (m): içindeyse 0; değilse kenarlara en yakın
 * uzaklık (yerel düzlemde; ilçe ölçeğinde yeterince doğru). */
export function distanceToPolygon(lon: number, lat: number, polys: number[][][][]): number {
  if (polys.some(([outer, ...holes]) => inRing(lon, lat, outer) && !holes.some((h) => inRing(lon, lat, h)))) return 0;
  const kx = R * rad * Math.cos(lat * rad);
  const ky = R * rad;
  let best = Infinity;
  for (const poly of polys)
    for (const ring of poly)
      for (let i = 1; i < ring.length; i++) {
        const ax = (ring[i - 1][0] - lon) * kx;
        const ay = (ring[i - 1][1] - lat) * ky;
        const dx = (ring[i][0] - ring[i - 1][0]) * kx;
        const dy = (ring[i][1] - ring[i - 1][1]) * ky;
        const l2 = dx * dx + dy * dy;
        const f = l2 > 0 ? Math.max(0, Math.min(1, -(ax * dx + ay * dy) / l2)) : 0;
        const d = Math.hypot(ax + f * dx, ay + f * dy);
        if (d < best) best = d;
      }
  return best;
}

/** Gidilmemiş ilçeler, `from` noktasına yakından uzağa. `visited`: gezilen
 * ilçelerin adları ("İlçe, İl"). */
export function unvisitedDistricts(fc: DistrictFC, visited: Set<string>, from: [number, number]): DistrictTarget[] {
  const out: DistrictTarget[] = [];
  for (const f of fc.features) {
    const p = f.properties;
    if (visited.has(p.name)) continue;
    let [x0, y0, x1, y1] = [Infinity, Infinity, -Infinity, -Infinity];
    for (const poly of f.geometry.coordinates)
      for (const [x, y] of poly[0]) {
        if (x < x0) x0 = x;
        if (x > x1) x1 = x;
        if (y < y0) y0 = y;
        if (y > y1) y1 = y;
      }
    out.push({ key: p.name, ilce: p.ilce, il: p.il, distM: distanceToPolygon(from[0], from[1], f.geometry.coordinates), bbox: [x0, y0, x1, y1] });
  }
  return out.sort((a, b) => a.distM - b.distM || a.key.localeCompare(b.key, "tr"));
}
