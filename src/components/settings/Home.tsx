import type { ReactNode } from "react";
import {
  IconAdjustments,
  IconAlertTriangle,
  IconCalculator,
  IconChevronRight,
  IconCircleCheck,
  IconCircleMinus,
  IconCloud,
  IconDatabase,
  IconDeviceLaptop,
  IconDeviceMobile,
  IconMap2,
  IconMapPin,
  IconShieldCheck,
  type Icon,
} from "@tabler/icons-react";
import type { FolderPlan } from "../../folders";
import { fmtNumber } from "../../format";
import { t } from "../../i18n";
import { backupState, fmtAgo, folderLabel, warnings, type StatusInput } from "../../settingsStatus";
import { Switch } from "./parts";

export type Page = "general" | "sync" | "backup" | "calc" | "map" | "places";
export const PAGES: Record<Page, { title: string; icon: Icon }> = {
  general: { title: "Genel", icon: IconAdjustments },
  sync: { title: "Eşitleme", icon: IconCloud },
  backup: { title: "Yedek", icon: IconShieldCheck },
  calc: { title: "Hesaplama", icon: IconCalculator },
  map: { title: "Harita", icon: IconMap2 },
  places: { title: "Yerler", icon: IconMapPin },
};

type State = "ok" | "warn" | "off";
const STATE_ICON = { ok: IconCircleCheck, warn: IconAlertTriangle, off: IconCircleMinus };

function Tile({ icon: I, title, state, badge, children, action, onOpen }: { icon: Icon; title: string; state: State; badge: string; children: ReactNode; action: ReactNode; onOpen(): void }) {
  const S = STATE_ICON[state];
  return (
    <section className={`set-tile ${state}`} aria-label={title}>
      <div className="set-tile-head">
        <I size={21} stroke={1.75} />
        <span className={`set-state ${state}`}>
          <S size={15} stroke={2} />
          {badge}
        </span>
      </div>
      <h3>{title}</h3>
      <p>{children}</p>
      <div className="set-tile-foot">
        {action}
        <button type="button" className="set-link" onClick={onOpen} aria-label={t(`${t(title)} ayarları`)}>
          Ayarla
        </button>
      </div>
    </section>
  );
}

