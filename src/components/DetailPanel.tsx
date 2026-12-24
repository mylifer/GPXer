import { useEffect, useMemo, useRef, useState } from "react";
import {
  IconArrowBackUp,
  IconArrowsSplit,
  IconBook,
  IconDeviceFloppy,
  IconMountain,
  IconPlayerPauseFilled,
  IconPlayerPlayFilled,
  IconPointer,
  IconRepeat,
  IconRoad,
  IconScissors,
  IconTrash,
  IconVideo,
  IconX,
  IconZoomIn,
} from "@tabler/icons-react";
import { Btn, IconBtn } from "../ui/primitives";
import { isModern } from "../ui/mode";
import { InfoLine, MoreActions } from "../ui/DetailExtras";
import { weatherDays, weatherFor, weatherLabel, type WeatherDay } from "../weather";
import { isPhoneFile } from "../phoneFiles";
import { fmtCo2, fmtFuel, fmtMoney, fuelFor, type FuelPrefs } from "../fuel";
import { nightsOf, type Night } from "../nights";
import { recordRoads, venuesAt, type Venue, type Detail, type FileMeta, type FileSummary, type NamedPlace, type RewriteKind, type RoadSeg, type Stats, type Stop } from "../api";
import { namedPlaceAt } from "../places";
import { MODES, MODE_META, isManual, isMixed, legRange, legsOf } from "../legs";
import { darkStats, sunTimes } from "../sun";
import type { Leg, Mode, Pin } from "../api";
import { venueIcon } from "../venues";
import { METRICS, PALETTE, placeLabel, type FileEntry } from "../types";
import { MetaEditor } from "./MetaEditor";
import type { Metric, TrackColorBy, XAxis } from "../prefs";
import {
  fmtBytes,
  fmtDate,
  fmtDecimal,
  fmtTime,
  fmtDateTime,
  fmtDistance,
  fmtDuration,
  fmtElevation,
  fmtKmh,
  fmtNumber,
  fmtPace,
  fmtSpeed,
  fmtTimestamp,
  fmtUnit,
  isoToTr,
  tzOf,
} from "../format";
import { detailDays } from "../days";
import { ProfileChart, canUseTime, hasMetric, metricValues } from "./ProfileChart";

const ALL_METRICS: Metric[] = ["ele", "speed", "hr", "cad", "power", "temp"];
/** Hiçbir ölçü seçili değilse yükseklik gösterilir (sabit dizi: grafik boşuna yeniden kurulmasın). */
const ELE_ONLY: Metric[] = ["ele"];
export const PLAY_SPEEDS = [10, 30, 60, 120, 300, 600];

interface Props {
  entry: FileEntry;
  detail: Detail | null;
  detailError: string | null;
  height: number;
  onResize(h: number): void;
  metrics: Metric[];
  onMetrics(m: Metric[]): void;
  xAxis: XAxis;
  onXAxis(x: XAxis): void;
  trackColorBy: TrackColorBy;
  onTrackColorBy(c: TrackColorBy): void;
  hoverIdx: number | null;
  onHover(index: number | null): void;
  range: [number, number] | null;
  onRange(r: [number, number] | null): void;
  /** Gün seçimi: aralığı seçer ve haritada o güne yakınlaştırır. */
  onPickDay(r: [number, number] | null): void;
  rangeStats: Stats | null;
  onZoomRange(): void;
  onTrim(): void;
  onSplit(): void;
  /** Seçili aralıktan geçen bütün kayıtlar. */
  onSegmentPasses(): void;
  playing: boolean;
  onPlay(): void;
  playSpeed: number;
  onPlaySpeed(v: number): void;
  follow: boolean;
  onFollow(v: boolean): void;
  onColor(c: string): void;
  onClose(): void;
  onZoom(): void;
  /** Kaydı yerinde düzelt (arazi yüksekliği / yola oturtma); geri alınabiliyorsa geri al. */
  onRewrite(kind: RewriteKind): void;
  onUndoRewrite?: () => void;
  rewriting: RewriteKind | null;
  onExportGpx(): void;
  meta: FileMeta;
  allTags: string[];
  allPeople: string[];
  onMode(from: number, to: number, mode: Mode | null): void;
  onMeta(m: FileMeta): void;
  onAttach?(): void;
  onDetach?(name: string): void;
  onOpenAttachment?(name: string): void;
  /** Bu kaydın güzergâhındaki kayıt sayısı (tekrarlanmıyorsa 0). */
  routeCount: number;
  onOpenRoute(): void;
  /** Bu kayıtla zamanı çakışan kayıtlar. */
  overlaps: { path: string; ms: number; name: string; color: string }[];
  onCompareWith(path: string): void;
  places: NamedPlace[];
  onNamePlace(lon: number, lat: number, place: NamedPlace | null): void;
  onFocusPoint(lonLat: [number, number]): void;
  fuel: FuelPrefs;
  onVideo(): void;
  onStory(): void;
  onDeleteRange(): void;
  /** Haritada nokta düzenleme kipi: noktaya tıklanır, sürüklenerek taşınır ya da silinir. */
  editMode: boolean;
  onEditMode(): void;
  editIdx: number | null;
  onDeletePoint(): void;
}

const STOPS_PAGE = 100;

