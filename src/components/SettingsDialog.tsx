import { useEffect, useRef, useState, type ReactNode } from "react";
import { IconArrowLeft, IconTrash, IconX } from "@tabler/icons-react";
import { lang, saveLang, t, type Lang } from "../i18n";
import { reportProblems, verifySummary } from "../hooks/useArchive";
import { saveUiMode, uiMode, type UiMode } from "../ui/mode";
import { CustomLayersEditor } from "./CustomLayersEditor";
import { FUEL_KINDS, type FuelKind, type FuelPrefs } from "../fuel";
import { chooseMain, planOf, settingsOf } from "../folders";
import type { Goals, Prefs } from "../prefs";
import { archiveCheck, archiveInfo, backupNow, verifyLastBackup, exportOpenArchive, clearTileCache, streetsInfo, syncInfo, tileCacheInfo, type ArchiveReport, type NamedPlace, type Settings } from "../api";
import { fmtBytes, fmtDate, fmtNumber, fmtTimestamp, type TzMode } from "../format";
import { mergeEdits } from "../places";
import { fmtAgo } from "../settingsStatus";
import { Modal } from "./Modal";
import { PAGES, SettingsHome, type Page } from "./settings/Home";
import { Choice, FolderName, Group, NumberField, Row, Switch } from "./settings/parts";

/** Etkinlik türüne göre hazır eşikler. */
const PRESETS: { id: string; label: string; movingKmh: number; eleM: number }[] = [
  { id: "walk", label: "Yürüyüş / doğa yürüyüşü", movingKmh: 1.0, eleM: 5 },
  { id: "run", label: "Koşu", movingKmh: 2.5, eleM: 3 },
  { id: "bike", label: "Bisiklet", movingKmh: 3.5, eleM: 3 },
  { id: "car", label: "Araç / motosiklet", movingKmh: 6.0, eleM: 5 },
  { id: "default", label: "Varsayılan", movingKmh: 1.8, eleM: 3 },
];

const r1 = (v: number) => Math.round(v * 10) / 10;

interface Props {
  settings: Settings;
  /** Arayüz tercihleri (bu pencerede düzenlenenler). */
  prefs: Prefs;
  /** Kayıt bitince çözülür (dil değişince sayfa ondan sonra yenilenir). */
  onSave(s: Settings, prefs: Partial<Prefs>, places: NamedPlace[]): Promise<void>;
  /** Adlandırılmış yerler (ad, yarıçap düzenlenir, silinir). */
  places: NamedPlace[];
  onPickFolder(): Promise<string | null>;
  onClose(): void;
  /** Kütüphanedeki kayıt sayısı (boşaltma düğmesi için). */
  libraryCount: number;
  /** Telefondan gelen en son gün ("2026-12-23"). */
  phoneDay: string | null;
  /** Kütüphanenin tamamını kaldırır (onay ayrıca sorulur). */
  onClearLibrary(): void;
  /** Kütüphaneyi tek dosyaya yedekler / yedekten geri yükler. */
  onBackup(): Promise<void>;
  onRestore(): void;
  /** Kayıtlı eşitleme klasörüyle şimdi eşitler. */
  onSyncNow(): Promise<void>;
}