/** Ayarların açılış sayfası: ne çalışıyor, neler nereye gidiyor. */
export function SettingsHome({
  status,
  plan,
  phoneDay,
  syncLast,
  lastCheck,
  sums,
  onPlan,
  onOpen,
  backupButton,
  checkButton,
}: {
  status: StatusInput;
  plan: FolderPlan;
  /** Telefondan gelen son gün, gösterilecek biçimde. */
  phoneDay: string | null;
  syncLast: number | null;
  lastCheck: number | null | undefined;
  /** Bölümlerin şu anki değerleri. */
  sums: Record<"general" | "calc" | "map" | "places", string>;
  onPlan(p: FolderPlan): void;
  /** `group`: sayfada gösterilecek küme. */
  onOpen(page: Page, group?: string): void;
  backupButton: ReactNode;
  checkButton: ReactNode;
}) {
  const warn = warnings(status);
  const backup = backupState(status);
  const ago = status.lastBackup != null ? fmtAgo(status.lastBackup) : null;
  const synced = syncLast != null ? fmtAgo(syncLast) : null;
  const HeroIcon = warn.length ? IconAlertTriangle : IconCircleCheck;
  const node = (id: string, I: Icon, title: string, sub: string, on: boolean, open: () => void, raw = false) => (
    <button type="button" className={`set-node ${id}${on ? " on" : ""}`} onClick={open}>
      <I size={22} stroke={1.75} />
      <span>
        <b>{title}</b>
        <small data-no-i18n={raw || undefined}>{sub}</small>
      </span>
    </button>
  );
  return (
    <>
      <div className={`set-hero ${warn.length ? "warn" : "ok"}`} data-testid="settings-hero">
        <HeroIcon size={28} stroke={1.75} />
        <div>
          <h3>{warn.length ? "Bakmanız gereken bir şey var" : "Her şey yolunda"}</h3>
          {warn.length ? warn.map((w) => <p key={w}>{w}</p>) : <p>{status.records ? (backup === "ok" ? "Kayıtlarınızın güncel yedeği var." : "Yedek durumu okunamadı.") : "Henüz kayıt yok."}</p>}
        </div>
      </div>

      <div className="set-map" role="group" aria-label="Cihaz şeması" data-testid="device-map">
        {node("phone", IconDeviceMobile, "iPhone", plan.phone ? "Açık" : "Kapalı", plan.phone, () => onOpen("sync", "main-folder"))}
        <i className={`set-wire a${plan.phone ? " on" : ""}`} />
        {plan.main
          ? node("folder", IconCloud, "GPXer klasörü", folderLabel(plan.main).name, true, () => onOpen("sync", "main-folder"), true)
          : node("folder", IconCloud, "GPXer klasörü", "Seçilmedi", false, () => onOpen("sync", "main-folder"))}
        <i className={`set-wire b${plan.computers ? " on" : ""}`} />
        {node("others", IconDeviceLaptop, "Diğer bilgisayarlar", plan.computers ? "Açık" : "Kapalı", plan.computers, () => onOpen("sync", "main-folder"))}
        <i className={`set-wire c${plan.phone || plan.computers ? " on" : ""}`} />
        {node("here", IconDatabase, "Bu bilgisayar", `${fmtNumber(status.records)} kayıt`, true, () => onOpen("backup", "archive"))}
        <i className={`set-wire d${status.backupOn ? " on" : ""}`} />
        {node("disk", IconShieldCheck, "Yedek klasörü", status.backupOn ? "Açık" : "Kapalı", status.backupOn, () => onOpen("backup", "auto-backup"))}
      </div>

      <div className="set-tiles">
        <Tile
          icon={IconDeviceMobile}
          title="iPhone"
          state={plan.phone ? "ok" : "off"}
          badge={plan.phone ? "Açık" : "Kapalı"}
          onOpen={() => onOpen("sync", "main-folder")}
          action={<Switch label="iPhone ile eşitle" checked={plan.phone} disabled={!plan.main} onChange={(phone) => onPlan({ ...plan, phone })} />}
        >
          {!plan.main ? "Önce GPXer klasörünü seçin." : !plan.phone ? "Telefondaki günler gelmiyor." : phoneDay ? `Gelen son gün: ${phoneDay}` : "Telefondan henüz gün gelmedi."}
        </Tile>
        <Tile
          icon={IconDeviceLaptop}
          title="Telefon ve diğer bilgisayarlar"
          state={plan.computers ? "ok" : "off"}
          badge={plan.computers ? "Açık" : "Kapalı"}
          onOpen={() => onOpen("sync", "main-folder")}
          action={<Switch label="İzlerimi telefonda ve diğer bilgisayarlarda göster" checked={plan.computers} disabled={!plan.main} onChange={(computers) => onPlan({ ...plan, computers })} />}
        >
          {!plan.computers ? "İzler yalnızca bu bilgisayarda." : synced ? t(`Son eşitleme: ${synced}`) : "Henüz eşitlenmedi."}
        </Tile>
        <Tile
          icon={IconShieldCheck}
          title="Yedek"
          state={backup === "ok" ? "ok" : status.records && backup !== "unknown" ? "warn" : "off"}
          badge={{ ok: "Güncel", late: status.lastBackup == null ? "Bekliyor" : "Gecikti", none: "Yok", unknown: "Bilinmiyor" }[backup]}
          onOpen={() => onOpen("backup", "auto-backup")}
          action={backupButton}
        >
          {ago ? t(`Son yedek: ${ago}`) : backup === "unknown" ? "Yedek durumu okunamadı." : "Hiç yedek alınmadı."}
        </Tile>
        <Tile
          icon={IconDatabase}
          title="Arşiv"
          state={status.problem ? "warn" : lastCheck != null ? "ok" : "off"}
          badge={status.problem ? "Sorun var" : lastCheck != null ? "Denetlendi" : "Denetlenmedi"}
          onOpen={() => onOpen("backup", "archive")}
          action={checkButton}
        >
          {lastCheck != null ? t(`Son denetim: ${fmtAgo(lastCheck)}`) : "Dosyaların sağlamlığına bakılır."}
        </Tile>
      </div>

      <nav className="set-links" aria-label="Diğer ayarlar">
        {(["general", "calc", "map", "places"] as const).map((k) => {
          const I = PAGES[k].icon;
          return (
            <button type="button" key={k} onClick={() => onOpen(k)}>
              <I size={20} stroke={1.75} />
              <span>
                <b>{PAGES[k].title}</b>
                <small>{sums[k]}</small>
              </span>
              <IconChevronRight size={18} stroke={1.75} />
            </button>
          );
        })}
      </nav>
    </>
  );
}
