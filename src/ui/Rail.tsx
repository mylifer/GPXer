import { Menu, Tooltip, UnstyledButton } from "@mantine/core";
import {
  IconBookmarks,
  IconCalendarEvent,
  IconChartBar,
  IconCommand,
  IconDots,
  IconFilePlus,
  IconFilterSearch,
  IconFolderOpen,
  IconHelp,
  IconHistory,
  IconLayoutSidebarLeftCollapse,
  IconLayoutSidebarLeftExpand,
  IconPlus,
  IconRoute,
  IconSettings,
} from "@tabler/icons-react";
import { forwardRef, type ComponentPropsWithoutRef, type ReactNode } from "react";

interface ItemProps extends ComponentPropsWithoutRef<"button"> {
  text: string;
  /** Kısayoluyla birlikte tam adı. */
  label: string;
  icon: ReactNode;
  /** Menü açan düğmede ipucu menünün üstüne binerdi. */
  menu?: boolean;
}

/** Simgesi ve kısa adı olan düğme. Menü hedefi de olabildiği için ref alır. */
const Item = forwardRef<HTMLButtonElement, ItemProps>(function Item({ text, label, icon, menu, ...rest }, ref) {
  return (
    <Tooltip label={label} position="right" disabled={menu}>
      <UnstyledButton {...rest} ref={ref} className="rail-item" aria-label={label}>
        {icon}
        <span>{text}</span>
      </UnstyledButton>
    </Tooltip>
  );
});

/** Modern görünümde soldaki çubuk: sık kullanılan işler yazılı, ötekiler
 * "Diğer" menüsünde. */
export function Rail(p: {
  sidebarOpen: boolean;
  hasFiles: boolean;
  onToggleSidebar(): void;
  onOpenFiles(): void;
  onOpenFolder(): void;
  onSummary(): void;
  onDay(): void;
  onGoTo(): void;
  onSearch(): void;
  onBookmarks(): void;
  onPlan(): void;
  onPalette(): void;
  onHelp(): void;
  onSettings(): void;
}) {
  const s = 20;
  const row = (text: string, icon: ReactNode, onClick: () => void, keys?: string, disabled = false) => (
    <Menu.Item leftSection={icon} onClick={onClick} disabled={disabled} rightSection={keys && <kbd className="menu-key">{keys}</kbd>}>
      {text}
    </Menu.Item>
  );
  return (
    <nav className="rail" aria-label="Araçlar">
      {!p.sidebarOpen && (
        <Item text="Kayıtlar" label="Kayıt listesini göster (Ctrl/⌘+B)" icon={<IconLayoutSidebarLeftExpand size={s} />} onClick={p.onToggleSidebar} />
      )}
      <Menu shadow="md" width={230} position="right-start">
        <Menu.Target>
          <Item menu text="Ekle" label="Kayıt ekle" icon={<IconPlus size={s} />} />
        </Menu.Target>
        <Menu.Dropdown>
          {row("Dosya aç", <IconFilePlus size={16} />, p.onOpenFiles, "Ctrl/⌘+O")}
          {row("Klasör aç", <IconFolderOpen size={16} />, p.onOpenFolder, "Ctrl/⌘+⇧+O")}
        </Menu.Dropdown>
      </Menu>
      <Item text="Özet" label="Özet (Ctrl/⌘+I)" icon={<IconChartBar size={s} />} onClick={p.onSummary} disabled={!p.hasFiles} />
      <Item text="Günler" label="Gün akışı" icon={<IconCalendarEvent size={s} />} onClick={p.onDay} disabled={!p.hasFiles} />
      <Item text="Tarihe git" label="Tarihe git (G)" icon={<IconHistory size={s} />} onClick={p.onGoTo} disabled={!p.hasFiles} />
      <Item text="Rota" label="Rota planla" icon={<IconRoute size={s} />} onClick={p.onPlan} />
      <Menu shadow="md" width={270} position="right-start">
        <Menu.Target>
          <Item menu text="Diğer" label="Diğer araçlar" icon={<IconDots size={s} />} />
        </Menu.Target>
        <Menu.Dropdown>
          {row("Komut paleti", <IconCommand size={16} />, p.onPalette, "Ctrl/⌘+K")}
          {row("Gelişmiş arama", <IconFilterSearch size={16} />, p.onSearch, undefined, !p.hasFiles)}
          {row("Yer imleri listesi", <IconBookmarks size={16} />, p.onBookmarks)}
          {row(
            p.sidebarOpen ? "Kayıt listesini gizle" : "Kayıt listesini göster",
            p.sidebarOpen ? <IconLayoutSidebarLeftCollapse size={16} /> : <IconLayoutSidebarLeftExpand size={16} />,
            p.onToggleSidebar,
            "Ctrl/⌘+B",
          )}
          <Menu.Divider />
          {row("Kısayollar ve yardım", <IconHelp size={16} />, p.onHelp, "?")}
        </Menu.Dropdown>
      </Menu>
      <div className="rail-spacer" />
      <Item text="Ayarlar" label="Ayarlar (Ctrl/⌘+,)" icon={<IconSettings size={s} />} onClick={p.onSettings} />
    </nav>
  );
}
