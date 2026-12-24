import { useEffect, useMemo, useRef, useState } from "react";
import { searchKey } from "../format";

export interface Command {
  id: string;
  label: string;
  /** Sağda gösterilen ek bilgi (kısayol, tarih…). */
  hint?: string;
  /** Aramada eşleşecek ek sözcükler. */
  keywords?: string;
  group: string;
  run(): void;
}

const LIMIT = 60;

/** Palet açılırken odakta olan öğe: paletten açılan pencere kapanınca (ya da
 * palet kapanınca) odak oraya döner. */
let opener: Element | null = null;
export const paletteOpener = () => opener;

/** Ctrl/⌘+K: tüm işlemler ve kayıtlar tek arama kutusundan. */
export function CommandPalette({ commands, onClose }: { commands: Command[]; onClose(): void }) {
  const [q, setQ] = useState("");
  const [sel, setSel] = useState(0);
  const list = useRef<HTMLUListElement>(null);
  const box = useRef<HTMLDivElement>(null);
  const [from] = useState(() => (opener = document.activeElement));
  useEffect(() => {
    const el = box.current;
    return () => {
      if (!el?.isConnected && document.activeElement === document.body && from instanceof HTMLElement && from.isConnected) from.focus();
    };
  }, [from]);
  const shown = useMemo(() => {
    const words = searchKey(q).split(/\s+/).filter(Boolean);
    if (!words.length) return commands.filter((c) => c.group !== "Kayıt").slice(0, LIMIT);
    const scored = commands.flatMap((c) => {
      const hay = searchKey(`${c.label} ${c.keywords ?? ""} ${c.hint ?? ""}`);
      if (!words.every((w) => hay.includes(w))) return [];
      const label = searchKey(c.label);
      // Başta eşleşenler ve işlemler önce.
      const score = (label.startsWith(words[0]) ? 0 : 1) + (c.group === "Kayıt" ? 2 : 0);
      return [{ c, score }];
    });
    return scored
      .sort((a, b) => a.score - b.score)
      .slice(0, LIMIT)
      .map((x) => x.c);
  }, [q, commands]);
  useEffect(() => {
    list.current?.querySelector(".active")?.scrollIntoView({ block: "nearest" });
  }, [sel]);
  // Liste duran farenin altında değişince tarayıcı yine fare olayı yollar; yalnızca gerçek hareket seçer.
  const mouse = useRef<string | null>(null);
  const hover = (i: number, x: number, y: number) => {
    const at = `${x},${y}`;
    if (mouse.current != null && mouse.current !== at) setSel(i);
    mouse.current = at;
  };
  const run = (c: Command | undefined) => {
    if (!c) return;
    onClose();
    c.run();
  };
  return (
    <div className="palette-backdrop" onMouseDown={onClose}>
      <div ref={box} className="palette" role="dialog" aria-label="Komut paleti" onMouseDown={(e) => e.stopPropagation()}>
        <input
          autoFocus
          value={q}
          placeholder="Ne yapmak istersiniz? İşlem, kayıt, yer adı yazın…"
          onChange={(e) => {
            // Birlikte: hemen basılan Enter önceki listenin satırını çalıştırmasın.
            setQ(e.target.value);
            setSel(0);
          }}
          onKeyDown={(e) => {
            if (e.key === "ArrowDown") {
              e.preventDefault();
              setSel((s) => Math.min(shown.length - 1, s + 1));
            } else if (e.key === "ArrowUp") {
              e.preventDefault();
              setSel((s) => Math.max(0, s - 1));
            } else if (e.key === "Enter") {
              e.preventDefault();
              run(shown[sel]);
            } else if (e.key === "Escape") {
              e.preventDefault();
              onClose();
            }
          }}
          aria-label="Komut ara"
        />
        <ul ref={list}>
          {shown.map((c, i) => (
            <li key={c.id} className={i === sel ? "active" : ""} onMouseMove={(e) => hover(i, e.screenX, e.screenY)} onClick={() => run(c)}>
              <span className="palette-group">{c.group}</span>
              <span className="palette-label" data-no-i18n={c.group === "Kayıt" || c.group === "Yer" || undefined}>
                {c.label}
              </span>
              {c.hint && <span className="palette-hint">{c.hint}</span>}
            </li>
          ))}
          {shown.length === 0 && <li className="muted">Eşleşen yok.</li>}
        </ul>
      </div>
    </div>
  );
}
