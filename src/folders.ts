import type { Settings } from "./api";

/** Ayarlar ekranındaki tek "GPXer klasörü" ve kullanım biçimi. */
export interface FolderPlan {
  /** Telefonun ve öbür bilgisayarların ortak klasörü. */
  main: string | null;
  /** Telefonun yazdıkları alınır (klasör izlenir). */
  phone: boolean;
  /** Öbür bilgisayarlarla eşitlenir. */
  computers: boolean;
  /** Başka kaynakların izlenen klasörleri. */
  extra: string[];
}

type FolderSettings = Pick<Settings, "mainFolder" | "watchedFolders" | "syncFolder">;

/** Kayıtlı ayarlardan. Eski sürümde seçilmiş eşitleme klasörü GPXer klasörü
 * sayılır; başka izlenen klasörler olduğu gibi kalır. */
export function planOf(s: FolderSettings): FolderPlan {
  const main = s.syncFolder ?? s.mainFolder ?? null;
  return {
    main,
    phone: main != null && s.watchedFolders.includes(main),
    computers: !!s.syncFolder,
    extra: s.watchedFolders.filter((f) => f !== main),
  };
}

export function settingsOf(p: FolderPlan): Required<FolderSettings> {
  return {
    mainFolder: p.main,
    watchedFolders: p.main != null && p.phone ? [p.main, ...p.extra] : p.extra,
    syncFolder: p.computers ? p.main : null,
  };
}

/** GPXer klasörünü seçer. İlk seçimde telefon açılır; bilgisayarlarla eşitleme
 * kütüphaneyi buluta yazdığı için ayrıca açılır. */
export function chooseMain(p: FolderPlan, folder: string): FolderPlan {
  return { ...p, main: folder, phone: p.main == null || p.phone || p.extra.includes(folder), extra: p.extra.filter((f) => f !== folder) };
}
