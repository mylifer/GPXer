import { useEffect, useState } from "react";

const num = (v: string) => Math.max(0, Number(v.replace(",", ".")) || 0);

/** Kilometre kutusu: yazılan metin saklanır ("2," yazılırken 2'ye dönmesin). */
export function KmInput({ value, onChange, label }: { value: number; onChange(v: number): void; label?: string }) {
  const [text, setText] = useState(value ? String(value).replace(".", ",") : "");
  // Dışarıdan değişince (sıfırlama) metin yenilenir.
  useEffect(() => setText((t) => (num(t) === value ? t : value ? String(value).replace(".", ",") : "")), [value]);
  return (
    <input
      inputMode="decimal"
      value={text}
      onChange={(e) => {
        setText(e.target.value);
        onChange(num(e.target.value));
      }}
      aria-label={label}
    />
  );
}
