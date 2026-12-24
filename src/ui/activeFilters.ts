import { activityOf } from "../types";
import { fmtNumber, isoToTr } from "../format";
import type { Filters } from "../prefs";

export interface ActiveFilter {
  id: string;
  /** Arayüz metni (çevrilir). */
  label: string;
  /** Kullanıcının yazdığı bölüm (çevrilmez). */
  value?: string;
  /** Filtreyi kaldıran değişiklik. */
  clear: Partial<Filters>;
}

function dates(f: Filters): string {
  if (f.from && f.to) return f.from === f.to ? isoToTr(f.from) : `${isoToTr(f.from)} – ${isoToTr(f.to)}`;
  return f.from ? `${isoToTr(f.from)} ve sonrası` : `${isoToTr(f.to)} ve öncesi`;
}

function km(f: Filters): string {
  if (f.minKm && f.maxKm) return `${fmtNumber(f.minKm)}–${fmtNumber(f.maxKm)} km`;
  return f.minKm ? `En az ${fmtNumber(f.minKm)} km` : `En çok ${fmtNumber(f.maxKm)} km`;
}

/** Listeyi daraltan filtreler, tek tek kaldırılabilir etiketler olarak. Arama
 * metni kutusunda zaten göründüğü için burada yoktur. */
export function activeFilters(f: Filters, routeLabel: string | null): ActiveFilter[] {
  const out: ActiveFilter[] = [];
  if (f.from || f.to) out.push({ id: "date", label: dates(f), clear: { from: "", to: "" } });
  if (f.activity) {
    const a = activityOf(f.activity);
    out.push({ id: "activity", label: a.label, clear: { activity: "" } });
  }
  if (f.tag) out.push({ id: "tag", label: "Etiket", value: f.tag, clear: { tag: "" } });
  if (f.person) out.push({ id: "person", label: "Kişi", value: f.person, clear: { person: "" } });
  if (f.source) out.push({ id: "source", label: f.source === "phone" ? "iPhone'dan gelenler" : "iPhone dışındakiler", clear: { source: "" } });
  if (f.overlap) out.push({ id: "overlap", label: "Zamanı çakışanlar", clear: { overlap: false } });
  if (f.minKm || f.maxKm) out.push({ id: "km", label: km(f), clear: { minKm: 0, maxKm: 0 } });
  if (f.weekday) out.push({ id: "weekday", label: f.weekday === "weekend" ? "Hafta sonu" : "Hafta içi", clear: { weekday: "" } });
  if (f.area) out.push({ id: "area", label: "Seçilen alandan geçenler", clear: { area: null } });
  if (f.route) out.push({ id: "route", label: "Güzergâh", value: routeLabel ?? undefined, clear: { route: null } });
  return out;
}
