import { memo, useMemo, useState } from "react";
import { Badge, Button, Checkbox, CloseButton, Group, Menu, Progress, Select, TextInput, Tooltip } from "@mantine/core";
import {
  IconAdjustmentsHorizontal,
  IconArrowsDiff,
  IconArrowsSort,
  IconCheck,
  IconCopy,
  IconDeviceMobile,
  IconBook,
  IconDownload,
  IconEye,
  IconEyeOff,
  IconFileSpreadsheet,
  IconGitMerge,
  IconMarquee2,
  IconSearch,
  IconTag,
  IconTrash,
  IconX,
} from "@tabler/icons-react";
import { ACTIVITIES } from "../types";
import { filtersActive, resetFilters, type Filters, type GroupBy, type SortKey } from "../prefs";
import { fmtDistance, fmtDuration, fmtElevation, fmtNumber } from "../format";
import { dedupedTotals } from "../days";
import { t } from "../i18n";
import { isPhoneFile } from "../phoneFiles";
import { DateRange } from "../components/DateRange";
import { FileList } from "../components/FileList";
import type { SidebarProps } from "../components/Sidebar";
import { useDebouncedText } from "../hooks/useDebouncedText";
import { activeFilters } from "./activeFilters";

const SORTS: [SortKey, string][] = [
  ["date-desc", "Yeni → eski"],
  ["date-asc", "Eski → yeni"],
  ["name", "Ad"],
  ["distance", "Mesafe"],
];
const GROUPS: [GroupBy, string][] = [
  ["month", "Aya göre"],
  ["year", "Yıla göre"],
  ["trip", "Geziye göre"],
  ["none", "Gruplama yok"],
];

