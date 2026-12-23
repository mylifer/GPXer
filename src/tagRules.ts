/** Otomatik etiket kuralları: koşullarına uyan kayıtlara etiket eklenir.
 * Yeni gelen kayıtlara kendiliğinden, eskilere istek üzerine uygulanır. */
import type { Activity, FileSummary, NamedPlace } from "./api";
import { tzOf } from "./format";
import { namedPlaceAt } from "./places";

export interface TagRule {
  id: string;
  tag: string;
  /** Başlangıç / bitiş adlandırılmış yerin kimliği (boş: koşul yok). */
  from: string;
  to: string;
  /** Haftanın günleri (1 Pazartesi … 7 Pazar); boş: her gün. */
  days: number[];
  /** Mesafe aralığı (km); 0: sınır yok. */
  minKm: number;
  maxKm: number;
  /** Etkinlik türü; boş: hepsi. */
  activity: Activity | "";
  /** Başlangıç, bitiş ya da geçilen yer adlarından birinde geçen metin. */
  text: string;
  /** Oluşturulma (listedeki sıra) ve son düzenleme zamanı (ms). */
  created: number;
  updated: number;
}

export const newRule = (tag = ""): TagRule => ({
  id: Math.random().toString(36).slice(2, 10),
  tag,
  from: "",
  to: "",
  days: [],
  minKm: 0,
  maxKm: 0,
  activity: "",
  text: "",
  created: Date.now(),
  updated: 0,
});

const isNum = (v: unknown): v is number => typeof v === "number" && Number.isFinite(v);
const isStr = (v: unknown): v is string => typeof v === "string";

/** Kayıtlı tercihten gelen kural listesini denetler (bozuk öğeler atılır). */
export function sanitizeRules(v: unknown): TagRule[] | null {
  if (!Array.isArray(v)) return null;
  return v.flatMap((x): TagRule[] => {
    if (!x || typeof x !== "object") return [];
    const r = x as Record<string, unknown>;
    if (!isStr(r.id) || !isStr(r.tag)) return [];
    const d = newRule(r.tag);
    return [
      {
        id: r.id,
        tag: r.tag,
        from: isStr(r.from) ? r.from : d.from,
        to: isStr(r.to) ? r.to : d.to,
        days: Array.isArray(r.days) ? r.days.filter((n): n is number => isNum(n) && n >= 1 && n <= 7) : d.days,
        minKm: isNum(r.minKm) && r.minKm >= 0 ? r.minKm : 0,
        maxKm: isNum(r.maxKm) && r.maxKm >= 0 ? r.maxKm : 0,
        activity: (["walk", "run", "bike", "car", "unknown"] as const).find((a) => a === r.activity) ?? "",
        text: isStr(r.text) ? r.text : "",
        created: isNum(r.created) ? r.created : 0,
        updated: isNum(r.updated) ? r.updated : 0,
      },
    ];
  });
}

/** Kuralın hiç koşulu yok mu (her kayda uyardı: uygulanmaz). */
export const isEmptyRule = (r: TagRule) =>
  !r.from && !r.to && r.days.length === 0 && !r.minKm && !r.maxKm && !r.activity && !r.text.trim();

/** Kural listesindeki değişiklik. */
export interface RuleDiff {
  upsert: TagRule[];
  remove: string[];
}

const content = (r: TagRule) => JSON.stringify({ ...r, updated: 0 });

/** `before`dan `after`a: eklenen/değişen kurallar ve silinenler. */
export function diffRules(before: readonly TagRule[], after: readonly TagRule[]): RuleDiff {
  const old = new Map(before.map((r) => [r.id, content(r)]));
  const now = new Set(after.map((r) => r.id));
  return {
    upsert: after.filter((r) => old.get(r.id) !== content(r)),
    remove: before.filter((r) => !now.has(r.id)).map((r) => r.id),
  };
}

/** Değişikliği başka bir listeye (ör. eşitlemeyle yenilenmiş) uygular. */
export function applyDiff(list: readonly TagRule[], d: RuleDiff): TagRule[] {
  const up = new Map(d.upsert.map((r) => [r.id, r]));
  const out = list.filter((r) => !d.remove.includes(r.id)).map((r) => up.get(r.id) ?? r);
  const have = new Set(out.map((r) => r.id));
  return [...out, ...d.upsert.filter((r) => !have.has(r.id))];
}

/** Henüz hiçbir şey yazılmamış kural (saklanmaz). */
export const isBlankRule = (r: TagRule) => !r.tag.trim() && isEmptyRule(r);

const WEEKDAY: Record<string, number> = { Mon: 1, Tue: 2, Wed: 3, Thu: 4, Fri: 5, Sat: 6, Sun: 7 };
const weekdayFmt = new Map<string, Intl.DateTimeFormat>();
function weekday(t: number, tz: string | undefined): number {
  const k = tz ?? "";
  let f = weekdayFmt.get(k);
  if (!f) {
    try {
      f = new Intl.DateTimeFormat("en-US", { weekday: "short", timeZone: tz });
    } catch {
      // Tanınmayan saat dilimi (eski WebView'un ICU'su): bilgisayarınki.
      f = new Intl.DateTimeFormat("en-US", { weekday: "short" });
    }
    weekdayFmt.set(k, f);
  }
  return WEEKDAY[f.format(t)] ?? 0;
}

/** Etiketler büyük/küçük harf ayırmadan karşılaştırılır. */
export const fold = (s: string) => s.toLocaleLowerCase("tr-TR");

/** Kayıt kurala uyuyor mu. */
export function ruleMatches(r: TagRule, s: FileSummary, places: readonly NamedPlace[]): boolean {
  if (!r.tag.trim() || isEmptyRule(r)) return false;
  const at = (p: [number, number] | null) => (p ? namedPlaceAt(p[0], p[1], places)?.id ?? null : null);
  if (r.from && at(s.start) !== r.from) return false;
  if (r.to && at(s.end) !== r.to) return false;
  if (r.days.length) {
    const t = s.stats.startTime;
    if (t == null || !r.days.includes(weekday(t, tzOf(s)))) return false;
  }
  const km = s.stats.distanceM / 1000;
  if (r.minKm && km < r.minKm) return false;
  if (r.maxKm && km > r.maxKm) return false;
  if (r.activity && s.activity !== r.activity) return false;
  const text = fold(r.text.trim());
  if (text) {
    const names = [s.startPlace, s.endPlace, ...(s.visits ?? []).map((v) => v[2])];
    if (!names.some((n) => n && fold(n).includes(text))) return false;
  }
  return true;
}

/** Kuralların eklediği etiketler, etikete göre kayıt yolları; kaydın zaten
 * taşıdığı etiket yeniden eklenmez. */
export function tagsToAdd(
  rules: readonly TagRule[],
  list: readonly FileSummary[],
  places: readonly NamedPlace[],
  tagsOf: (path: string) => readonly string[],
): Map<string, string[]> {
  const out = new Map<string, string[]>();
  for (const r of rules) {
    const tag = r.tag.trim();
    for (const s of list) {
      // Etiketler büyük/küçük harf ayırmadan tekildir (arka uçtaki gibi).
      if (tagsOf(s.path).some((x) => fold(x) === fold(tag)) || !ruleMatches(r, s, places)) continue;
      const l = out.get(tag) ?? [];
      if (!l.includes(s.path)) l.push(s.path);
      out.set(tag, l);
    }
  }
  return out;
}