export function SettingsDialog({
  settings,
  prefs,
  onSave,
  onPickFolder,
  onClose,
  libraryCount,
  phoneDay,
  onClearLibrary,
  onBackup,
  onRestore,
  onSyncNow,
  places: initialPlaces,
}: Props) {
  const [places, setPlaces] = useState(initialPlaces);
  const [openedPlaces] = useState(initialPlaces);
  const editPlace = (id: string, patch: Partial<NamedPlace>) =>
    setPlaces((list) => list.map((x) => (x.id === id ? { ...x, ...patch } : x)));
  const [movingKmh, setMovingKmh] = useState(r1(settings.stats.movingSpeedMs * 3.6));
  const [eleM, setEleM] = useState(settings.stats.elevationThresholdM);
  const [plan, setPlan] = useState(() => planOf(settings));
  const folderSettings = settingsOf(plan);
  const syncUnsaved = folderSettings.syncFolder !== (settings.syncFolder ?? null);
  const [backupFolder, setBackupFolder] = useState<string | null>(settings.backupFolder ?? null);
  const [backupDays, setBackupDays] = useState(settings.backupDays || 7);
  const [backupFolder2, setBackupFolder2] = useState<string | null>(settings.backupFolder2 ?? null);
  const [backupPassword, setBackupPassword] = useState(settings.backupPassword ?? "");
  const [archive, setArchive] = useState<{
    busy?: string;
    report?: ArchiveReport;
    msg?: string;
    verify?: { text: string; bad: boolean };
    lastBackup?: number | null;
    lastCheck?: number | null;
    lastVerify?: number | null;
  }>({});
  const refreshInfo = () =>
    archiveInfo()
      .then((i) => i && setArchive((a) => ({ ...a, lastBackup: i.lastBackup, lastCheck: i.lastCheck, lastVerify: i.lastVerify })))
      .catch(() => {});
  useEffect(() => {
    void refreshInfo();
  }, []);
  const [syncLast, setSyncLast] = useState<number | null>(null);
  const [syncBusy, setSyncBusy] = useState(false);
  useEffect(() => {
    syncInfo()
      .then((i) => setSyncLast(i?.last ?? null))
      .catch(() => {});
  }, []);
  const [tz, setTz] = useState<TzMode>(prefs.tzMode);
  const [fuel, setFuel] = useState<FuelPrefs>(prefs.fuel);
  const [goals, setGoals] = useState<Goals>(prefs.goals);
  const [layers, setLayers] = useState(prefs.customLayers);
  const [language, setLanguage] = useState<Lang>(lang);
  const [ui, setUi] = useState<UiMode>(uiMode);
  const [clean, setClean] = useState(settings.stats.cleanSpikes);
  const [perType, setPerType] = useState(settings.stats.perType);
  const [stays, setStays] = useState(settings.stats.collapseStays);
  const preset = PRESETS.find((p) => p.movingKmh === movingKmh && p.eleM === eleM)?.id ?? "";

  const save = () => {
    // Dil değişince arayüz yeniden yüklenir (çeviri ve biçimler açılışta kurulur).
    // Dil ya da görünüm değişince arayüz yeniden yüklenir.
    const reload = language !== lang || ui !== uiMode;
    if (language !== lang) saveLang(language);
    if (ui !== uiMode) saveUiMode(ui);
    const saved = onSave(
      {
        ...settings,
        stats: {
          ...settings.stats,
          movingSpeedMs: Math.max(0, movingKmh || 0) / 3.6,
          elevationThresholdM: Math.max(0, eleM || 0),
          cleanSpikes: clean,
          perType,
          collapseStays: stays,
        },
        ...folderSettings,
        backupFolder,
        backupDays,
        backupFolder2: backupFolder ? backupFolder2 : null,
        backupPassword: backupFolder && backupPassword ? backupPassword : null,
      },
      { tzMode: tz, customLayers: layers, goals: { km: Math.max(0, goals.km || 0), days: Math.max(0, goals.days || 0) }, fuel: { ...fuel, per100: Math.max(0, fuel.per100 || 0), price: Math.max(0, fuel.price || 0) } },
      // Düzenlenmediyse güncel liste olduğu gibi kalır.
      places === openedPlaces ? initialPlaces : mergeEdits(openedPlaces, places, initialPlaces)
        .map((x) => ({ ...x, name: x.name.trim(), radiusM: Math.max(10, Math.min(5000, Math.round(x.radiusM) || 150)) }))
        .filter((x) => x.name),
    );
    if (reload) void saved.finally(() => window.location.reload());
  };

  // Kaydedilmemiş değişiklikler: açılıştaki değerlerle karşılaştırılır.
  const values = { movingKmh, eleM, plan, backupFolder, backupDays, backupFolder2, backupPassword, tz, fuel, goals, layers, language, ui, clean, perType, stays, places };
  const [opened] = useState(values);
  const changed = (Object.keys(values) as (keyof typeof values)[]).filter((k) => JSON.stringify(values[k]) !== JSON.stringify(opened[k])).length;

  const [view, setView] = useState<{ page: Page; group?: string } | null>(null);
  const heading = useRef<HTMLHeadingElement>(null);
  const moved = useRef(false);
  const go = (page: Page | null, group?: string) => {
    moved.current = true;
    setView(page && { page, group });
  };
  useEffect(() => {
    if (!moved.current) return;
    heading.current?.focus({ preventScroll: true });
    const target = view?.group && document.getElementById(`set-${view.group}`);
    if (target) target.scrollIntoView({ block: "start" });
    else heading.current?.closest(".modal")?.querySelector(".modal-body")?.scrollTo(0, 0);
  }, [view]);

  /** Arşiv işini çalıştırır; hatası da sonuç olarak yazılır. */
  const run = async (busy: NonNullable<typeof archive.busy>, job: () => Promise<Partial<typeof archive>>) => {
    setArchive((a) => ({ ...a, busy, msg: undefined, ...(busy === "verify" ? { verify: undefined } : {}) }));
    try {
      const done = await job();
      setArchive((a) => ({ ...a, busy: undefined, ...done }));
    } catch (e) {
      setArchive((a) => ({ ...a, busy: undefined, msg: String(e) }));
    }
  };
  const pick = async (use: (folder: string) => void) => {
    const f = await onPickFolder();
    if (f) use(f);
  };
  const backupUnsaved = backupFolder !== (settings.backupFolder ?? null);
  const reportText = archive.report ? reportProblems(archive.report) : null;
  const problem = reportText ?? (archive.verify?.bad ? archive.verify.text : null);

  const backupButton = (
    <button
      className="btn"
      disabled={!settings.backupFolder || backupUnsaved || !!archive.busy}
      title={backupUnsaved ? "Önce ayarları kaydedin" : !settings.backupFolder ? "Önce yedek klasörünü seçin" : undefined}
      onClick={() => run("backup", async () => ({ msg: `${t("Yedek alındı:")} ${await backupNow()}`, lastBackup: Date.now() }))}
    >
      {archive.busy === "backup" ? "Yedekleniyor…" : "Şimdi yedekle"}
    </button>
  );
  const checkButton = (
    <button
      className="btn"
      disabled={!!archive.busy}
      onClick={() =>
        run("check", async () => {
          const report = await archiveCheck();
          return { report, lastCheck: report.checkedAt };
        })
      }
    >
      {archive.busy === "check" ? "Denetleniyor…" : "Arşivi denetle"}
    </button>
  );
  const results = (
    <div className="set-results" aria-live="polite">
      {archive.report && (
        <div className={`hint${reportText ? " error" : ""}`} data-testid="archive-report">
          {reportText ?? t(`${fmtNumber(archive.report.total)} kaydın hepsi sağlam.`)}
        </div>
      )}
      {archive.verify && (
        <div className={`hint${archive.verify.bad ? " error" : ""}`} data-testid="backup-verify">
          {archive.verify.text}
        </div>
      )}
      {archive.msg && <div className="hint">{archive.msg}</div>}
    </div>
  );

  const pages: Record<Page, () => ReactNode> = {
    general: () => (
      <>
        <Group title="Görünüm">
          <Row title="Arayüz" help="Klasik, uygulamanın ilk tasarımıdır.">
            <Choice<UiMode> label="Arayüz" value={ui} options={[["modern", "Modern"], ["classic", "Klasik"]]} onChange={setUi} />
          </Row>
          <Row title={<span data-no-i18n>Dil / Language</span>}>
            <Choice<Lang> label="Dil / Language" value={language} options={[["tr", "Türkçe"], ["en", "English"]]} onChange={setLanguage} noI18n />
          </Row>
        </Group>
        <Group title="Saatler">
          <Row title="Kayıt saatleri" help="Yurt dışındaki kayıtlarda “Kaydın yeri” oranın yerel saatini gösterir.">
            <Choice<TzMode> label="Kayıt saatleri" value={tz} options={[["local", "Bilgisayarın saati"], ["record", "Kaydın yeri"]]} onChange={setTz} />
          </Row>
        </Group>
        <Group title="Yıllık hedefler">
          <Row title="Mesafe" help="Özet'in başında bu yılki ilerlemeniz görünür. 0: hedef yok.">
            <NumberField label="Mesafe (km)" unit="km" step={100} value={goals.km} onChange={(km) => setGoals({ ...goals, km })} />
          </Row>
          <Row title="Yolda geçen gün">
            <NumberField label="Yolda geçen gün" unit="gün" step={1} value={goals.days} onChange={(days) => setGoals({ ...goals, days })} />
          </Row>
        </Group>
      </>
    ),
    sync: () => (
      <>
        <Group title="GPXer klasörü" id="main-folder">
          <Row
            title={plan.main ? <FolderName path={plan.main} /> : "Klasör seçilmedi."}
            help="iPhone'daki GPXer'da ve öbür bilgisayarlarınızda da aynı klasörü seçin."
            more="iCloud Drive, Google Drive, Dropbox ya da OneDrive'da tek bir klasör yeter. Aynı kayıt birden çok yoldan gelse de kütüphaneye bir kez eklenir."
          >
            <button className="btn" onClick={() => pick((f) => setPlan((p) => chooseMain(p, f)))}>
              {plan.main ? "Klasörü değiştir…" : "Klasör seç…"}
            </button>
            {plan.main && (
              <button className="set-icon" onClick={() => setPlan({ ...plan, main: null, phone: false, computers: false })} title="GPXer klasörünü bırak" aria-label="GPXer klasörünü bırak">
                <IconX size={17} />
              </button>
            )}
          </Row>
          <Row title="iPhone ile eşitle" help="Telefonun günleri gün sürerken de gelir; yer adları, notlar ve ulaşım türleri iki yönlü eşitlenir.">
            <Switch label="iPhone ile eşitle" checked={plan.phone} disabled={!plan.main} onChange={(phone) => setPlan({ ...plan, phone })} />
          </Row>
          <Row
            title="İzlerimi telefonda ve diğer bilgisayarlarda göster"
            help="Bütün kütüphane bu klasöre kopyalanır; açılışta ve 15 dakikada bir eşitlenir."
            more="Kayıtlar, etiket ve notlar, adlandırılmış yerler, yer imleri ve etiket kuralları eşitlenir. Bir bilgisayarda silinen kayıt öbürlerinde çöp kutusuna taşınır; bu yüzden eşitleme yedek yerine geçmez."
          >
            <Switch label="İzlerimi telefonda ve diğer bilgisayarlarda göster" checked={plan.computers} disabled={!plan.main} onChange={(computers) => setPlan({ ...plan, computers })} />
          </Row>
          {plan.computers && (
            <Row title="Son eşitleme" help={syncUnsaved ? "Önce ayarları kaydedin" : syncLast != null ? fmtTimestamp(syncLast, undefined) : "Henüz eşitlenmedi."}>
              <button
                className="btn"
                disabled={!settings.syncFolder || syncUnsaved || syncBusy}
                onClick={async () => {
                  setSyncBusy(true);
                  await onSyncNow();
                  setSyncBusy(false);
                  syncInfo()
                    .then((i) => setSyncLast(i?.last ?? null))
                    .catch(() => {});
                }}
              >
                {syncBusy ? "Eşitleniyor…" : "Şimdi eşitle"}
              </button>
            </Row>
          )}
        </Group>
        <Group title="Başka izlenen klasörler" id="extra-folders" note="Garmin gibi başka kaynakların klasörleri. Alt klasörler dahil, eklenen GPX, FIT, TCX ve KML dosyaları kütüphaneye kendiliğinden eklenir.">
          {plan.extra.map((f) => (
            <Row key={f} title={<FolderName path={f} />}>
              <button className="set-icon" onClick={() => setPlan({ ...plan, extra: plan.extra.filter((x) => x !== f) })} title="İzlemeyi bırak" aria-label="İzlemeyi bırak">
                <IconX size={17} />
              </button>
            </Row>
          ))}
          <Row title={plan.extra.length ? "Başka bir klasörü de izle" : "Başka izlenen klasör yok."}>
            <button className="btn" onClick={() => pick((f) => setPlan((p) => (f === p.main ? { ...p, phone: true } : p.extra.includes(f) ? p : { ...p, extra: [...p.extra, f] })))}>
              Klasör ekle…
            </button>
          </Row>
        </Group>
      </>
    ),
    backup: () => (
      <>
        {results}
        <Group title="Otomatik yedek" id="auto-backup">
          <Row
            title={backupFolder ? <FolderName path={backupFolder} /> : "Otomatik yedek kapalı."}
            help="Harici disk ya da bulut klasörü olabilir. Son 5 yedek kalır."
            more="Ayda bir son yedek açılıp içindeki her kayıt yeniden okunarak doğrulanır."
          >
            <button className="btn" onClick={() => pick(setBackupFolder)}>
              {backupFolder ? "Klasörü değiştir…" : "Yedek klasörü seç…"}
            </button>
            {backupFolder && (
              <button className="set-icon" onClick={() => setBackupFolder(null)} title="Otomatik yedeği kapat" aria-label="Otomatik yedeği kapat">
                <IconX size={17} />
              </button>
            )}
          </Row>
          {backupFolder && (
            <>
              <Row title="Sıklık">
                <select value={backupDays} onChange={(e) => setBackupDays(Number(e.target.value))} aria-label="Yedek aralığı">
                  <option value={1}>Her gün</option>
                  <option value={7}>Haftada bir</option>
                  <option value={30}>Ayda bir</option>
                </select>
              </Row>
              <Row title="Parola (isteğe bağlı)" help="Parolayı unutursanız yedek açılamaz." more="Otomatik yedekler AES-256 ile şifrelenir; klasör buluttaysa konum geçmişiniz açıkta kalmaz. Parola yalnızca bu bilgisayarda saklanır.">
                <input type="password" className="set-text" value={backupPassword} onChange={(e) => setBackupPassword(e.target.value)} placeholder="Boş: şifresiz" aria-label="Otomatik yedek parolası" autoComplete="new-password" />
              </Row>
              <Row title={backupFolder2 ? <FolderName path={backupFolder2} testId="backup-folder2" /> : "İkinci kopya"} help={backupFolder2 ? "İkinci kopya" : "Her otomatik yedek başka bir klasöre de yazılır (ör. biri harici disk, biri bulut)."}>
                {backupFolder2 ? (
                  <button className="set-icon" onClick={() => setBackupFolder2(null)} title="İkinci kopyayı kapat" aria-label="İkinci kopyayı kapat">
                    <IconX size={17} />
                  </button>
                ) : (
                  <button className="btn" onClick={() => pick(setBackupFolder2)}>
                    İkinci klasör seç…
                  </button>
                )}
              </Row>
            </>
          )}
          <Row title="Son yedek" help={backupUnsaved ? "Önce ayarları kaydedin" : archive.lastBackup != null ? fmtTimestamp(archive.lastBackup, undefined) : "Hiç yedek alınmadı."}>
            {settings.backupFolder && (
              <button
                className="btn"
                disabled={!!archive.busy}
                title={archive.lastVerify != null ? `${t("Son doğrulama:")} ${fmtTimestamp(archive.lastVerify, undefined)}` : "Son otomatik yedeği açar ve her kaydı yeniden okur"}
                onClick={() => run("verify", async () => ({ verify: verifySummary(await verifyLastBackup()), lastVerify: Date.now() }))}
              >
                {archive.busy === "verify" ? "Doğrulanıyor…" : "Yedeği doğrula"}
              </button>
            )}
            {backupButton}
          </Row>
        </Group>
        <Group title="Denetim ve taşıma" id="archive">
          <Row
            title="Arşiv denetimi"
            help={archive.lastCheck != null ? t(`Son denetim: ${fmtAgo(archive.lastCheck)}`) : "Henüz denetlenmedi."}
            more="Kayıtlarınızın içerik parmak izi saklanır; haftada bir kaybolan ve bozulan dosyalar aranır."
          >
            {checkButton}
          </Row>
          <Row
            title="Tek dosyaya yedek"
            help="Başka bir bilgisayara (Mac ↔ Windows) taşımak için .zip dosyası."
            more="Kayıtlar, etiketler, notlar, türler, adlandırdığınız yerler ve yer imleri yazılır; isteğe bağlı parolayla (AES-256) şifrelenir. Geri yüklemede kütüphanede zaten olan kayıtlar atlanır, bilgiler birleştirilir. Ayarlar (izlenen klasörler) yedeklenmez."
          >
            <button className="btn" onClick={onRestore}>
              Yedekten geri yükle…
            </button>
            <button className="btn" onClick={() => void onBackup().then(refreshInfo)} disabled={libraryCount === 0}>
              Yedek al…
            </button>
          </Row>
          <Row title="Açık arşiv" help="GPXer olmadan da okunan bir klasör: kayıt dosyaları, liste (CSV), notlar ve tarayıcıda açılan dizin.">
            <button
              className="btn"
              disabled={!!archive.busy}
              onClick={() =>
                run("export", async () => {
                  const r = await exportOpenArchive();
                  return { msg: r ? t(`${fmtNumber(r.records)} kayıt açık arşiv olarak yazıldı: ${r.folder}`) : undefined };
                })
              }
            >
              {archive.busy === "export" ? "Yazılıyor…" : "Açık arşiv olarak dışa aktar…"}
            </button>
          </Row>
        </Group>
        <Group title="Kütüphane" danger>
          <Row title="Kütüphaneyi boşalt" help={t(`${fmtNumber(libraryCount)} kayıt listeden kalkar. Orijinal dosyalarınız silinmez; “Geri al” ile geri getirebilirsiniz.`)}>
            <button className="btn danger" onClick={onClearLibrary} disabled={libraryCount === 0}>
              Kütüphaneyi boşalt…
            </button>
          </Row>
        </Group>
      </>
    ),
    calc: () => (
      <>
        <Group title="GPS temizliği">
          <Row
            title="GPS gürültüsünü temizle"
            help="Bir anlığına uzağa sıçrayan noktalar haritadan ve hesaplardan çıkarılır. Orijinal dosya değişmez."
            more="Değiştirince tüm kayıtlar yeniden hesaplanır."
          >
            <Switch label="GPS gürültüsünü temizle" checked={clean} onChange={setClean} />
          </Row>
          <Row
            sub
            title="Uzun duraklamalardaki titremeyi tek noktaya indir"
            help="Dururken oluşan yumak kaybolur; mesafe ve hareket süresi de düzelir."
            more="Bir yerde 10 dakikadan uzun süre 120 m içinde kalındığında (ev, iş yeri) o aralık duraklamanın merkezindeki tek noktaya indirilir."
          >
            <Switch label="Uzun duraklamalardaki titremeyi tek noktaya indir" checked={stays} disabled={!clean} onChange={setStays} />
          </Row>
        </Group>
        <Group title="Eşikler">
          <Row title="Hazır ayar" help="Aşağıdaki iki değeri etkinliğe göre doldurur.">
            <select
              aria-label="Hazır ayar"
              value={preset}
              onChange={(e) => {
                const p = PRESETS.find((x) => x.id === e.target.value);
                if (p) {
                  setMovingKmh(p.movingKmh);
                  setEleM(p.eleM);
                }
              }}
            >
              <option value="">Özel</option>
              {PRESETS.map((p) => (
                <option key={p.id} value={p.id}>
                  {p.label}
                </option>
              ))}
            </select>
          </Row>
          <Row title="Duruyor sayılma hızı" help="Bu hızın altındaki anlar hareket süresine ve ortalama hıza katılmaz.">
            <NumberField label="Duruyor sayılma hızı (km/sa)" unit="km/sa" step={0.1} value={movingKmh} onChange={setMovingKmh} />
          </Row>
          <Row title="Yükseklik gürültü eşiği" help="Bundan küçük iniş çıkışlar tırmanışa/inişe sayılmaz. GPS yüksekliği için 3–5 m uygundur.">
            <NumberField label="Yükseklik gürültü eşiği (m)" unit="m" step={0.5} value={eleM} onChange={setEleM} />
          </Row>
          <Row
            title="Eşikleri her kaydın etkinlik türüne göre seç"
            help="Yürüyüş, koşu, bisiklet ve araç kayıtları kendi hazır eşikleriyle hesaplanır."
            more="Tür, kayıt panelinden değiştirilebilir. Türü bilinmeyen kayıtlarda yukarıdaki değerler kullanılır."
          >
            <Switch label="Eşikleri her kaydın etkinlik türüne göre seç" checked={perType} onChange={setPerType} />
          </Row>
        </Group>
        <Group title="Yakıt (araç kayıtları)">
          <Row title="Yakıt" help="Araç kayıtlarında tahmini yakıt, maliyet ve CO₂ salımı gösterilir.">
            <select aria-label="Yakıt" value={fuel.kind} onChange={(e) => setFuel({ ...fuel, kind: e.target.value as FuelKind })}>
              {FUEL_KINDS.map((k) => (
                <option key={k.id} value={k.id}>
                  {k.label}
                </option>
              ))}
            </select>
          </Row>
          <Row title="100 km'de tüketim">
            <NumberField label="100 km'de tüketim" unit={FUEL_KINDS.find((k) => k.id === fuel.kind)?.unit ?? "L"} step={0.1} value={fuel.per100} onChange={(per100) => setFuel({ ...fuel, per100 })} />
          </Row>
          <Row title="Birim fiyat">
            <NumberField label="Birim fiyat (₺)" unit="₺" step={0.1} value={fuel.price} onChange={(price) => setFuel({ ...fuel, price })} />
          </Row>
        </Group>
      </>
    ),
    map: () => (
      <>
        <Group title="Çevrimdışı harita">
          <TileCacheInfo />
        </Group>
        <Group
          title="Harita katmanları"
          note={
            <>
              Kendi karo (XYZ, ör. <code>https://…/{"{z}/{x}/{y}"}.png</code>) ya da WMS adresinizi ekleyin; katman altlığın
              üstünde, izlerin altında çizilir ve Katmanlar ▾ menüsünden açılıp kapatılır.
            </>
          }
        >
          <div className="set-block form">
            <CustomLayersEditor layers={layers} onChange={setLayers} />
          </div>
        </Group>
      </>
    ),
    places: () => (
      <Group title="Adlandırılmış yerler" note="Haritada bir duraklamaya ya da sık durulan yere tıklayıp “Bu yere ad ver…” ile eklenir. Gizli yerlerin çevresi (en az 300 m) paylaşılan dosya ve görüntülerden kırpılır.">
        {places.length === 0 && <Row title="Adlandırılmış yer yok." />}
        {places.map((x) => (
          <div className="set-place" key={x.id}>
            <input className="set-text" value={x.name} onChange={(e) => editPlace(x.id, { name: e.target.value })} aria-label="Yerin adı" title={`${x.lat.toFixed(5)}, ${x.lon.toFixed(5)}`} />
            <NumberField label="Yarıçap (m)" unit="m" min={10} max={5000} step={10} value={x.radiusM} onChange={(v) => editPlace(x.id, { radiusM: v || 0 })} />
            <label className="set-private">
              <Switch label={`${x.name} gizlilik bölgesi`} checked={!!x.private} onChange={(v) => editPlace(x.id, { private: v })} />
              Gizli
            </label>
            <button className="set-icon" onClick={() => setPlaces((list) => list.filter((y) => y.id !== x.id))} title="Yeri sil" aria-label={`${x.name} yerini sil`}>
              <IconTrash size={17} stroke={1.75} />
            </button>
          </div>
        ))}
      </Group>
    ),
  };

  const secret = places.filter((x) => x.private).length;
  return (
    <Modal
      title="Ayarlar"
      className="settings"
      onClose={onClose}
      heading={
        <div className="set-heading">
          {view && (
            <button className="set-back" onClick={() => go(null)}>
              <IconArrowLeft size={18} stroke={1.75} />
              Ayarlar
            </button>
          )}
          <h2 ref={heading} tabIndex={-1} data-autofocus>
            {view ? PAGES[view.page].title : "Ayarlar"}
          </h2>
        </div>
      }
      footer={
        <footer className={`set-save${changed ? " on" : ""}`}>
          <span role="status">{changed ? t(`${changed} değişiklik kaydedilmedi`) : ""}</span>
          <button className="btn" onClick={onClose}>
            Vazgeç
          </button>
          <button className="btn primary" onClick={save}>
            Kaydet
          </button>
        </footer>
      }
    >
      {view ? (
        pages[view.page]()
      ) : (
        <>
          <SettingsHome
            status={{ records: libraryCount, backupOn: !!backupFolder, backupDays, lastBackup: archive.lastBackup, problem }}
            plan={plan}
            phoneDay={phoneDay && fmtDate(Date.parse(`${phoneDay}T12:00:00Z`), "UTC")}
            syncLast={syncLast}
            lastCheck={archive.lastCheck}
            sums={{
              general: `${ui === "modern" ? "Modern" : t("Klasik")} · ${language === "tr" ? "Türkçe" : "English"}`,
              calc: clean ? "GPS gürültüsü temizleniyor" : "GPS temizliği kapalı",
              map: layers.length ? t(`${layers.length} ek katman`) : "Çevrimdışı harita ve katmanlar",
              places: places.length ? t(`${places.length} yer, ${secret} gizli`) : "Ev, iş ve gizli yerler",
            }}
            onPlan={setPlan}
            onOpen={go}
            backupButton={
              settings.backupFolder ? (
                backupButton
              ) : (
                <button className="btn" onClick={() => void onBackup().then(refreshInfo)} disabled={libraryCount === 0}>
                  Yedek al…
                </button>
              )
            }
            checkButton={checkButton}
          />
          {results}
        </>
      )}
    </Modal>
  );
}

/** Karo önbelleğinin boyutu ve temizleme düğmesi. */
function TileCacheInfo() {
  const [info, setInfo] = useState<{ bytes: number; count: number } | null>(null);
  const [names, setNames] = useState<number | null>(null);
  useEffect(() => {
    tileCacheInfo()
      .then(setInfo)
      .catch(() => setInfo(null));
    streetsInfo()
      .then((r) => setNames(r?.[0] ?? null))
      .catch(() => {});
  }, []);
  return (
    <Row
      title="Saklanan karolar"
      help={
        <>
          {info ? `${fmtNumber(info.count)} karo · ${fmtBytes(info.bytes)}` : "—"}
          {names ? ` · aramada ${fmtNumber(names)} sokak ve yer` : ""}
        </>
      }
      more="Haritada görülen yerler internet yokken de açılır (en çok 2 GB; eskiler kendiliğinden silinir). Bir bölgeyi önceden indirmek için: Katmanlar ▾ → Görünen alanı çevrimdışı için indir."
    >
      <button
        className="btn"
        disabled={!info?.count}
        onClick={() =>
          clearTileCache()
            .then(() => setInfo({ bytes: 0, count: 0 }))
            .catch(() => {})
        }
      >
        Önbelleği temizle
      </button>
    </Row>
  );
}
