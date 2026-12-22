/** Kayıt içindeki ulaşım türü bölümleri (yaya, bisiklet, araç). */
import type { Detail, FileSummary, Leg, Mode } from "./api";
import { dayIn } from "./days";
import { fastDayKey, tzOf } from "./format";

export const MODES: Mode[] = ["foot", "bike", "vehicle"];

export const MODE_META: Record<Mode, { label: string; emoji: string; color: string }> = {
  foot: { label: "Yaya", emoji: "🚶", color: "#2f9d6a" },
  bike: { label: "Bisiklet", emoji: "🚲", color: "#e8a33b" },
  vehicle: { label: "Araç", emoji: "🚗", color: "#3b6fe8" },
};

/** Kayıt birden çok türe ayrılıyor mu (tek türlü kayıtta döküm gösterilmez). */
export const isMixed = (legs: Leg[] | undefined): legs is Leg[] => !!legs && new Set(legs.map((l) => l.mode)).size > 1;

/** Zamana düşen bölümün sırası (yoksa -1). */
function legAt(legs: Leg[], t: number): number {
  let lo = 0;
  let hi = legs.length - 1;
  while (lo <= hi) {
    const m = (lo + hi) >> 1;
    if (t < legs[m].start) hi = m - 1;
    else if (t > legs[m].end) lo = m + 1;
    else return m;
  }
  return -1;
}

/** Ayrıntının her noktası için türün `MODES` içindeki sırası (renklendirme). */
export function modeValues(detail: Detail, legs: Leg[]): (number | null)[] {
  return detail.time.map((t) => {
    if (t == null) return null;
    const k = legAt(legs, t);
    return k < 0 ? null : MODES.indexOf(legs[k].mode);
  });
}

/** Bölümün ayrıntıdaki nokta aralığı (grafikte seçmek için). */
export function legRange(detail: Detail, leg: Leg): [number, number] | null {
  let a = -1;
  let b = -1;
  detail.time.forEach((t, i) => {
    if (t == null || t < leg.start || t > leg.end) return;
    if (a < 0) a = i;
    b = i;
  });
  return a >= 0 && b > a ? [a, b] : null;
}

/** Kayıtların türlere göre toplam mesafesi ve süresi; tarih filtresi
 * verilmişse bölümün başladığı gün aralıkta olmalı. */
export function modeTotals(list: FileSummary[], from?: string, to?: string): Record<Mode, { m: number; ms: number }> {
  const out = { foot: { m: 0, ms: 0 }, bike: { m: 0, ms: 0 }, vehicle: { m: 0, ms: 0 } };
  for (const s of list) {
    const tz = tzOf(s);
    for (const l of s.legs ?? []) {
      if ((from || to) && !dayIn(fastDayKey(l.start, tz), from ?? "", to ?? "")) continue;
      out[l.mode].m += l.distanceM;
      out[l.mode].ms += l.end - l.start;
    }
  }
  return out;
}