/** Duraklamaların listesi: tıklayınca harita oraya gider; yerlere ad verilebilir. */
function StopList({
  stops,
  tz,
  multiDay,
  places,
  onNamePlace,
  onFocusPoint,
}: {
  stops: Stop[];
  tz: string | undefined;
  multiDay: boolean;
  places: NamedPlace[];
  onNamePlace(lon: number, lat: number, place: NamedPlace | null): void;
  onFocusPoint(lonLat: [number, number]): void;
}) {
  const [open, setOpen] = useState(false);
  const [limit, setLimit] = useState(STOPS_PAGE);
  const total = stops.reduce((a, x) => a + x.durationMs, 0);
  // Liste açılınca duraklardaki mekânlar (kafe, lokanta, müze…) sorulur.
  const [venues, setVenues] = useState<Map<number, Venue | null>>(new Map());
  useEffect(() => {
    if (!open) return;
    const todo = stops.slice(0, limit).filter((st) => !venues.has(st.start));
    if (!todo.length) return;
    let live = true;
    venuesAt(todo.map((st) => [st.lon, st.lat]))
      .then((list) => {
        if (!live || !Array.isArray(list)) return;
        setVenues((prev) => {
          const next = new Map(prev);
          todo.forEach((st, i) => next.set(st.start, list[i] ?? null));
          return next;
        });
      })
      .catch(() => {});
    return () => {
      live = false;
    };
  }, [open, stops, limit, venues]);
  return (
    <div className="stop-list">
      <button className="stat stat-btn" onClick={() => setOpen((v) => !v)} aria-expanded={open} title="Duraklamaları listele">
        <span>
          Duraklama ({fmtNumber(stops.length)}) {open ? "▾" : "▸"}
        </span>
        <strong>{fmtDuration(total)}</strong>
      </button>
      {open && (
        <ul>
          {stops.slice(0, limit).map((st) => {
            const place = namedPlaceAt(st.lon, st.lat, places);
            return (
              <li key={st.start}>
                <button className="link" onClick={() => onFocusPoint([st.lon, st.lat])} title="Haritada göster">
                  <span className="stop-time">
                    {multiDay && `${fmtDate(st.start, tz).slice(0, 5)} `}
                    {fmtTime(st.start, tz).slice(0, 5)}
                  </span>
                  <span>{fmtDuration(st.durationMs)}</span>
                  {place ? (
                    <strong className="stop-name" data-no-i18n>{place.name}</strong>
                  ) : (
                    venues.get(st.start) && (
                      <span className="stop-venue" data-no-i18n>{`${venueIcon(venues.get(st.start)!.kind)} ${venues.get(st.start)!.name}`}</span>
                    )
                  )}
                </button>
                <button
                  className="icon-btn tiny"
                  onClick={() => onNamePlace(st.lon, st.lat, place)}
                  title={place ? `“${place.name}” adını değiştir…` : "Bu yere ad ver…"}
                  aria-label={place ? "Adı değiştir" : "Bu yere ad ver"}
                >
                  ✎
                </button>
              </li>
            );
          })}
          {stops.length > limit && (
            <li>
              <button className="link muted" onClick={() => setLimit((l) => l + STOPS_PAGE)}>
                … {fmtNumber(stops.length - limit)} duraklama daha
              </button>
            </li>
          )}
        </ul>
      )}
    </div>
  );
}

