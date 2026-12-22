/**
 * Adlandırılmış yerler ("Ev", "İş"): kullanıcı bir duraklamaya ya da sık durulan
 * yere ad verir; yarıçap içindeki başlangıç/bitiş noktaları ve duraklamalar o
 * adla gösterilir. Liste arka uçta saklanır (get_places / set_places); burada
 * yalnızca güncel kopyası tutulur (saat dilimi kipi gibi modül düzeyinde).
 */

import type { NamedPlace } from "./api";
import { metersBetween } from "./geo";

export const DEFAULT_RADIUS_M = 150;

let current: NamedPlace[] = [];

export function setNamedPlaces(list: NamedPlace[]) {
  current = list;
}

/** Noktayı yarıçapı içine alan en yakın adlandırılmış yer. */
export function namedPlaceAt(lon: number, lat: number, list: readonly NamedPlace[] = current): NamedPlace | null {
  let best: NamedPlace | null = null;
  let bestD = Infinity;
  for (const p of list) {
    // Kaba ön eleme: enlem farkı yarıçaptan büyükse hesaplamaya gerek yok.
    if (Math.abs(p.lat - lat) * 110_574 > p.radiusM) continue;
    const d = metersBetween([p.lon, p.lat], [lon, lat]);
    if (d <= p.radiusM && d < bestD) {
      best = p;
      bestD = d;
    }
  }
  return best;
}

export function newPlaceId(): string {
  return `p${Date.now().toString(36)}${Math.random().toString(36).slice(2, 7)}`;
}

/** Pencerede yapılan düzenlemeleri güncel listeye uygular: pencere açıkken
 * başka yoldan (eşitleme, geri yükleme) gelen değişiklikler korunur.
 * `opened`: pencere açıldığındaki liste. */
export function mergeEdits<T extends { id: string }>(opened: T[], edited: T[], current: T[]): T[] {
  const was = new Map(opened.map((x) => [x.id, JSON.stringify(x)]));
  const now = new Map(edited.map((x) => [x.id, x]));
  const have = new Set(current.map((x) => x.id));
  const changed = (x: T) => was.get(x.id) !== JSON.stringify(x);
  return [
    ...current
      .filter((x) => now.has(x.id) || !was.has(x.id))
      .map((x) => {
        const e = now.get(x.id);
        return e && changed(e) ? e : x;
      }),
    ...edited.filter((x) => !have.has(x.id) && changed(x)),
  ];
}
