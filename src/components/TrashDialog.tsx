import { useCallback, useEffect, useState } from "react";
import { ask } from "@tauri-apps/plugin-dialog";
import { listTrash, purgeTrashFiles, type TrashItem, type TrashRecord } from "../api";
import { fmtDate, fmtDateTime, fmtDistance, fmtNumber } from "../format";
import { t } from "../i18n";
import { baseName } from "../lib/paths";
import { Modal } from "./Modal";

interface Props {
  /** Geri getirir; getirilen sayısını döndürür. */
  onRestore(items: TrashItem[]): Promise<number>;
  fail(message: string): void;
  say(message: string): void;
  onClose(): void;
}

/** Çöp kutusu: silinen (eşitlemede öbür cihazda silinenler dahil) kayıtlar 30
 * gün tutulur; buradan geri getirilir ya da kalıcı olarak silinir. */
export function TrashDialog({ onRestore, fail, say, onClose }: Props) {
  const [items, setItems] = useState<TrashRecord[] | null>(null);
  const [picked, setPicked] = useState<Set<string>>(new Set());
  const [busy, setBusy] = useState(false);

  const reload = useCallback(async () => {
    try {
      const list = await listTrash();
      setItems(list);
      setPicked((p) => new Set([...p].filter((x) => list.some((i) => i.trashed === x))));
    } catch (e) {
      fail(String(e));
      setItems([]);
    }
  }, [fail]);
  useEffect(() => {
    void reload();
  }, [reload]);

  const chosen = (items ?? []).filter((i) => picked.has(i.trashed));
  const toggle = (p: string) =>
    setPicked((s) => {
      const n = new Set(s);
      if (n.has(p)) n.delete(p);
      else n.add(p);
      return n;
    });
  const allPicked = !!items?.length && chosen.length === items.length;

  const restore = async () => {
    setBusy(true);
    try {
      await onRestore(chosen.map(({ original, trashed }) => ({ original, trashed })));
      await reload();
    } finally {
      setBusy(false);
    }
  };
  const purge = async () => {
    const ok = await ask(t(`${chosen.length} kayıt kalıcı olarak silinsin mi? Bu işlem geri alınamaz.`), {
      title: t("Kalıcı olarak sil"),
      kind: "warning",
      okLabel: t("Sil"),
      cancelLabel: t("Vazgeç"),
    });
    if (!ok) return;
    setBusy(true);
    try {
      const n = await purgeTrashFiles(chosen.map((i) => i.trashed));
      say(`${fmtNumber(n)} kayıt kalıcı olarak silindi.`);
      await reload();
    } catch (e) {
      fail(String(e));
    } finally {
      setBusy(false);
    }
  };

  return (
    <Modal title="Çöp kutusu" onClose={onClose} wide>
      <p className="muted small-note">
        Silinen kayıtlar, eşitlemede başka bir cihazda silinenler de dahil, 30 gün burada tutulur. Geri getirilen kayıt
        bilgileriyle (etiket, not, ekler) listeye döner ve eşitlemede öbür cihazlara da geri gönderilir.
      </p>
      {items === null ? (
        <p className="muted">Yükleniyor…</p>
      ) : items.length === 0 ? (
        <p className="muted">Çöp kutusu boş.</p>
      ) : (
        <table className="dup-table trash-table">
          <thead>
            <tr>
              <th>
                <input
                  type="checkbox"
                  checked={allPicked}
                  onChange={() => setPicked(allPicked ? new Set() : new Set(items.map((i) => i.trashed)))}
                  aria-label="Tümünü seç"
                />
              </th>
              <th>Kayıt</th>
              <th>Tarih</th>
              <th>Mesafe</th>
              <th>Silindiği an</th>
            </tr>
          </thead>
          <tbody>
            {items.map((i) => (
              <tr key={i.trashed}>
                <td>
                  <input
                    type="checkbox"
                    checked={picked.has(i.trashed)}
                    onChange={() => toggle(i.trashed)}
                    aria-label={`${i.name || baseName(i.original)} seçilsin`}
                  />
                </td>
                <td>
                  <span data-no-i18n>{i.name || baseName(i.original)}</span>
                  <div className="muted small" data-no-i18n>
                    {baseName(i.original)}
                  </div>
                </td>
                <td>{i.start != null ? fmtDate(i.start) : "Tarihsiz"}</td>
                <td>{i.distanceM != null ? fmtDistance(i.distanceM) : "—"}</td>
                <td>{fmtDateTime(i.deletedAt)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
      <div className="modal-actions">
        <button className="btn" disabled={busy || !chosen.length} onClick={() => void restore()}>
          Geri getir{chosen.length ? ` (${fmtNumber(chosen.length)})` : ""}
        </button>
        <button className="btn danger" disabled={busy || !chosen.length} onClick={() => void purge()}>
          Kalıcı olarak sil
        </button>
        <button className="btn" onClick={onClose}>
          Kapat
        </button>
      </div>
    </Modal>
  );
}
