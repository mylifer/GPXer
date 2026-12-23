import { useCallback, useEffect, useRef } from "react";
import { ask } from "@tauri-apps/plugin-dialog";
import { getBookmarks, getPlaces, syncNow, type Bookmark, type LoadResult, type NamedPlace } from "../api";
import { fmtNumber } from "../format";
import { t } from "../i18n";
import type { FileEntry } from "../types";

/** Arka uç: kayıtların çoğu burada yok; silinmeleri onay ister (`TOPLU_SILME:sayı`). */
const MASS_DELETE = "TOPLU_SILME:";

/** Cihazlar arası eşitleme: klasör seçiliyse kendiliğinden, istenince elle. */
export function useSync({
  syncFolder,
  addResults,
  replaceSummary,
  onReplaced,
  forgetPaths,
  refreshMeta,
  setPlacesState,
  setMarks,
  refreshJournal,
  refreshRules,
  say,
  fail,
}: {
  syncFolder: string | null;
  addResults(results: LoadResult[]): FileEntry[];
  replaceSummary(r: LoadResult): void;
  /** Bu kayıtların dosyası öbür cihazdan gelenle değişti. */
  onReplaced(paths: string[]): void;
  forgetPaths(paths: string[]): void;
  refreshMeta(): Promise<void>;
  setPlacesState(p: NamedPlace[]): void;
  setMarks(b: Bookmark[]): void;
  refreshJournal(): void;
  refreshRules(): void;
  say(msg: string): void;
  fail(message: string): void;
}) {
  const syncing = useRef(false);
  /** Toplu silme uyarısı kendiliğinden eşitlemede bir kez gösterilir. */
  const warned = useRef(false);
  /** Eşitler ve sonucu ekrana uygular. `manual`: değişiklik yoksa da bildirilir. */
  const runSync = useCallback(
    async (manual: boolean) => {
      if (syncing.current) return;
      syncing.current = true;
      try {
        const r = await syncNow().catch(async (e) => {
          const msg = String(e);
          if (!msg.startsWith(MASS_DELETE)) throw e;
          const n = fmtNumber(Number(msg.slice(MASS_DELETE.length)));
          if (!manual) {
            if (!warned.current) fail(`Eşitleme durdu: ${n} kayıt kütüphane klasöründe bulunamadı. Bilerek sildiyseniz Ayarlar'dan “Şimdi eşitle” ile onaylayın.`);
            warned.current = true;
            return null;
          }
          const ok = await ask(
            t(`Daha önce eşitlenen ${n} kayıt bu cihazda bulunamadı. Onaylarsanız öbür cihazlardan da silinir (oralarda çöp kutusuna gider). Klasör yanlışlıkla boşaldıysa vazgeçin.`),
            { title: t("Eşitleme"), kind: "warning", okLabel: t("Öbür cihazlardan da sil"), cancelLabel: t("Vazgeç") },
          );
          return ok ? syncNow(true) : null;
        });
        if (!r) return;
        addResults(r.added);
        for (const u of r.updated) replaceSummary(u);
        onReplaced(r.updated.flatMap((u) => (u.status === "ok" ? [u.file.path] : [])));
        forgetPaths(r.removed);
        if (r.metaChanged) await refreshMeta();
        if (r.placesChanged)
          await getPlaces()
            .then((p) => Array.isArray(p) && setPlacesState(p))
            .catch(() => {});
        // Kurallar yerlere dayanır: yerlerden sonra.
        if (r.rulesChanged) refreshRules();
        if (r.journalChanged) refreshJournal();
        if (r.bookmarksChanged)
          getBookmarks()
            .then((b) => Array.isArray(b) && setMarks(b))
            .catch(() => {});
        const parts = [
          r.pulled && `${fmtNumber(r.pulled)} kayıt alındı`,
          r.pushed && `${fmtNumber(r.pushed)} kayıt gönderildi`,
          r.attachmentsCopied && `${fmtNumber(r.attachmentsCopied)} belge eşitlendi`,
          r.removedLocal && `${fmtNumber(r.removedLocal)} kayıt öbür cihazda silindiği için çöp kutusuna taşındı`,
          r.removedRemote && `${fmtNumber(r.removedRemote)} silme öbür cihazlara bildirildi`,
          (r.metaChanged || r.placesChanged || r.bookmarksChanged || r.journalChanged || r.rulesChanged) &&
            "etiket, not, yer, yer imi, günlük ya da etiket kuralları güncellendi",
          r.waiting && `${fmtNumber(r.waiting)} dosya bulut klasörüne henüz inmedi (sonraki eşitlemede)`,
        ]
          .filter((x): x is string => !!x)
          .map(t);
        if (r.conflicts.length)
          fail(
            `Eşitleme: ${r.conflicts.length} kayıt iki cihazda aynı adla farklı içerikte; dokunulmadı (${r.conflicts.slice(0, 3).join(", ")}${r.conflicts.length > 3 ? "…" : ""}).`,
          );
        const mine = r.keptMine ?? [];
        if (mine.length)
          say(
            `Eşitleme: ${mine.length} kayıt iki cihazda da düzenlenmişti; bu cihazdaki hali geçerli oldu (${mine.slice(0, 3).join(", ")}${mine.length > 3 ? "…" : ""}).`,
          );
        else if (parts.length) say(`${t("Eşitleme:")} ${parts.join("; ")}.`);
        else if (manual) say("Eşitleme: her şey güncel.");
      } catch (e) {
        if (manual) fail(String(e));
        else console.warn("Eşitleme yapılamadı:", e);
      } finally {
        syncing.current = false;
      }
    },
    [addResults, replaceSummary, onReplaced, forgetPaths, refreshMeta, setPlacesState, setMarks, refreshJournal, refreshRules, say, fail],
  );
  // Klasör seçiliyse açılıştan biraz sonra ve 15 dakikada bir kendiliğinden.
  const runSyncRef = useRef(runSync);
  runSyncRef.current = runSync;
  useEffect(() => {
    if (!syncFolder) return;
    const first = setTimeout(() => runSyncRef.current(false), 8000);
    const every = setInterval(() => runSyncRef.current(false), 15 * 60_000);
    return () => {
      clearTimeout(first);
      clearInterval(every);
    };
  }, [syncFolder]);
  return runSync;
}
