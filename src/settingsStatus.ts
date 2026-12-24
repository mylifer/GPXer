import { fmtNumber } from "./format";
import { t } from "./i18n";

const DAY = 86_400_000;
/** Otomatik yedek kapalıyken elle alınan yedek bu kadar gün yeterli sayılır. */
const MANUAL_DAYS = 30;
const PHONE_DAY = /^GPXer-(\d{4}-\d{2}-\d{2})(?!\d)/;

/** "3 gün önce" (gelecekteki zaman "az önce" sayılır). */
export function fmtAgo(at: number, now = Date.now()): string {
  const min = Math.floor((now - at) / 60_000);
  if (min < 1) return t("az önce");
  if (min < 60) return t(`${min} dakika önce`);
  if (min < 24 * 60) return t(`${Math.floor(min / 60)} saat önce`);
  return t(`${fmtNumber(Math.floor(min / 60 / 24))} gün önce`);
}

/** Telefondan gelen en son gün ("2026-12-23"). */
export function lastPhoneDay(fileNames: Iterable<string>): string | null {
  let last: string | null = null;
  for (const f of fileNames) {
    const d = PHONE_DAY.exec(f)?.[1];
    if (d && (last == null || d > last)) last = d;
  }
  return last;
}

export interface StatusInput {
  records: number;
  /** Otomatik yedek klasörü seçili. */
  backupOn: boolean;
  backupDays: number;
  /** `undefined`: henüz okunmadı. */
  lastBackup: number | null | undefined;
  /** Bu oturumda bulunan arşiv ya da yedek sorunu. */
  problem: string | null;
}

export type BackupState = "ok" | "late" | "none" | "unknown";

/** Bilgisayar her gün açılmaz: yedek iki aralık gecikince uyarılır. */
export function backupState(s: StatusInput, now = Date.now()): BackupState {
  if (s.lastBackup === undefined) return "unknown";
  if (s.lastBackup === null) return s.backupOn ? "late" : "none";
  const limit = s.backupOn ? s.backupDays * 2 + 1 : MANUAL_DAYS;
  return now - s.lastBackup <= limit * DAY ? "ok" : s.backupOn ? "late" : "none";
}

/** Panonun başındaki uyarılar (yoksa her şey yolunda). */
export function warnings(s: StatusInput, now = Date.now()): string[] {
  if (!s.records) return [];
  const b = backupState(s, now);
  return [
    s.problem,
    b === "none" && "Kayıtlarınızın güncel yedeği yok. Bilgisayar bozulursa kaybolurlar.",
    b === "late" && (s.lastBackup == null ? "Otomatik yedek açık ama henüz yedek alınmadı." : "Otomatik yedek gecikti. Yedek diski takılı mı?"),
  ].filter((x): x is string => !!x);
}

/** Ekranda gösterilecek klasör yolu: üst klasörler ve kendi adı. */
export function folderLabel(path: string): { parent: string; name: string } {
  const p = path.replace(/^.*[\\/]Mobile Documents[\\/]com~apple~CloudDocs(?=[\\/]|$)/, "iCloud Drive");
  const i = Math.max(p.lastIndexOf("/", p.length - 2), p.lastIndexOf("\\", p.length - 2)) + 1;
  return { parent: p.slice(0, i), name: p.slice(i) };
}
