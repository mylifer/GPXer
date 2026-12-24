/** Kayıt içindeki ulaşım türü bölümleri (yaya, bisiklet, araç; elle verilen
 * tren, vapur, uçak…). */
import type { Detail, FileSummary, Leg, Mode, SharedMode } from "./api";
import { dayIn } from "./days";
import { fastDayKey, tzOf } from "./format";

export const MODES: Mode[] = ["foot", "run", "bike", "vehicle", "train", "ferry", "flight"];

export const MODE_META: Record<Mode, { label: string; emoji: string; color: string }> = {
  foot: { label: "Yaya", emoji: "🚶", color: "#2f9d6a" },
  run: { label: "Koşu", emoji: "🏃", color: "#d9534f" },
  bike: { label: "Bisiklet", emoji: "🚲", color: "#e8a33b" },
  vehicle: { label: "Araç", emoji: "🚗", color: "#3b6fe8" },
  train: { label: "Raylı", emoji: "🚆", color: "#8a56c9" },
  ferry: { label: "Vapur", emoji: "⛴️", color: "#1a9aa8" },
  flight: { label: "Uçak", emoji: "✈️", color: "#7a8494" },
};

let manual: SharedMode[] = [];
let cache = new WeakMap<FileSummary, Leg[]>();

/** Elle verilen türler; `legsOf` bunları uygular. */
export function setLegModes(list: SharedMode[]) {
  if (list === manual) return;
  manual = list;
  cache = new WeakMap();
}

/** Bundan kısa artık bölünmez: telefonun ve buranın bölüm sınırları birkaç
 * saniye oynar. */
const SLIVER_MS = 60_000;

/** Bölümlere elle verilen türleri uygular (gerekirse böler; mesafe süreyle
 * orantılı paylaşılır), aynı türdeki komşuları birleştirir. */
export function applyModes(legs: Leg[], list: SharedMode[]): Leg[] {
  if (!legs.length) return legs;
  const start = legs[0].start;
  const end = legs[legs.length - 1].end;
  const hits = list.filter((m) => m.to > start && m.from < end);
  if (!hits.length) return legs;
  let out = legs;
  for (const m of hits) {
    out = out.flatMap((l) => {
      let a = Math.max(l.start, m.from);
      let b = Math.min(l.end, m.to);
      if (b - a <= Math.min(SLIVER_MS, (l.end - l.start) / 2)) return [l];
      if (a - l.start < SLIVER_MS) a = l.start;
      if (l.end - b < SLIVER_MS) b = l.end;
      const part = (s: number, e: number, mode: Mode): Leg => ({ start: s, end: e, mode, distanceM: (l.distanceM * (e - s)) / (l.end - l.start) });
      return [...(a > l.start ? [part(l.start, a, l.mode)] : []), part(a, b, m.mode), ...(b < l.end ? [part(b, l.end, l.mode)] : [])];
    });
  }
  const merged: Leg[] = [];
  for (const l of out) {
    const p = merged[merged.length - 1];
    if (p && p.mode === l.mode && p.end === l.start) merged[merged.length - 1] = { ...p, end: l.end, distanceM: p.distanceM + l.distanceM };
    else merged.push(l);
  }
  return merged;
}

/** Kaydın bölümleri, elle verilen türlerle. */
export function legsOf(s: FileSummary): Leg[] | undefined {
  if (!s.legs || !manual.length) return s.legs;
  let r = cache.get(s);
  if (!r) cache.set(s, (r = applyModes(s.legs, manual)));
  return r;
}

/** Bölüme elle tür verilmiş mi. */
export const isManual = (l: Leg): boolean => manual.some((m) => Math.min(m.to, l.end) - Math.max(m.from, l.start) > Math.min(m.to - m.from, l.end - l.start) / 2);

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
  const out = Object.fromEntries(MODES.map((m) => [m, { m: 0, ms: 0 }])) as Record<Mode, { m: number; ms: number }>;
  for (const s of list) {
    const tz = tzOf(s);
    for (const l of legsOf(s) ?? []) {
      if ((from || to) && !dayIn(fastDayKey(l.start, tz), from ?? "", to ?? "")) continue;
      out[l.mode].m += l.distanceM;
      out[l.mode].ms += l.end - l.start;
    }
  }
  return out;
}