/** Çok günlük kayıtta gece kalınan yerler. */
function NightList({ nights, tz, onFocusPoint }: { nights: Night[]; tz: string | undefined; onFocusPoint(lonLat: [number, number]): void }) {
  const [open, setOpen] = useState(false);
  return (
    <div className="stop-list">
      <button className="stat stat-btn" onClick={() => setOpen((v) => !v)} aria-expanded={open} title="Gece kalınan yerleri listele">
        <span>
          Konaklama {open ? "▾" : "▸"}
        </span>
        <strong>{fmtNumber(nights.length)} gece</strong>
      </button>
      {open && (
        <ul>
          {nights.map((n, i) => (
            <li key={n.start}>
              <button className="link" onClick={() => onFocusPoint([n.lon, n.lat])} title="Haritada göster">
                <span className="stop-time">{i + 1}. gece</span>
                <span>
                  {fmtDate(n.start, tz).slice(0, 5)} {fmtTime(n.start, tz).slice(0, 5)}–{fmtTime(n.end, tz).slice(0, 5)}
                </span>
                {n.place && <strong className="stop-name">{n.place}</strong>}
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

/** Ulaşım türü bölümleri: yürüme, araç, bisiklet sırayla; tıklanan bölüm
 * grafikte seçilir. Türü elle değiştirilebilir (tren ile araba hızdan ayırt
 * edilmez); telefondaki GPXer'la eşitlenir. */
function LegList({
  legs,
  tz,
  detail,
  onRange,
  onMode,
}: {
  legs: Leg[];
  tz: string | undefined;
  detail: Detail | null;
  onRange(r: [number, number]): void;
  onMode(from: number, to: number, mode: Mode | null): void;
}) {
  const [open, setOpen] = useState(false);
  const totals = new Map<Mode, number>();
  for (const l of legs) totals.set(l.mode, (totals.get(l.mode) ?? 0) + l.distanceM);
  return (
    <div className="stop-list leg-list">
      <button className="stat stat-btn" onClick={() => setOpen((v) => !v)} aria-expanded={open} title="Ulaşım türü bölümlerini listele">
        <span>Ulaşım {open ? "▾" : "▸"}</span>
        <strong>
          {[...totals].map(([m, dm]) => `${MODE_META[m].emoji} ${fmtDistance(dm)}`).join(" · ")}
        </strong>
      </button>
      {open && (
        <ul>
          {legs.map((l) => {
            const r = detail ? legRange(detail, l) : null;
            return (
              <li key={l.start}>
                <button className="link" disabled={!r} onClick={() => r && onRange(r)} title="Grafikte ve haritada seç">
                  <span className="stop-time">
                    {fmtTime(l.start, tz).slice(0, 5)}–{fmtTime(l.end, tz).slice(0, 5)}
                  </span>
                  <strong className="stop-name">
                    {fmtDistance(l.distanceM)} · {fmtDuration(l.end - l.start)}
                  </strong>
                </button>
                <select
                  className="leg-mode"
                  aria-label="Ulaşım türü"
                  title="Ulaşım türünü düzelt"
                  value={l.mode}
                  onChange={(e) => onMode(l.start, l.end, e.target.value === "auto" ? null : (e.target.value as Mode))}
                >
                  {MODES.map((m) => (
                    <option key={m} value={m}>
                      {MODE_META[m].emoji} {MODE_META[m].label}
                    </option>
                  ))}
                  {isManual(l) && <option value="auto">Otomatik</option>}
                </select>
              </li>
            );
          })}
        </ul>
      )}
    </div>
  );
}

/** Kayda bağlı harita notları: zamanla sıralı; düzenlenir, silinir. */
function PinList({
  pins,
  tz,
  onFocusPoint,
  onChange,
}: {
  pins: Pin[];
  tz: string | undefined;
  onFocusPoint(lonLat: [number, number]): void;
  onChange(pins: Pin[]): void;
}) {
  const [open, setOpen] = useState(true);
  const order = pins.map((pin, i) => ({ pin, i })).sort((a, b) => (a.pin.time ?? 0) - (b.pin.time ?? 0));
  return (
    <div className="stop-list pin-list">
      <button className="stat stat-btn" onClick={() => setOpen((v) => !v)} aria-expanded={open} title="Haritaya eklenen notlar (haritada sağ tıklayarak eklenir)">
        <span>Notlar {open ? "▾" : "▸"}</span>
        <strong>{fmtNumber(pins.length)} not</strong>
      </button>
      {open && (
        <ul>
          {order.map(({ pin, i }) => (
            <li key={`${i}-${pin.lat}-${pin.lon}`}>
              <button className="link" onClick={() => onFocusPoint([pin.lon, pin.lat])} title="Haritada göster">
                <span className="stop-time">📍 {pin.time != null ? fmtTime(pin.time, tz).slice(0, 5) : ""}</span>
                <strong className="stop-name" data-no-i18n>
                  {pin.text}
                </strong>
              </button>
              <IconBtn icon={<IconX size={14} />} glyph="×" label="Notu sil" onClick={() => onChange(pins.filter((_, k) => k !== i))} />
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

/** Başlangıç yerinde gün doğumu ve batımı; kaydın karanlıkta geçen kısmı. */
function SunStats({ detail, start, at, tz }: { detail: Detail; start: number; at: [number, number]; tz: string | undefined }) {
  const dark = useMemo(() => darkStats(detail), [detail]);
  const sun = useMemo(() => sunTimes(start, at[1], at[0]), [start, at]);
  const hm = (t: number | null) => (t == null ? "—" : fmtTime(t, tz).slice(0, 5));
  return (
    <>
      <div className="stat" title="Kaydın başladığı yerde ve gün">
        <span>Gün doğumu / batımı</span>
        <strong>
          ☀ {hm(sun.rise)} · 🌙 {hm(sun.set)}
        </strong>
      </div>
      {dark.m > 0 && (
        <div className="stat" title="Gün batımından doğumuna kadar gidilen (grafikte gölgeli)">
          <span>Karanlıkta</span>
          <strong>
            {fmtDistance(dark.m)} · {fmtDuration(dark.ms)}
          </strong>
        </div>
      )}
    </>
  );
}

/** Güzergâh dökümü: geçilen yollar sırayla (istek üzerine; karolar gerekirse indirilir). */
function RouteList({ path, detail, onRange, onFocusPoint }: { path: string; detail: Detail | null; onRange(r: [number, number]): void; onFocusPoint(lonLat: [number, number]): void }) {
  const [state, setState] = useState<{ path: string; segs?: RoadSeg[]; error?: string; loading?: boolean } | null>(null);
  // Kayıt yerinde düzeltilince (nokta silme, yola oturtma) bölümlerin
  // sıraları eski ayrıntıya ait kalır: liste kapanır, yeniden istenir.
  const shown = useRef(detail);
  useEffect(() => {
    if (shown.current && detail && shown.current !== detail) setState(null);
    if (detail) shown.current = detail;
  }, [detail]);
  const cur = state?.path === path ? state : null;
  const load = async () => {
    setState({ path, loading: true });
    const mine = (next: NonNullable<typeof state>) => setState((s) => (s?.path === path ? next : s));
    try {
      mine({ path, segs: await recordRoads(path) });
    } catch (e) {
      mine({ path, error: String(e) });
    }
  };
  const named = cur?.segs?.filter((x) => x.name) ?? [];
  return (
    <div className="stop-list route-list">
      <button
        className="stat stat-btn"
        onClick={() => (cur?.segs ? setState(null) : load())}
        disabled={cur?.loading}
        title="Kaydın geçtiği yollar sırayla, mesafeleri ve mahalle/ilçeleriyle (OpenStreetMap; gezilmemiş bölgelerde internet gerekir)"
      >
        <span>Güzergâh {cur?.segs ? "▾" : "▸"}</span>
        <strong>{cur?.loading ? "çıkarılıyor…" : cur?.segs ? `${fmtNumber(named.length)} yol` : "göster"}</strong>
      </button>
      {cur?.error && <div className="error small-note">{cur.error}</div>}
      {cur?.segs && !cur.segs.length && <div className="muted small-note">Yol bilgisi bulunamadı (internet yok ve bölge önbellekte değil).</div>}
      {cur?.segs && cur.segs.length > 0 && (
        <ol>
          {cur.segs.map((g, k) => {
            const area = [g.small, g.big].filter(Boolean).join(", ");
            return (
              <li key={k}>
                <button
                  className="link route-seg"
                  title="Bu bölümü grafikte ve haritada seç"
                  onClick={() => {
                    onRange([g.from, g.to]);
                    const mid = detail ? Math.round((g.from + g.to) / 2) : -1;
                    if (detail && mid >= 0 && mid < detail.lat.length) onFocusPoint([detail.lon[mid], detail.lat[mid]]);
                  }}
                >
                  <span className="route-name" data-no-i18n>
                    {g.name ?? <em className="muted">adsız yol</em>}
                  </span>
                  {area && (
                    <span className="muted" data-no-i18n>
                      {" "}
                      · {area}
                    </span>
                  )}
                </button>
                <span className="route-dist">{fmtDistance(g.distM)}</span>
              </li>
            );
          })}
        </ol>
      )}
    </div>
  );
}

/** Kaydın yapıldığı saatlerdeki hava durumu (istek üzerine, çevrimiçi). */
function WeatherList({ path, detail, tz }: { path: string; detail: Detail | null; tz: string | undefined }) {
  const [state, setState] = useState<{ path: string; days?: WeatherDay[]; error?: string; loading?: boolean } | null>(null);
  const cur = state?.path === path ? state : null;
  const load = async () => {
    if (!detail) return;
    setState({ path, loading: true });
    // Geç gelen yanıt bu arada açılan başka kaydın durumunu ezmesin.
    const mine = (next: NonNullable<typeof state>) => setState((s) => (s?.path === path ? next : s));
    try {
      const w = await weatherFor(detail);
      mine({ path, days: weatherDays(w, tz) });
    } catch (e) {
      mine({ path, error: String(e) });
    }
  };
  return (
    <div className="stop-list">
      <button
        className="stat stat-btn"
        onClick={() => (cur?.days ? setState(null) : load())}
        disabled={!detail || cur?.loading}
        title="Kaydın yapıldığı saatlerdeki hava (Open-Meteo geçmiş hava arşivi; internet gerekir)"
      >
        <span>Hava durumu {cur?.days ? "▾" : "▸"}</span>
        <strong>{cur?.loading ? "alınıyor…" : cur?.days ? weatherSummary(cur.days) : "göster"}</strong>
      </button>
      {cur?.error && <div className="error small-note">{cur.error}</div>}
      {cur?.days && (
        <ul>
          {cur.days.map((d) => {
            const [icon, label] = weatherLabel(d.code);
            return (
              <li key={d.day} title={label}>
                <span className="stop-time">{isoToTr(d.day).slice(0, 5)}</span>
                <span>
                  {icon} {d.min != null ? `${Math.round(d.min)}–${Math.round(d.max!)} °C` : "—"}
                  {d.precipMm >= 0.5 ? ` · ${fmtDecimal(d.precipMm, 0)} mm` : ""}
                  {d.windMax != null ? ` · rüzgâr ≤ ${Math.round(d.windMax)} km/sa` : ""}
                </span>
              </li>
            );
          })}
        </ul>
      )}
    </div>
  );
}

function weatherSummary(days: WeatherDay[]): string {
  const t = days.flatMap((d) => (d.min != null ? [d.min, d.max!] : []));
  if (!t.length) return "veri yok";
  const [icon] = weatherLabel(Math.max(...days.map((d) => d.code ?? 0)));
  return `${icon} ${Math.round(Math.min(...t))}–${Math.round(Math.max(...t))} °C`;
}

function StatCards({ st, children }: { st: Stats; children?: React.ReactNode }) {
  const cards: [string, string][] = [
    ["Mesafe", fmtDistance(st.distanceM)],
    ["Toplam süre", fmtDuration(st.durationMs)],
    ["Hareket süresi", fmtDuration(st.movingMs)],
    ["Ort. hız", fmtSpeed(st.avgMovingSpeedMs)],
    ["Ort. tempo", fmtPace(st.avgMovingSpeedMs)],
    ["Maks. hız", fmtSpeed(st.maxSpeedMs)],
    ["Tırmanış", fmtElevation(st.elevationGainM)],
    ["İniş", fmtElevation(st.elevationLossM)],
    ["En düşük", fmtElevation(st.minEleM)],
    ["En yüksek", fmtElevation(st.maxEleM)],
  ];
  if (st.avgHr != null) cards.push(["Ort. nabız", fmtUnit(st.avgHr, "atım/dk")], ["Maks. nabız", fmtUnit(st.maxHr, "atım/dk")]);
  if (st.avgCad != null) cards.push(["Ort. kadans", fmtUnit(st.avgCad, "dev/dk")]);
  if (st.avgPower != null) cards.push(["Ort. güç", fmtUnit(st.avgPower, "W")], ["Maks. güç", fmtUnit(st.maxPower, "W")]);
  if (st.avgTemp != null) cards.push(["Ort. sıcaklık", fmtUnit(st.avgTemp, "°C", 1)]);
  return (
    <div className="stat-grid">
      {cards.map(([k, v]) => (
        <div className="stat" key={k}>
          <span>{k}</span>
          <strong>{v}</strong>
        </div>
      ))}
      {children}
    </div>
  );
}

function ColorPicker({ color, onColor }: { color: string; onColor(c: string): void }) {
  const [open, setOpen] = useState(false);
  return (
    <div className="color-picker">
      <button
        className="swatch big"
        style={{ background: color }}
        onClick={() => setOpen((v) => !v)}
        title="Rengi değiştir"
        aria-label="Rengi değiştir"
      />
      {open && (
        <div className="color-pop" onMouseLeave={() => setOpen(false)}>
          {PALETTE.map((c) => (
            <button
              key={c}
              className={`swatch big${c === color ? " picked" : ""}`}
              style={{ background: c }}
              onClick={() => {
                onColor(c);
                setOpen(false);
              }}
              aria-label={c}
            />
          ))}
          <input type="color" value={color} onChange={(e) => onColor(e.target.value)} title="Özel renk" />
        </div>
      )}
    </div>
  );
}

/** Noktaları seyrek kayıt (ortalama 40 m'den uzun adım): yola oturtma
 * önerilir. Sık kayıtlar zaten yolu izliyor. */
function isSparse(s: FileSummary): boolean {
  const n = s.stats.pointCount;
  return n >= 2 && s.stats.distanceM / (n - 1) > 40;
}

export function DetailPanel(p: Props) {
  const s = p.entry.summary;
  const legs = legsOf(s);
  const nights = useMemo(() => nightsOf(s, p.places), [s, p.places]);
  const st = s.stats;
  /** Durakta biriken noktaların sadeleştirilmesiyle düşenler (sıçramalardan ayrı). */
  const collapsed = s.collapsedPoints ?? 0;
  const tz = tzOf(s);
  const [infoOpen, setInfoOpen] = useState(false);
  const dragStart = useRef<{ y: number; h: number } | null>(null);
  const available = useMemo(() => (p.detail ? ALL_METRICS.filter((m) => hasMetric(p.detail!, m)) : []), [p.detail]);
  const timeOk = p.detail ? canUseTime(p.detail) : false;
  // Mesafesi olmayan kayıtta (koşu bandı, sabit nabız kaydı) mesafe ekseninde
  // tüm örnekler 0 km'ye yığılır: zaman ekseni kullanılır.
  const distOk = !p.detail || (p.detail.dist[p.detail.dist.length - 1] ?? 0) > 0 || !timeOk;
  const axis = !timeOk ? "dist" : !distOk ? "time" : p.xAxis;
  const d = p.detail;
  const i = p.hoverIdx;
  // Seçili ölçülerin hiçbiri bu kayıtta yoksa (ör. nabız seçili, kayıtta yok) boş
  // grafik yerine kayıttaki ilk uygun ölçü çizilir.
  const chartMetrics = useMemo(() => {
    const own = p.metrics.filter((m) => available.includes(m));
    if (own.length) return own;
    if (available.includes("ele")) return ELE_ONLY;
    return available.length ? available.slice(0, 1) : ELE_ONLY;
  }, [p.metrics, available]);

  // Birden çok güne yayılan kayıtta gün gün gezinme.
  const days = useMemo(() => (d ? detailDays(s, d) : []), [s, d]);
  const dayIdx = p.range ? days.findIndex((x) => x.start === p.range![0] && x.end === p.range![1]) : -1;
  const goDay = (i: number) => {
    const x = days[i];
    p.onPickDay(x ? [x.start, x.end] : null);
  };

  const toggleMetric = (m: Metric) => {
    const next = p.metrics.includes(m) ? p.metrics.filter((x) => x !== m) : [...p.metrics, m];
    p.onMetrics(ALL_METRICS.filter((x) => next.includes(x)));
  };

  const onResizeStart = (e: React.PointerEvent) => {
    dragStart.current = { y: e.clientY, h: p.height };
    (e.target as HTMLElement).setPointerCapture(e.pointerId);
  };
  const onResizeMove = (e: React.PointerEvent) => {
    if (!dragStart.current) return;
    const max = Math.round(window.innerHeight * 0.75);
    p.onResize(Math.max(200, Math.min(max, dragStart.current.h + dragStart.current.y - e.clientY)));
  };

  const fileInfo = (
    <>
      {s.fileName} · {fmtBytes(s.fileSize)} · {fmtNumber(st.pointCount)} nokta
      {st.segmentCount > 1 && ` · ${st.segmentCount} parça`}
      {s.waypoints.length > 0 && ` · ${s.waypoints.length} işaret`}
      {s.removedPoints > 0 && ` · ${fmtNumber(s.removedPoints)} GPS sıçraması ayıklandı`}
      {collapsed > 0 && ` · duraklamalarda ${fmtNumber(collapsed)} nokta sadeleştirildi`}
    </>
  );
  const noPlay = !d || d.lat.length < 2;

  return (
    <section className="detail" style={{ height: p.height }}>
      <div
        className="resize-handle"
        onPointerDown={onResizeStart}
        onPointerMove={onResizeMove}
        onPointerUp={() => (dragStart.current = null)}
        title="Paneli boyutlandırmak için sürükleyin"
      />
      <header className="detail-header">
        <ColorPicker color={p.entry.color} onColor={p.onColor} />
        <div className="detail-title">
          <h2 data-no-i18n>{s.name || s.fileName}</h2>
          <div className="muted">
            {fmtDateTime(st.startTime, tz)}
            {tz && ` (${tz})`}
            {isPhoneFile(s.fileName) && " · iPhone'dan geldi"}
            {!isModern && <> · {fileInfo}</>}
          </div>
          {placeLabel(s) && <div className="muted place-line">{placeLabel(s)}</div>}
          {isModern && <InfoLine summary={s} meta={p.meta} open={infoOpen} onToggle={() => setInfoOpen((v) => !v)} />}
          {p.overlaps.length > 0 && (
            <div className="overlap-line">
              <span>Bu kayıtla çakışan:</span>
              {p.overlaps.slice(0, 3).map((o) => (
                <span key={o.path} className="overlap-item">
                  <span className="swatch" style={{ background: o.color }} />
                  {o.name} ({fmtDuration(o.ms)})
                  <button className="btn tiny" onClick={() => p.onCompareWith(o.path)} title="İki kaydı karşılaştır">
                    Karşılaştır
                  </button>
                </span>
              ))}
              {p.overlaps.length > 3 && <span className="muted">+{p.overlaps.length - 3}</span>}
            </div>
          )}
        </div>
        {p.routeCount > 1 && (
          <Btn icon={<IconRepeat size={15} />} emoji="↻" onClick={p.onOpenRoute} title="Aynı güzergâhtaki kayıtları karşılaştır">
            {`Bu güzergâh: ${p.routeCount} kez`}
          </Btn>
        )}
        <Btn icon={<IconZoomIn size={15} />} onClick={p.onZoom}>
          Yakınlaştır
        </Btn>
        {p.onUndoRewrite ? (
          <Btn icon={<IconArrowBackUp size={15} />} emoji="↶" onClick={p.onUndoRewrite} title="Kaydın düzeltmeden önceki haline dön">
            Düzeltmeyi geri al
          </Btn>
        ) : isModern ? (
          p.rewriting && <span className="muted">{p.rewriting === "elevation" ? "Yükseklikler alınıyor…" : "Yola oturtuluyor…"}</span>
        ) : (
          <>
            <Btn
              icon={<IconMountain size={15} />}
              emoji={p.rewriting === "elevation" ? undefined : "⛰"}
              onClick={() => p.onRewrite("elevation")}
              disabled={p.rewriting != null}
              title="Telefon GPS'inin gürültülü yüksekliğini arazi yüksekliğiyle (Copernicus DEM, 90 m) değiştirir; tırmanış gerçekçi olur. İnternet gerekir (Open-Meteo). Orijinal dosyanız değişmez; geri alınabilir."
            >
              {p.rewriting === "elevation" ? "Yükseklikler alınıyor…" : "Yüksekliği düzelt"}
            </Btn>
            {isSparse(s) && (
              <Btn
                icon={<IconRoad size={15} />}
                emoji={p.rewriting === "snap" ? undefined : "🛣"}
                onClick={() => p.onRewrite("snap")}
                disabled={p.rewriting != null}
                title="Seyrek noktalı kaydı (ör. Google konum geçmişi) yollara oturtur: noktalar arası düz çizgiler izlenen yol olur. İnternet gerekir (OpenStreetMap yönlendirme servisi). Orijinal dosyanız değişmez; geri alınabilir."
              >
                {p.rewriting === "snap" ? "Yola oturtuluyor…" : "Yola oturt"}
              </Btn>
            )}
          </>
        )}
        <Btn icon={<IconDeviceFloppy size={15} />} onClick={p.onExportGpx} title="Farklı kaydet (GPX, KML, TCX, FIT) (Ctrl/⌘+S)">
          Farklı kaydet…
        </Btn>
        {isModern && (
          <MoreActions
            actions={[
              { label: "Hikâye", hint: "Harita, istatistikler ve fotoğraflarla tek sayfalık gezi hikâyesi (HTML)", icon: <IconBook size={16} />, run: p.onStory },
              { label: "Video", hint: "Yolculuğu haritada çizerek video olarak kaydet", icon: <IconVideo size={16} />, run: p.onVideo, disabled: noPlay },
              { label: "Noktaları düzenle", hint: "İzin bir noktasını taşıyın ya da silin; geri alınabilir", icon: <IconPointer size={16} />, run: p.onEditMode, disabled: !d || p.editMode },
              ...(p.onUndoRewrite
                ? []
                : [
                    {
                      label: "Yüksekliği düzelt",
                      hint: "Gürültülü yüksekliği arazi verisiyle değiştirir; internet gerekir, geri alınabilir",
                      icon: <IconMountain size={16} />,
                      run: () => p.onRewrite("elevation"),
                      disabled: p.rewriting != null,
                    },
                    ...(isSparse(s)
                      ? [
                          {
                            label: "Yola oturt",
                            hint: "Seyrek noktalı kaydı yollara oturtur; internet gerekir, geri alınabilir",
                            icon: <IconRoad size={16} />,
                            run: () => p.onRewrite("snap"),
                            disabled: p.rewriting != null,
                          },
                        ]
                      : []),
                  ]),
            ]}
          />
        )}
        <IconBtn icon={<IconX size={18} />} glyph="×" label="Kapat (Esc)" onClick={p.onClose} />
      </header>
      {(!isModern || infoOpen) && (
        <MetaEditor
          summary={s}
          meta={p.meta}
          allTags={p.allTags}
          allPeople={p.allPeople}
          onChange={p.onMeta}
          onAttach={p.onAttach}
          onDetach={p.onDetach}
          onOpenAttachment={p.onOpenAttachment}
        />
      )}
      {isModern && infoOpen && (
        <div className="record-info muted" data-testid="file-info">
          {fileInfo}
        </div>
      )}
      <div className="detail-toolbar">
        <div className="chips" role="group" aria-label="Grafikte gösterilecekler">
          {ALL_METRICS.filter((m) => available.includes(m)).map((m) => (
            <label key={m} className={`chip${p.metrics.includes(m) ? " on" : ""}`}>
              <input type="checkbox" checked={p.metrics.includes(m)} onChange={() => toggleMetric(m)} />
              {METRICS[m].label}
            </label>
          ))}
        </div>
        {days.length > 1 && (
          <div className="day-pick" role="group" aria-label="Gün">
            <button
              className="btn small"
              onClick={() => goDay(dayIdx < 0 ? days.length - 1 : dayIdx - 1)}
              disabled={dayIdx === 0}
              title="Önceki gün"
              aria-label="Önceki gün"
            >
              ‹
            </button>
            <select
              value={dayIdx < 0 ? "" : String(dayIdx)}
              onChange={(e) => goDay(e.target.value === "" ? -1 : Number(e.target.value))}
              title="Kaydın bir gününü seç (grafikte ve haritada o gün seçilir)"
            >
              <option value="">Tüm kayıt · {fmtNumber(days.length)} gün</option>
              {days.map((x, k) => (
                <option key={x.day} value={k}>
                  {isoToTr(x.day)} · {fmtDistance(x.distanceM)}
                </option>
              ))}
            </select>
            <button
              className="btn small"
              onClick={() => goDay(dayIdx < 0 ? 0 : dayIdx + 1)}
              disabled={dayIdx === days.length - 1}
              title="Sonraki gün"
              aria-label="Sonraki gün"
            >
              ›
            </button>
          </div>
        )}
        <div className="segmented small" role="group" aria-label="Yatay eksen">
          <button className={axis === "dist" ? "active" : ""} disabled={!distOk} onClick={() => p.onXAxis("dist")}>
            Mesafe
          </button>
          <button
            className={axis === "time" ? "active" : ""}
            disabled={!timeOk}
            onClick={() => p.onXAxis("time")}
            title={timeOk ? undefined : "Bu kayıtta her noktada zaman bilgisi yok"}
          >
            Zaman
          </button>
        </div>
        <label className="inline-select">
          İzi renklendir
          <select value={p.trackColorBy} onChange={(e) => p.onTrackColorBy(e.target.value as TrackColorBy)}>
            <option value="none">Düz renk</option>
            {available.map((m) => (
              <option key={m} value={m}>
                {METRICS[m].label}
              </option>
            ))}
            {isMixed(legs) && <option value="mode">Ulaşım türü</option>}
          </select>
        </label>
        <div className="play">
          <Btn
            primary
            icon={p.playing ? <IconPlayerPauseFilled size={14} /> : <IconPlayerPlayFilled size={14} />}
            emoji={p.playing ? "❚❚" : "▶"}
            onClick={p.onPlay}
            disabled={noPlay}
            title={d && noPlay ? "Oynatmak için en az iki nokta gerekir" : "Oynat / duraklat (Boşluk)"}
          >
            {p.playing ? "Duraklat" : "Oynat"}
          </Btn>
          {!isModern && (
            <Btn
              icon={<IconVideo size={15} />}
              emoji="🎥"
              onClick={p.onVideo}
              disabled={!d || d.lat.length < 2}
              title="Yolculuğu haritada çizerek video olarak kaydet"
            >
              Video
            </Btn>
          )}
          {(!isModern || p.editMode) && (
            <Btn
              icon={<IconPointer size={15} />}
              emoji="✥"
              active={p.editMode}
              onClick={p.onEditMode}
              disabled={!d}
              title="Haritada izin bir noktasına tıklayın: sürükleyerek taşıyın ya da silin (Delete). Değişiklikler geri alınabilir."
            >
              Noktaları düzenle
            </Btn>
          )}
          {p.editMode && p.editIdx != null && (
            <Btn icon={<IconTrash size={15} />} emoji="🗑" danger onClick={p.onDeletePoint} title="Seçili noktayı sil (Delete)">
              Noktayı sil
            </Btn>
          )}
          {!isModern && (
            <Btn
              icon={<IconBook size={15} />}
              emoji="📖"
              onClick={p.onStory}
              title="Harita, istatistikler, gün gün döküm, yükseklik ve fotoğraflarla tek sayfalık gezi hikâyesi (HTML)"
            >
              Hikâye
            </Btn>
          )}
          {(!isModern || p.playing) && (
            <>
              <select value={p.playSpeed} onChange={(e) => p.onPlaySpeed(Number(e.target.value))} title="Oynatma hızı">
                {PLAY_SPEEDS.map((v) => (
                  <option key={v} value={v}>
                    {v}×
                  </option>
                ))}
              </select>
              <label className="check">
                <input type="checkbox" checked={p.follow} onChange={(e) => p.onFollow(e.target.checked)} />
                Takip et
              </label>
            </>
          )}
        </div>
      </div>

      {p.range && (
        <div className="range-bar">
          <strong>{dayIdx >= 0 ? isoToTr(days[dayIdx].day) : "Seçili aralık"}</strong>
          {p.rangeStats ? (
            <span className="range-stats">
              {fmtDistance(p.rangeStats.distanceM)} · {fmtDuration(p.rangeStats.durationMs)} ·{" "}
              {fmtSpeed(p.rangeStats.avgMovingSpeedMs)} · ↗ {fmtElevation(p.rangeStats.elevationGainM)} · ↘{" "}
              {fmtElevation(p.rangeStats.elevationLossM)}
              {p.rangeStats.avgHr != null && ` · ♥ ${fmtUnit(p.rangeStats.avgHr, "atım/dk")}`}
            </span>
          ) : (
            <span className="muted">hesaplanıyor…</span>
          )}
          <span className="spacer" />
          <Btn icon={<IconZoomIn size={15} />} onClick={p.onZoomRange}>
            Haritada göster
          </Btn>
          <Btn icon={<IconScissors size={15} />} onClick={p.onTrim} title="Aralığı yeni kayıt olarak kaydet">
            Kırp
          </Btn>
          <Btn icon={<IconTrash size={15} />} danger onClick={p.onDeleteRange} title="Aralıktaki noktaları kayıttan sil (hatalı GPS noktaları için; geri alınabilir)">
            Aralığı sil
          </Btn>
          <Btn icon={<IconRepeat size={15} />} onClick={p.onSegmentPasses} title="Bu parçadan aynı yönde geçilen bütün kayıtlar ve süreleri">
            Geçişler
          </Btn>
          <Btn icon={<IconArrowsSplit size={15} />} onClick={p.onSplit} title="Kaydı aralığın başından ikiye böl">
            Buradan böl
          </Btn>
          <IconBtn icon={<IconX size={18} />} glyph="×" label="Seçimi kaldır (çift tıklama)" onClick={() => p.onRange(null)} />
        </div>
      )}

      <div className="detail-body">
        <StatCards st={st}>
          {s.stops.length > 0 && (
            <StopList
              stops={s.stops}
              tz={tz}
              multiDay={days.length > 1}
              places={p.places}
              onNamePlace={p.onNamePlace}
              onFocusPoint={p.onFocusPoint}
            />
          )}
          {legs && (legs.some(isManual) || isPhoneFile(s.fileName) || isMixed(legs)) && (
            <LegList legs={legs} tz={tz} detail={d} onRange={p.onRange} onMode={p.onMode} />
          )}
          {(p.meta.pins?.length ?? 0) > 0 && (
            <PinList
              pins={p.meta.pins!}
              tz={tz}
              onFocusPoint={p.onFocusPoint}
              onChange={(pins) => p.onMeta({ ...p.meta, pins })}
            />
          )}
          {nights.length > 0 && <NightList nights={nights} tz={tz} onFocusPoint={p.onFocusPoint} />}
          <RouteList path={s.path} detail={d} onRange={p.onRange} onFocusPoint={p.onFocusPoint} />
          {s.stats.startTime != null && <WeatherList path={s.path} detail={d} tz={tz} />}
          {d && s.stats.startTime != null && s.start && <SunStats detail={d} start={s.stats.startTime} at={s.start} tz={tz} />}
          {s.activity === "car" && st.distanceM > 0 && (() => {
            const u = fuelFor(st.distanceM, p.fuel);
            return (
              <div className="stat" title={`Ayarlardaki tüketime göre tahmin: ${fmtFuel(u)}, ${fmtCo2(u.co2Kg)}`}>
                <span>Yakıt (tahmini)</span>
                <strong>
                  {fmtFuel(u)} · {fmtMoney(u.cost)}
                </strong>
              </div>
            );
          })()}
        </StatCards>
        <div className="chart-wrap">
          <div className="readout" aria-live="off">
            {d && i != null && i < d.dist.length ? (
              <>
                <span>{fmtTimestamp(d.time[i], tz)}</span>
                <span>{fmtDistance(d.dist[i])}</span>
                {available.map((m) => {
                  const v = metricValues(d, m)[i];
                  const meta = METRICS[m];
                  return (
                    <span key={m}>
                      {meta.label}:{" "}
                      <strong>{m === "speed" ? fmtKmh(v) : fmtUnit(v, meta.unit, meta.digits)}</strong>
                    </span>
                  );
                })}
              </>
            ) : (
              <span className="muted">
                Grafikte ya da haritada iz üzerinde gezinin. Aralık seçmek için grafikte sürükleyin.
              </span>
            )}
          </div>
          <div className="chart-area">
            {d ? (
              <ProfileChart
                detail={d}
                color={p.entry.color}
                metrics={chartMetrics}
                xAxis={axis}
                tz={tz}
                hoverIdx={p.hoverIdx}
                range={p.range}
                onHover={p.onHover}
                onRange={p.onRange}
              />
            ) : p.detailError ? (
              <div className="chart-empty error">{p.detailError}</div>
            ) : (
              <div className="chart-empty">Grafik hazırlanıyor…</div>
            )}
          </div>
        </div>
      </div>
    </section>
  );
}
