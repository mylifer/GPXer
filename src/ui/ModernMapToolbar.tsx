import { useLayoutEffect, useRef, useState, type ReactNode } from "react";
import { ActionIcon, Badge, Button, Checkbox, NativeSelect, Popover, SegmentedControl, Switch, Tooltip } from "@mantine/core";
import { IconCamera, IconChevronDown, IconDownload, IconMap2, IconSearch, IconZoomScan } from "@tabler/icons-react";
import type { Prefs } from "../prefs";
import { fmtNumber } from "../format";
import { t } from "../i18n";
import { BASE_LAYERS } from "../map/style";
import { ModernPhotoControl } from "./ModernPhotoControl";
import type { MapToolbar } from "../components/MapToolbar";

type Props = Parameters<typeof MapToolbar>[0];

function Section({ title, children }: { title: string; children: ReactNode }) {
  return (
    <section className="map-panel-section">
      <h3>{title}</h3>
      {children}
    </section>
  );
}

/** Modern görünümde haritanın üstü: arama, tek "Harita" menüsü ve tümüne yakınlaştırma. */
export function ModernMapToolbar(p: Props) {
  const { prefs, up, files, settings } = p;
  const [open, setOpen] = useState(false);
  const ref = useRef<HTMLDivElement>(null);
  // Bildirimler araç çubuğunun altında dursun (bkz. MapToolbar).
  useLayoutEffect(() => {
    const el = ref.current;
    const host = el?.parentElement;
    if (!el || !host) return;
    const set = () => host.style.setProperty("--toolbar-bottom", `${el.offsetTop + el.offsetHeight}px`);
    set();
    const ro = new ResizeObserver(set);
    ro.observe(el);
    return () => ro.disconnect();
  }, []);
  const has = files.length > 0;
  const layers = [
    ...(has
      ? [
          {
            id: "stops",
            label: "Duraklamalar",
            title: "Tüm kayıtlarda en sık duraklama yapılan yerler",
            on: prefs.stopsLayer,
            toggle: () => up({ stopsLayer: !prefs.stopsLayer }),
          },
          {
            id: "flights",
            label: p.libraryFlights ? `Uçuşlar (${fmtNumber(p.libraryFlights)})` : "Uçuşlar",
            title: p.libraryFlights
              ? "300 km/sa üstü boşluklar yay olarak çizilir"
              : "Kayıtlarda uçuş bulunamadı (300 km/sa üstü, 100 km'den uzun boşluk)",
            on: prefs.flightsLayer,
            toggle: () => up({ flightsLayer: !prefs.flightsLayer }),
          },
          {
            id: "gaps",
            label: "Boşluklar",
            title: "Seçili kayıtta nokta kaydedilmemiş aralıkları kesik çizgiyle göster",
            on: prefs.showGaps,
            toggle: () => up({ showGaps: !prefs.showGaps }),
          },
        ]
      : []),
    { id: "regions", label: "Gezilen il ve ülkeler", on: prefs.regionsLayer, toggle: () => up({ regionsLayer: !prefs.regionsLayer }) },
    { id: "terrain", label: "3B arazi", on: prefs.terrain3d, toggle: () => up({ terrain3d: !prefs.terrain3d }) },
    { id: "explorer", label: "Keşif kareleri", on: prefs.explorerLayer, toggle: () => up({ explorerLayer: !prefs.explorerLayer }) },
    { id: "bookmarks", label: "Yer imleri", on: prefs.bookmarksLayer, toggle: () => up({ bookmarksLayer: !prefs.bookmarksLayer }) },
    ...prefs.customLayers.map((l) => ({
      id: `ozel-${l.id}`,
      own: true,
      label: l.name,
      on: l.on,
      toggle: () => up({ customLayers: prefs.customLayers.map((x) => (x.id === l.id ? { ...x, on: !x.on } : x)) }),
    })),
  ];
  // Bunlar baştan açıktır; sayaç yalnızca kullanıcının açtıklarını sayar.
  const usual = ["flights", "gaps", "bookmarks"];
  const active = layers.filter((l) => l.on && !usual.includes(l.id)).length + (has && prefs.heatmap ? 1 : 0);
  const run = (f: () => void) => () => {
    setOpen(false);
    f();
  };
  const cleanTitle = settings?.stats.cleanSpikes
    ? `GPS gürültüsü temizleniyor: ${fmtNumber(files.reduce((n, f) => n + f.summary.removedPoints, 0))} GPS sıçraması ayıklandı. Orijinal dosyalar değişmez.`
    : "GPS gürültüsü temizlenmiyor; kayıtlar olduğu gibi gösteriliyor.";

  return (
    <div className="map-toolbar modern" ref={ref}>
      <div className="tool-group">
        {p.search}
        <Popover opened={open} onChange={setOpen} position="bottom-start" shadow="md" width={320} trapFocus>
          <Popover.Target>
            <Button
              size="compact-sm"
              variant={open || active ? "light" : "subtle"}
              color={open || active ? undefined : "gray"}
              leftSection={<IconMap2 size={16} />}
              rightSection={<IconChevronDown size={14} />}
              onClick={() => setOpen((v) => !v)}
            >
              Harita
              {active > 0 && (
                <Badge size="xs" circle ml={6}>
                  {active}
                </Badge>
              )}
            </Button>
          </Popover.Target>
          <Popover.Dropdown className="map-panel" aria-label="Harita görünümü">
            <Section title="Altlık">
              <div className="base-grid" role="radiogroup" aria-label="Altlık">
                {BASE_LAYERS.map((l) => (
                  <button
                    key={l.id}
                    role="radio"
                    aria-checked={p.baseLayer === l.id}
                    className={p.baseLayer === l.id ? "on" : ""}
                    onClick={() => p.setBaseLayer(l.id)}
                  >
                    {l.label}
                  </button>
                ))}
              </div>
            </Section>
            {has && (
              <Section title="İzler">
                <SegmentedControl
                  fullWidth
                  size="xs"
                  radius="md"
                  value={prefs.heatmap ? "heat" : "tracks"}
                  onChange={(v) => up({ heatmap: v === "heat" })}
                  data={[
                    { value: "tracks", label: t("İzler") },
                    { value: "heat", label: t("Isı haritası") },
                  ]}
                />
                <NativeSelect
                  size="xs"
                  aria-label="İz renkleri"
                  disabled={prefs.heatmap}
                  value={prefs.colorMode}
                  onChange={(e) => up({ colorMode: e.currentTarget.value as Prefs["colorMode"] })}
                  data={[
                    { value: "file", label: t("Renk: dosyaya göre") },
                    { value: "date", label: t("Renk: tarihe göre") },
                  ]}
                />
                {settings && (
                  <Switch
                    size="xs"
                    label="GPS gürültüsünü temizle"
                    title={cleanTitle}
                    checked={settings.stats.cleanSpikes}
                    onChange={() => p.applySettings({ ...settings, stats: { ...settings.stats, cleanSpikes: !settings.stats.cleanSpikes } })}
                  />
                )}
              </Section>
            )}
            <Section title="Katmanlar">
              <div className="layer-grid">
                {layers.map((l) => (
                  <Checkbox
                    key={l.id}
                    size="xs"
                    label={"own" in l ? <span data-no-i18n>{l.label}</span> : l.label}
                    title={"title" in l ? l.title : undefined}
                    checked={l.on}
                    onChange={l.toggle}
                  />
                ))}
              </div>
            </Section>
            <Section title="Fotoğraflar">
              <ModernPhotoControl
                count={p.placedPhotos.placed.length}
                unplaced={p.placedPhotos.unplaced}
                on={prefs.photosLayer}
                offset={prefs.photoOffsetH}
                onToggle={() => up({ photosLayer: !prefs.photosLayer })}
                onOffset={(photoOffsetH) => up({ photoOffsetH })}
                onAdd={(folder) => run(() => p.pickPhotos(folder))()}
                onClear={run(p.clearPhotos)}
                onTrack={run(p.photoTrack)}
              />
            </Section>
            <Section title="Kaydet ve indir">
              <div className="menu-actions">
                {has && (
                  <Button size="compact-xs" variant="default" leftSection={<IconCamera size={14} />} onClick={run(p.exportPng)} title="Ctrl/⌘+Shift+E">
                    Harita görüntüsünü kaydet
                  </Button>
                )}
                <Button size="compact-xs" variant="default" leftSection={<IconDownload size={14} />} onClick={run(p.downloadArea)}>
                  Görünen alanı çevrimdışı için indir
                </Button>
                <Button size="compact-xs" variant="default" leftSection={<IconSearch size={14} />} onClick={run(p.openStreets)}>
                  Sokakları çevrimdışı aramaya ekle
                </Button>
              </div>
            </Section>
          </Popover.Dropdown>
        </Popover>
        {has && (
          <Tooltip label="Tümüne yakınlaştır (Ctrl/⌘+0)">
            <ActionIcon size={30} onClick={p.fitAll} aria-label="Tümüne yakınlaştır">
              <IconZoomScan size={18} />
            </ActionIcon>
          </Tooltip>
        )}
      </div>
    </div>
  );
}
