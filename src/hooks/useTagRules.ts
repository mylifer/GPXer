/** Etiket kurallarının uygulanması: açılıştan sonra kütüphaneye eklenen
 * kayıtlara kendiliğinden, bütün kayıtlara istek üzerine. */
import { useCallback, useEffect, useRef, type Dispatch, type SetStateAction } from "react";
import { addTag, type FileMeta, type NamedPlace } from "../api";
import type { FileEntry } from "../types";
import { fmtNumber } from "../format";
import { tagsToAdd, type TagRule } from "../tagRules";

export function useTagRules({
  files,
  rules,
  places,
  meta,
  setMetaState,
  loading,
  say,
  fail,
}: {
  files: FileEntry[];
  rules: TagRule[];
  places: NamedPlace[];
  meta: Record<string, FileMeta>;
  setMetaState: Dispatch<SetStateAction<Record<string, FileMeta>>>;
  loading: boolean;
  say(msg: string): void;
  fail(msg: string): void;
}) {
  const metaRef = useRef(meta);
  metaRef.current = meta;
  const apply = useCallback(
    async (list: FileEntry[], use: TagRule[]) => {
      const add = tagsToAdd(
        use,
        list.map((f) => f.summary),
        places,
        (p) => metaRef.current[p]?.tags ?? [],
      );
      let n = 0;
      for (const [tag, paths] of add) {
        try {
          const changed = await addTag(paths, tag);
          setMetaState((prev) => ({ ...prev, ...changed }));
          n += Object.keys(changed).length;
        } catch (e) {
          fail(String(e));
        }
      }
      return { tags: add.size, records: n };
    },
    [places, setMetaState, fail],
  );

  // Kütüphanede açılışta duran kayıtlar (`markKnown`) "görülmüş" sayılır;
  // ötekilere, uygulama kapalıyken izlenen klasöre düşenler dahil, kurallar
  // uygulanır. Liste bilinmeden (null) hiçbir kayıt yeni sayılmaz.
  const seen = useRef<Set<string> | null>(null);
  /** Bu oturumda burada eklenen kayıtlar ve eklenme zamanı. */
  const recent = useRef(new Map<string, number>());

  // Kayıt eklendiğinde öbür cihazda zaten var olan ama buraya sonradan gelen
  // (ya da geç yüklenen) kural, o kayda da uygulanır.
  const known = useRef(new Map<string, number>());
  useEffect(() => {
    const news = rules.filter((r) => known.current.get(r.id) !== r.updated);
    known.current = new Map(rules.map((r) => [r.id, r.updated]));
    for (const r of news) {
      const list = files.filter((f) => (recent.current.get(f.summary.path) ?? 0) > r.updated);
      if (list.length) void apply(list, [r]);
    }
  }, [rules, files, apply]);

  useEffect(() => {
    if (!seen.current) return;
    // Telefonun süren günü yarımdır: kurallar gün bitince, bütününe uygulanır.
    for (const f of files) if (f.summary.open) seen.current.delete(f.summary.path);
    if (loading) return;
    const fresh = files.filter((f) => !f.summary.open && !seen.current!.has(f.summary.path));
    if (fresh.length === 0) return;
    for (const f of fresh) {
      seen.current.add(f.summary.path);
      recent.current.set(f.summary.path, Date.now());
    }
    if (rules.length === 0) return;
    void apply(fresh, rules).then(({ records }) => {
      if (records > 0) say(`Etiket kuralları ${fmtNumber(records)} yeni kayda uygulandı.`);
    });
  }, [files, loading, rules, apply, say]);

  /** Kuralları bütün kayıtlara uygular. */
  const applyAll = useCallback(
    async (use: TagRule[]) => {
      const { records } = await apply(files, use);
      say(records > 0 ? `Etiket kuralları ${fmtNumber(records)} kayda uygulandı.` : "Kurallara uyan, etiketi eksik kayıt yok.");
    },
    [apply, files, say],
  );
  /** Bu kayıtlar yeni değil: açılıştaki kütüphane, öbür cihazdan ya da
   * yedekten gelenler. Kurallar eklendikleri yerde uygulandı; elle
   * kaldırılan etiket geri gelmesin. */
  const markKnown = useCallback((paths: string[]) => {
    seen.current ??= new Set();
    for (const p of paths) seen.current.add(p);
  }, []);
  return { applyAll, markKnown };
}
