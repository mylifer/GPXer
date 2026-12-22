/** Etiket kurallarının uygulanması: açılıştan sonra kütüphaneye eklenen
 * kayıtlara kendiliğinden, bütün kayıtlara istek üzerine. */
import { useCallback, useEffect, useRef, type Dispatch, type MutableRefObject, type SetStateAction } from "react";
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
  initialLoad,
  loading,
  say,
  fail,
}: {
  files: FileEntry[];
  rules: TagRule[];
  places: NamedPlace[];
  meta: Record<string, FileMeta>;
  setMetaState: Dispatch<SetStateAction<Record<string, FileMeta>>>;
  initialLoad: MutableRefObject<boolean>;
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
          n += paths.length;
        } catch (e) {
          fail(String(e));
        }
      }
      return { tags: add.size, records: n };
    },
    [places, setMetaState, fail],
  );

  // Açılıştaki kayıtlar "görülmüş" sayılır; sonra gelenlere kurallar uygulanır.
  const seen = useRef<Set<string> | null>(null);
  useEffect(() => {
    if (initialLoad.current || loading) return;
    if (!seen.current) {
      seen.current = new Set(files.map((f) => f.summary.path));
      return;
    }
    const fresh = files.filter((f) => !seen.current!.has(f.summary.path));
    if (fresh.length === 0) return;
    for (const f of fresh) seen.current.add(f.summary.path);
    if (rules.length === 0) return;
    void apply(fresh, rules).then(({ records }) => {
      if (records > 0) say(`Etiket kuralları ${fmtNumber(records)} yeni kayda uygulandı.`);
    });
  }, [files, loading, rules, apply, say, initialLoad]);

  /** Kuralları bütün kayıtlara uygular. */
  const applyAll = useCallback(
    async (use: TagRule[]) => {
      const { records } = await apply(files, use);
      say(records > 0 ? `Etiket kuralları ${fmtNumber(records)} kayda uygulandı.` : "Kurallara uyan, etiketi eksik kayıt yok.");
    },
    [apply, files, say],
  );
  return { applyAll };
}
