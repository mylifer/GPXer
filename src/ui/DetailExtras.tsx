import type { ReactNode } from "react";
import { Button, Menu } from "@mantine/core";
import { IconChevronDown, IconChevronUp, IconDots } from "@tabler/icons-react";
import type { FileMeta, FileSummary } from "../api";
import { activityOf } from "../types";

/** Kayıt panelinde seyrek kullanılan işler. */
export function MoreActions({ actions }: { actions: { label: string; hint: string; icon: ReactNode; run(): void; disabled?: boolean }[] }) {
  return (
    <Menu shadow="md" width={330} position="bottom-end">
      <Menu.Target>
        <Button size="compact-sm" variant="default" fw={500} leftSection={<IconDots size={15} />}>
          Diğer
        </Button>
      </Menu.Target>
      <Menu.Dropdown>
        {actions.map((a) => (
          <Menu.Item key={a.label} leftSection={a.icon} onClick={a.run} disabled={a.disabled}>
            <div>{a.label}</div>
            <div className="menu-hint">{a.hint}</div>
          </Menu.Item>
        ))}
      </Menu.Dropdown>
    </Menu>
  );
}

/** Tür, etiket, kişi, belge ve notun tek satırlık özeti; tıklanınca düzenlenir. */
export function InfoLine({ summary, meta, open, onToggle }: { summary: FileSummary; meta: FileMeta; open: boolean; onToggle(): void }) {
  const act = activityOf(summary.activity);
  const docs = meta.attachments?.length ?? 0;
  const own = [...meta.tags, ...(meta.people ?? []).map((x) => `👤 ${x}`)];
  const note = meta.note.trim();
  return (
    <button className="info-line" onClick={onToggle} aria-expanded={open} title="Tür, etiket, kişi, belge ve notu göster ya da düzenle">
      <strong>Bilgiler</strong>
      {act && (
        <span>
          <span aria-hidden>{act.icon} </span>
          <span>{act.label}</span>
        </span>
      )}
      {own.map((x) => (
        <span key={x} className="tag" data-no-i18n>
          {x}
        </span>
      ))}
      {docs > 0 && <span>{`${docs} belge`}</span>}
      {note && (
        <span className="info-note" data-no-i18n>
          {note}
        </span>
      )}
      {open ? <IconChevronUp size={13} aria-hidden /> : <IconChevronDown size={13} aria-hidden />}
    </button>
  );
}
