import { useEffect, useMemo, useRef, useState } from "react";
import type { FileMeta, NamedPlace } from "../api";
import type { FileEntry } from "../types";
import { ACTIVITIES } from "../types";
import { fmtNumber } from "../format";
import { applyDiff, diffRules, fold, isBlankRule, isEmptyRule, newRule, ruleMatches, type RuleDiff, type TagRule } from "../tagRules";
import { KmInput } from "./KmInput";
import { Modal } from "./Modal";

const DAYS = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"];

interface Props {
  rules: TagRule[];
  onSave(d: RuleDiff): void;
  files: FileEntry[];
  places: NamedPlace[];
  meta: Record<string, FileMeta>;
  allTags: string[];
  onApply(rules: TagRule[]): Promise<void>;
  onClose(): void;
}

/** Otomatik etiket kuralları: koşullara uyan kayıtlara etiket eklenir. Yeni
 * gelen kayıtlara kendiliğinden, eskilere "Uygula" ile. */
export function TagRulesDialog({ rules: saved, onSave: save, files, places, meta, allTags, onApply, onClose }: Props) {
  const [busy, setBusy] = useState(false);
  // Yazılmakta olan kural saklanmaz: bu sırada gelen kayda yarım etiket
  // ("işe gi") eklenmesin. Kutudan çıkınca ya da pencere kapanınca saklanır.
  const [rules, onChange] = useState(saved);
  const draft = useRef({ rules, saved, save });
  draft.current = { rules, saved: draft.current.saved, save };
  const [commit] = useState(() => () => {
    const d = draft.current;
    const now = d.rules.filter((r) => !isBlankRule(r));
    const diff = diffRules(d.saved, now);
    if (!diff.upsert.length && !diff.remove.length) return;
    d.saved = now;
    d.save(diff);
  });
  useEffect(() => commit, [commit]);
  // Pencere açıkken eşitlemeyle gelen kurallar listeye girer; burada
  // yazılmakta olan değişiklik korunur.
  useEffect(() => {
    const d = draft.current;
    const before = d.saved;
    d.saved = saved;
    // Sıradaki tuş vuruşları da korunsun diye en güncel değer üzerinden.
    onChange((cur) => applyDiff(saved, diffRules(before, cur)));
  }, [saved]);
  const set = (id: string, patch: Partial<TagRule>) => onChange((cur) => cur.map((r) => (r.id === id ? { ...r, ...patch } : r)));
  const counts = useMemo(
    () =>
      new Map(
        rules.map((r) => {
          const hit = files.filter((f) => ruleMatches(r, f.summary, places));
          const missing = hit.filter((f) => !(meta[f.summary.path]?.tags ?? []).some((x) => fold(x) === fold(r.tag.trim()))).length;
          return [r.id, { hit: hit.length, missing }];
        }),
      ),
    [rules, files, places, meta],
  );
  const run = async (use: TagRule[]) => {
    commit();
    setBusy(true);
    try {
      await onApply(use);
    } finally {
      setBusy(false);
    }
  };
  const sorted = [...places].sort((a, b) => a.name.localeCompare(b.name, "tr"));
  const placeSelect = (value: string, label: string, on: (v: string) => void) => (
    <label>
      {label}
      <select value={value} onChange={(e) => on(e.target.value)}>
        <option value="">Herhangi bir yer</option>
        {value && !places.some((p) => p.id === value) && <option value={value}>(silinmiş yer)</option>}
        {sorted.map((p) => (
          <option key={p.id} value={p.id} data-no-i18n>
            {p.name}
          </option>
        ))}
      </select>
    </label>
  );

  return (
    <Modal title="Etiket kuralları" onClose={onClose} wide>
      <p className="muted small-note">
        Bütün koşullarına uyan kayıtlara kuralın etiketi eklenir. Kurallar yeni eklenen kayıtlara kendiliğinden uygulanır;
        mevcut kayıtlar için “Uygula”ya basın. Kaldırdığınız etiket yeniden eklenmez, yalnızca kuralı yeniden uygularsanız
        eklenir. Eşitleme açıksa kurallar öbür cihazlarınıza da geçer.
      </p>
      <datalist id="rule-tags">
        {allTags.map((t) => (
          <option key={t} value={t} />
        ))}
      </datalist>
      {rules.length === 0 && <p className="muted">Henüz kural yok.</p>}
      <div className="rule-list" onBlur={commit}>
        {rules.map((r) => {
          const c = counts.get(r.id) ?? { hit: 0, missing: 0 };
          const empty = isEmptyRule(r);
          return (
            <fieldset className="rule" key={r.id}>
              <div className="rule-row">
                <label>
                  Etiket
                  <input list="rule-tags" value={r.tag} onChange={(e) => set(r.id, { tag: e.target.value })} placeholder="ör. işe gidiş" />
                </label>
                {placeSelect(r.from, "Başlangıç", (v) => set(r.id, { from: v }))}
                {placeSelect(r.to, "Bitiş", (v) => set(r.id, { to: v }))}
                <label>
                  Tür
                  <select value={r.activity} onChange={(e) => set(r.id, { activity: e.target.value as TagRule["activity"] })}>
                    <option value="">Hepsi</option>
                    {ACTIVITIES.map((a) => (
                      <option key={a.id} value={a.id}>
                        {a.label}
                      </option>
                    ))}
                  </select>
                </label>
              </div>
              <div className="rule-row">
                <span className="rule-days" role="group" aria-label="Günler">
                  {DAYS.map((d, i) => (
                    <label key={d} className="chip-check">
                      <input
                        type="checkbox"
                        checked={r.days.includes(i + 1)}
                        onChange={(e) => set(r.id, { days: e.target.checked ? [...r.days, i + 1].sort() : r.days.filter((x) => x !== i + 1) })}
                      />
                      {d}
                    </label>
                  ))}
                </span>
                <label>
                  En az km
                  <KmInput value={r.minKm} onChange={(minKm) => set(r.id, { minKm })} />
                </label>
                <label>
                  En çok km
                  <KmInput value={r.maxKm} onChange={(maxKm) => set(r.id, { maxKm })} />
                </label>
                <label>
                  Geçtiği yer
                  <input value={r.text} onChange={(e) => set(r.id, { text: e.target.value })} placeholder="ör. Bursa" />
                </label>
              </div>
              <div className="rule-row rule-foot">
                <span className="muted small">
                  {!r.tag.trim()
                    ? "Etiket yazın."
                    : empty
                      ? "En az bir koşul seçin."
                      : r.maxKm > 0 && r.minKm > r.maxKm
                        ? "En az km, en çok km'den büyük: hiçbir kayıt uymaz."
                      : `${fmtNumber(c.hit)} kayıt uyuyor, ${fmtNumber(c.missing)} kayıtta etiket eksik.`}
                </span>
                <span className="spacer" />
                <button className="btn" disabled={busy || c.missing === 0} onClick={() => void run([r])}>
                  Uygula
                </button>
                <button className="btn danger" onClick={() => onChange((cur) => cur.filter((x) => x.id !== r.id))}>
                  Kuralı sil
                </button>
              </div>
            </fieldset>
          );
        })}
      </div>
      <div className="modal-actions">
        <button className="btn" onClick={() => onChange((cur) => [...cur, newRule()])}>
          Kural ekle
        </button>
        <button className="btn" disabled={busy || ![...counts.values()].some((c) => c.missing > 0)} onClick={() => void run(rules)}>
          Tümünü uygula
        </button>
        <button className="btn" onClick={onClose}>
          Kapat
        </button>
      </div>
    </Modal>
  );
}
