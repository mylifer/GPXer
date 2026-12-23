import { useCallback, useEffect, useRef, useState } from "react";
import { getTagRules, updateTagRules } from "../api";
import { applyDiff, sanitizeRules, type RuleDiff, type TagRule } from "../tagRules";

/** Etiket kuralları: arka uçta saklanır ve eşitlenir. `old`: 0.9.46 ve
 * öncesinin tercihlerde tuttuğu kurallar; bir kez taşınır (`moved`). */
export function useRuleList(old: TagRule[], moved: () => void, fail: (m: string) => void) {
  const [rules, setRules] = useState<TagRule[]>(old);
  /** Yalnızca son isteğin yanıtı listeye yazılır. */
  const seq = useRef(0);
  const show = useCallback(async (req: Promise<unknown>) => {
    const n = ++seq.current;
    const list = sanitizeRules(await req);
    if (list && n === seq.current) setRules(list);
  }, []);
  const refresh = useCallback(() => void show(getTagRules()).catch(() => {}), [show]);

  const start = useRef({ old, moved });
  useEffect(() => {
    const { old, moved } = start.current;
    if (!old.length) return refresh();
    start.current.old = [];
    // Eski kurallarda oluşturulma zamanı yok: sıraları korunur.
    show(updateTagRules(old.map((r, i) => ({ ...r, created: r.created || i + 1 })), []))
      .then(moved)
      .catch((e) => fail(String(e)));
  }, [refresh, show, fail]);

  const save = useCallback(
    (d: RuleDiff) => {
      const now = Date.now();
      setRules((list) => applyDiff(list, { ...d, upsert: d.upsert.map((r) => ({ ...r, updated: now })) }));
      show(updateTagRules(d.upsert, d.remove)).catch((e) => fail(String(e)));
    },
    [show, fail],
  );
  return { rules, save, refresh };
}
