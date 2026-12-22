import { useCallback, useMemo, useRef, useState } from "react";
import type { SetDialog } from "./dialog";
import { ask, open } from "@tauri-apps/plugin-dialog";
import { t } from "../i18n";
import { addTag, attachFiles, attachmentName, getMeta, openAttachment, removeAttachment, setMeta as saveMeta, type FileMeta } from "../api";
import { fmtNumber } from "../format";
import type { FileEntry } from "../types";

export const EMPTY_META: FileMeta = { tags: [], note: "", activity: null };

/** Arka uçta kayıt bilgileri başka yoldan değişti (içe aktarma, silme, geri
 * alma): arayüz bilgileri yeniden okur. Yoksa eski bilgi bir sonraki
 * düzenlemede yeni kaydın üzerine yazılabilirdi. */
export const META_CHANGED = "gpxer-meta-changed";
export const metaChanged = () => window.dispatchEvent(new Event(META_CHANGED));

/** Kayıtların tür/etiket/notları. */
export function useMeta({
  fail,
  say,
  patchFiles,
  multi,
  setDialog,
}: {
  fail(message: string, path?: string): void;
  say(msg: string): void;
  patchFiles(fn: (list: FileEntry[]) => FileEntry[]): void;
  multi: Set<string>;
  setDialog: SetDialog;
}) {
  const [meta, setMetaState] = useState<Record<string, FileMeta>>({});

  const allTags = useMemo(
    () => [...new Set(Object.values(meta).flatMap((m) => m.tags))].sort((a, b) => a.localeCompare(b, "tr-TR")),
    [meta],
  );

  const allPeople = useMemo(
    () => [...new Set(Object.values(meta).flatMap((m) => m.people ?? []))].sort((a, b) => a.localeCompare(b, "tr-TR")),
    [meta],
  );

  /** Yazılmakta olan bilgiler: bu sırada gelen yenileme onları eski haliyle ezmesin. */
  const inflight = useRef(new Map<string, FileMeta>());

  /** Bilgileri arka uçtan yeniden okur (yazılmakta olanlar korunur). */
  const refreshMeta = useCallback(
    () =>
      getMeta()
        .then((all) => setMetaState({ ...(all ?? {}), ...Object.fromEntries(inflight.current) }))
        .catch(() => {}),
    [],
  );

  /** Kaydın tür/etiket/notunu kaydeder; tür değişince özeti günceller. */
  const updateMeta = useCallback(
    async (path: string, m: FileMeta) => {
      setMetaState((prev) => ({ ...prev, [path]: m }));
      inflight.current.set(path, m);
      try {
        const res = await saveMeta(path, m);
        if (res?.status === "ok") {
          patchFiles((prev) => prev.map((f) => (f.summary.path === path ? { ...f, summary: res.file } : f)));
        } else if (res?.status === "error") fail(res.message, path);
      } catch (e) {
        fail(String(e), path);
      } finally {
        if (inflight.current.get(path) === m) inflight.current.delete(path);
      }
    },
    [fail, patchFiles],
  );

  /** Kayda belge iliştir (dosya seçme penceresiyle). */
  const attach = useCallback(
    async (path: string) => {
      const res = await open({ multiple: true });
      const files = res == null ? [] : Array.isArray(res) ? res : [res];
      if (!files.length) return;
      try {
        const m = await attachFiles(path, files);
        setMetaState((prev) => ({ ...prev, [path]: m }));
        say(`${fmtNumber(files.length)} belge iliştirildi.`);
      } catch (e) {
        // Bir kısmı iliştirilmiş olabilir: bilgiler yeniden okunur.
        metaChanged();
        fail(String(e), path);
      }
    },
    [say, fail],
  );
  const detach = useCallback(
    async (path: string, name: string) => {
      const ok = await ask(t(`“${attachmentName(name)}” belgesi kayıttan kaldırılsın mı? Bu işlem geri alınamaz.`), {
        title: t("Belgeyi kaldır"),
        kind: "warning",
        okLabel: t("Kaldır"),
        cancelLabel: t("Vazgeç"),
      });
      if (!ok) return;
      try {
        const m = await removeAttachment(path, name);
        setMetaState((prev) => ({ ...prev, [path]: m }));
      } catch (e) {
        fail(String(e), path);
      }
    },
    [fail],
  );

  const openDoc = useCallback((name: string) => openAttachment(name).catch((e) => fail(String(e))), [fail]);

  const tagMany = useCallback(
    async (tag: string) => {
      setDialog(null);
      const paths = [...multi];
      // Tek istek, tek yeniden çizim (kayıt başına kaydetmek binlerce kayıtta
      // onlarca saniye sürüyordu).
      try {
        const changed = await addTag(paths, tag);
        setMetaState((prev) => ({ ...prev, ...changed }));
        say(`${fmtNumber(paths.length)} kayda “${tag}” etiketi eklendi.`);
      } catch (e) {
        fail(String(e));
      }
    },
    [multi, say, fail],
  );

  return { meta, setMetaState, allTags, allPeople, updateMeta, tagMany, attach, detach, openDoc, refreshMeta };
}
