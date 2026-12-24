import { useId, useState, type ReactNode } from "react";
import { IconFolder, IconInfoCircle } from "@tabler/icons-react";
import { folderLabel } from "../../settingsStatus";

/** Başlıklı ayar kümesi. */
export function Group({ title, note, danger, id, children }: { title: string; note?: ReactNode; danger?: boolean; id?: string; children: ReactNode }) {
  return (
    <section className={`set-group${danger ? " danger-zone" : ""}`} data-testid={id} id={id && `set-${id}`}>
      <h3>{title}</h3>
      {note && <p className="set-note">{note}</p>}
      <div className="set-card">{children}</div>
    </section>
  );
}

/** Bir ayar: solda adı ve kısa açıklaması, sağda denetimi. `more`: ⓘ ile açılan ayrıntı. */
export function Row({ title, help, more, sub, children }: { title: ReactNode; help?: ReactNode; more?: ReactNode; sub?: boolean; children?: ReactNode }) {
  const [open, setOpen] = useState(false);
  const id = useId();
  return (
    <div className={`set-row${sub ? " sub" : ""}`}>
      <div className="set-label">
        <div className="set-title">
          {title}
          {more && (
            <button type="button" className="set-info" aria-label="Ayrıntı" title="Ayrıntı" aria-expanded={open} aria-controls={id} onClick={() => setOpen(!open)}>
              <IconInfoCircle size={16} stroke={1.75} />
            </button>
          )}
        </div>
        {help && <div className="set-help">{help}</div>}
        {more && open && (
          <div className="set-more" id={id}>
            {more}
          </div>
        )}
      </div>
      {children && <div className="set-control">{children}</div>}
    </div>
  );
}

export function Switch({ label, checked, disabled, onChange }: { label: string; checked: boolean; disabled?: boolean; onChange(v: boolean): void }) {
  return <input type="checkbox" role="switch" className="set-switch" aria-label={label} checked={checked} disabled={disabled} onChange={(e) => onChange(e.target.checked)} />;
}

/** Yan yana iki üç seçenek. */
export function Choice<T extends string>({ label, value, options, onChange, noI18n }: { label: string; value: T; options: [T, string][]; onChange(v: T): void; noI18n?: boolean }) {
  const name = useId();
  return (
    <div className="set-choice" role="radiogroup" aria-label={label} data-no-i18n={noI18n || undefined}>
      {options.map(([v, text]) => (
        <label key={v}>
          <input type="radio" name={name} checked={v === value} onChange={() => onChange(v)} />
          <span>{text}</span>
        </label>
      ))}
    </div>
  );
}

export function NumberField({ label, unit, value, step, min = 0, max, onChange }: { label: string; unit: string; value: number; step: number; min?: number; max?: number; onChange(v: number): void }) {
  return (
    <span className="set-number">
      <input type="number" aria-label={label} min={min} max={max} step={step} value={Number.isNaN(value) ? "" : value} onChange={(e) => onChange(e.target.valueAsNumber)} />
      <span>{unit}</span>
    </span>
  );
}

export function FolderName({ path, testId }: { path: string; testId?: string }) {
  const { parent, name } = folderLabel(path);
  return (
    <span className="set-folder" title={path} data-no-i18n>
      <IconFolder size={17} stroke={1.75} />
      <span className="set-path" data-testid={testId}>
        <span>{parent}</span>
        <b>{name}</b>
      </span>
    </span>
  );
}