/** Modern görünümde kayıt listesi: arama, filtreler, liste ve toplamlar. */
export const ModernSidebar = memo(function ModernSidebar(p: SidebarProps) {
  const totals = useMemo(() => {
    const vis = p.shown.filter((f) => f.visible).map((f) => f.summary);
    const tt = dedupedTotals(vis, p.filters.from, p.filters.to);
    return { dist: tt.distanceM, moving: tt.movingMs, gain: tt.gainM, visible: vis.length };
  }, [p.shown, p.filters.from, p.filters.to, p.tzMode]); // eslint-disable-line react-hooks/exhaustive-deps

  const phoneCount = useMemo(() => p.files.filter((f) => isPhoneFile(f.summary.fileName)).length, [p.files]);
  const allVisible = p.shown.length > 0 && p.shown.every((f) => f.visible);
  const set = (patch: Partial<Filters>) => p.onFilters({ ...p.filters, ...patch });
  const [query, setQuery] = useDebouncedText(p.filters.query, (q) => set({ query: q }));
  const filtered = p.shown.length !== p.files.length;
  const anyFilter = filtersActive(p.filters);
  const active = activeFilters(p.filters, p.routeLabel ?? null);
  const [filtersOpen, setFiltersOpen] = useState(false);
  const hiddenCount = p.shown.length - totals.visible;
  const multi = [...p.multi];
  const showMultiHint = !p.multiHintSeen && !!p.selected && multi.length <= 1 && p.shown.length > 1;
  // Seçim kutularının görünen değeri <input> içinde: çeviri burada yapılır.
  const opt = (value: string, label: string) => ({ value, label: t(label) });

  return (
    <aside className="sidebar">
      <div className="sidebar-head">
        <h1>Kayıtlar</h1>
        {p.files.length > 0 && (
          <Badge variant="light" size="sm" radius="sm">
            {filtered ? `${fmtNumber(p.shown.length)} / ${fmtNumber(p.files.length)}` : fmtNumber(p.files.length)}
          </Badge>
        )}
        <span className="spacer" />
        {anyFilter && (
          <button className="link small" onClick={() => p.onFilters(resetFilters(p.filters))}>
            Filtreleri sıfırla
          </button>
        )}
      </div>

      {p.loading && (
        <div style={{ padding: "0 12px 8px" }} aria-live="polite">
          <Progress value={(p.loading.done / Math.max(1, p.loading.total)) * 100} size="sm" animated />
          <div className="muted" style={{ fontSize: 11.5, marginTop: 4 }}>
            Yükleniyor… {fmtNumber(p.loading.done)} / {fmtNumber(p.loading.total)}
          </div>
        </div>
      )}

      {p.files.length === 0 && !p.loading && (
        <div className="empty-hint" style={{ padding: "8px 14px" }}>
          <p className="muted">Kayıtları açmak için dosyaları pencereye bırakın ya da soldaki düğmelerle dosya veya klasör seçin.</p>
          <Group gap={6}>
            <Button size="xs" onClick={p.onOpenFiles}>
              Dosya Aç
            </Button>
            <Button size="xs" variant="default" onClick={p.onOpenFolder}>
              Klasör Aç
            </Button>
          </Group>
        </div>
      )}

      {p.files.length > 0 && (
        <div className="filters">
          <Group gap={6} wrap="nowrap">
            <TextInput
              size="xs"
              style={{ flex: 1 }}
              placeholder="Ad, yer, etiket ya da notta ara…"
              leftSection={<IconSearch size={14} />}
              value={query}
              onChange={(e) => setQuery(e.currentTarget.value)}
              rightSection={query ? <CloseButton size="xs" onClick={() => setQuery("")} aria-label="Aramayı temizle" /> : null}
            />
            <Button
              size="xs"
              px={10}
              variant={filtersOpen ? "light" : "default"}
              leftSection={<IconAdjustmentsHorizontal size={15} />}
              aria-expanded={filtersOpen}
              onClick={() => setFiltersOpen((v) => !v)}
            >
              Filtrele
            </Button>
          </Group>

          {(active.length > 0 || p.duplicateGroups > 0) && (
            <div className="active-filters">
              {active.map((x) => (
                <button key={x.id} className="active-filter" onClick={() => set(x.clear)} title="Bu filtreyi kaldır">
                  <span>{x.label}</span>
                  {x.value && <span data-no-i18n>: {x.value}</span>}
                  <IconX size={12} aria-hidden />
                </button>
              ))}
              {p.duplicateGroups > 0 && (
                <Tooltip label="Aynı yolculuğun farklı adla ya da biraz farklı kesilmiş kopyaları: hangisi tutulsun?">
                  <Button size="compact-xs" variant="light" color="orange" leftSection={<IconCopy size={14} />} onClick={p.onDuplicates}>
                    Kopyalar ({fmtNumber(p.duplicateGroups)})
                  </Button>
                </Tooltip>
              )}
            </div>
          )}

          {filtersOpen && (
            <div className="filter-panel">
              <DateRange from={p.filters.from} to={p.filters.to} years={p.years} onChange={(from, to) => set({ from, to })} />
              {(p.filters.from || p.filters.to) && (
                <Checkbox
                  size="xs"
                  label="Tarihsiz kayıtları da göster"
                  checked={p.filters.includeUndated}
                  onChange={(e) => set({ includeUndated: e.currentTarget.checked })}
                />
              )}
              <Group gap={6} grow wrap="nowrap">
                <Select
                  size="xs"
                  aria-label="Etkinlik türüne göre filtrele"
                  allowDeselect={false}
                  value={p.filters.activity}
                  onChange={(v) => set({ activity: v ?? "" })}
                  data={[opt("", "Tüm türler"), ...ACTIVITIES.map((a) => ({ value: a.id, label: `${a.icon} ${t(a.label)}` }))]}
                />
                <Select
                  size="xs"
                  aria-label="Etikete göre filtrele"
                  allowDeselect={false}
                  disabled={!p.allTags.length}
                  value={p.filters.tag}
                  onChange={(v) => set({ tag: v ?? "" })}
                  data={[opt("", p.allTags.length ? "Tüm etiketler" : "Etiket yok"), ...p.allTags.map((x) => ({ value: x, label: x }))]}
                />
              </Group>
              <Group gap={6}>
                {(phoneCount > 0 || p.filters.source === "phone") && (
                  <Tooltip label="Yalnızca iPhone'daki GPXer'dan gelen kayıtları göster">
                    <Button
                      size="compact-xs"
                      variant={p.filters.source === "phone" ? "filled" : "light"}
                      aria-pressed={p.filters.source === "phone"}
                      leftSection={<IconDeviceMobile size={14} />}
                      onClick={() => set({ source: p.filters.source === "phone" ? "" : "phone" })}
                    >
                      iPhone ({fmtNumber(phoneCount)})
                    </Button>
                  </Tooltip>
                )}
                <Tooltip label="Haritada sürükleyerek bir alan çizin; yalnızca oradan geçen kayıtlar listelenir">
                  <Button
                    size="compact-xs"
                    variant={p.areaMode ? "filled" : "light"}
                    leftSection={<IconMarquee2 size={14} />}
                    onClick={() => p.onAreaMode(!p.areaMode)}
                  >
                    Alan seç
                  </Button>
                </Tooltip>
                <Tooltip
                  label={
                    p.overlaps.size
                      ? "Yalnızca zamanı başka bir kayıtla en az 30 dakika çakışan kayıtları göster (ör. aynı anda iki cihazla kaydedilenler)"
                      : "Zamanı çakışan kayıt yok"
                  }
                >
                  <Button
                    size="compact-xs"
                    variant={p.filters.overlap ? "filled" : "light"}
                    leftSection={<IconArrowsDiff size={14} />}
                    disabled={!p.overlaps.size && !p.filters.overlap}
                    onClick={() => set({ overlap: !p.filters.overlap })}
                  >
                    Çakışanlar{p.overlaps.size ? ` (${fmtNumber(p.overlaps.size)})` : ""}
                  </Button>
                </Tooltip>
              </Group>
              <button className="link small" onClick={p.onSearch}>
                Mesafe, gün, kişi ve kayıtlı aramalar…
              </button>
            </div>
          )}
          {p.areaMode && <div className="hint">Haritada sürükleyerek bir alan çizin (Esc: vazgeç).</div>}
          <Group justify="space-between" wrap="nowrap">
            <Checkbox size="xs" label="Tümü" checked={allVisible} onChange={() => p.onToggleAll(!allVisible)} />
            <Menu shadow="md" width={200} position="bottom-end" closeOnItemClick={false}>
              <Menu.Target>
                <button className="link small sort-button" aria-label="Sıralama ve gruplama">
                  <IconArrowsSort size={13} aria-hidden />
                  <span>{SORTS.find(([k]) => k === p.filters.sort)![1]}</span>
                  <span className="muted" aria-hidden>
                    ·
                  </span>
                  <span>{GROUPS.find(([k]) => k === p.groupBy)![1]}</span>
                </button>
              </Menu.Target>
              <Menu.Dropdown>
                <Menu.Label>Sıralama</Menu.Label>
                {SORTS.map(([k, label]) => (
                  <Menu.Item key={k} onClick={() => set({ sort: k })} rightSection={p.filters.sort === k && <IconCheck size={14} />}>
                    {label}
                  </Menu.Item>
                ))}
                <Menu.Divider />
                <Menu.Label>Gruplama</Menu.Label>
                {GROUPS.map(([k, label]) => (
                  <Menu.Item key={k} onClick={() => p.onGroupBy(k)} rightSection={p.groupBy === k && <IconCheck size={14} />}>
                    {label}
                  </Menu.Item>
                ))}
              </Menu.Dropdown>
            </Menu>
          </Group>
        </div>
      )}

      {multi.length > 1 && (
        <div className="multi-bar">
          <Group justify="space-between">
            <strong>{multi.length} kayıt seçili</strong>
            <CloseButton size="sm" onClick={p.onClearMulti} aria-label="Seçimi temizle" />
          </Group>
          <Group gap={4}>
            {multi.length === 2 && (
              <Button size="compact-xs" leftSection={<IconArrowsDiff size={14} />} onClick={p.onCompare}>
                Karşılaştır
              </Button>
            )}
            <Button size="compact-xs" variant="default" leftSection={<IconGitMerge size={14} />} onClick={p.onMerge}>
              Birleştir
            </Button>
            <Button size="compact-xs" variant="default" leftSection={<IconTag size={14} />} onClick={p.onTagMany}>
              Etiketle
            </Button>
            <Button size="compact-xs" variant="default" leftSection={<IconFileSpreadsheet size={14} />} onClick={p.onExportCsv}>
              CSV
            </Button>
            <Button size="compact-xs" variant="default" leftSection={<IconDownload size={14} />} onClick={p.onExportMulti}>
              Dışa aktar…
            </Button>
            <Button size="compact-xs" variant="default" leftSection={<IconBook size={14} />} onClick={p.onTripStory}>
              Gezi hikâyesi…
            </Button>
            <Button size="compact-xs" variant="default" leftSection={<IconEye size={14} />} onClick={() => p.onSetVisible(multi, true)}>
              Göster
            </Button>
            <Button size="compact-xs" variant="default" leftSection={<IconEyeOff size={14} />} onClick={() => p.onSetVisible(multi, false)}>
              Gizle
            </Button>
            <Button size="compact-xs" variant="light" color="red" leftSection={<IconTrash size={14} />} onClick={() => p.onRemove(multi)}>
              Kaldır
            </Button>
          </Group>
        </div>
      )}

      <FileList {...p} />

      {/* Listenin altında: üstte olsaydı ilk tıkta satırları kaydırır, çift
          tıklamanın ikincisi başka kayda düşerdi. */}
      {showMultiHint && (
        <div className="hint multi-hint" style={{ margin: "0 10px 8px" }}>
          <span>Ctrl/⌘ ile birden çok kayıt seçip karşılaştırabilir ya da birleştirebilirsiniz.</span>
          <CloseButton size="xs" icon={<IconX size={12} />} onClick={p.onDismissMultiHint} aria-label="İpucunu kapat" />
        </div>
      )}

      {p.files.length > 0 && (
        <div className="totals">
          <div className="muted" style={{ fontSize: 11.5 }}>
            <strong style={{ color: "var(--text)" }}>{fmtNumber(p.shown.length)}</strong> kayıt gösteriliyor
            {hiddenCount > 0 && <span title="Filtreye uyan ama haritada gizlenen kayıtlar toplamlara katılmaz"> · {fmtNumber(hiddenCount)} gizli</span>}
          </div>
          <div className="totals-cards">
            <div>
              <span>Mesafe</span>
              <strong>{fmtDistance(totals.dist)}</strong>
            </div>
            <div>
              <span>Hareket</span>
              <strong>{fmtDuration(totals.moving)}</strong>
            </div>
            <div>
              <span>Tırmanış</span>
              <strong>{fmtElevation(totals.gain)}</strong>
            </div>
          </div>
          <Button
            fullWidth
            size="xs"
            variant="default"
            leftSection={<IconDownload size={14} />}
            onClick={p.onExportFiltered}
            disabled={p.shown.length === 0}
            title="Listede görünen (filtreye uyan) tüm kayıtları tek dosyada dışa aktar (GPX, KML, TCX, FIT)"
          >
            {filtered ? "Filtrelenenleri dışa aktar…" : "Tümünü dışa aktar…"}
          </Button>
        </div>
      )}
    </aside>
  );
});
