import { Button, Checkbox, NativeSelect } from "@mantine/core";
import { IconFolder, IconPhotoPlus, IconRoute, IconTrash } from "@tabler/icons-react";
import { fmtNumber } from "../format";
import type { PhotoControl } from "../components/PhotoControl";

type Props = Parameters<typeof PhotoControl>[0];

const OFFSETS = Array.from({ length: 27 }, (_, i) => i - 13);

/** Harita menüsünün fotoğraf bölümü: aç/kapat, ekle, saat düzeltmesi, iz oluşturma. */
export function ModernPhotoControl(p: Props) {
  const has = p.count > 0 || p.unplaced > 0;
  return (
    <>
      {has && (
        <Checkbox
          size="xs"
          label={`Fotoğrafları göster (${fmtNumber(p.count)})`}
          description={p.unplaced ? `${fmtNumber(p.unplaced)} tanesinin konumu yok ya da o saatte kayıt yok` : undefined}
          checked={p.on}
          onChange={p.onToggle}
        />
      )}
      {has && p.on && (
        <NativeSelect
          size="xs"
          aria-label="Saat düzeltmesi"
          title="Fotoğraf makinesinin saati yanlışsa düzeltme (saat): çekim zamanına eklenir"
          value={String(p.offset)}
          onChange={(e) => p.onOffset(Number(e.currentTarget.value))}
          data={OFFSETS.map((h) => ({ value: String(h), label: `Saat ${h > 0 ? `+${h}` : h === 0 ? "±0" : h} sa` }))}
        />
      )}
      <div className="menu-actions" title="Konumsuz fotoğraflar çekim zamanına göre iz üzerine yerleşir">
        <Button size="compact-xs" variant="default" leftSection={<IconPhotoPlus size={14} />} onClick={() => p.onAdd(false)}>
          Fotoğraf dosyaları…
        </Button>
        <Button size="compact-xs" variant="default" leftSection={<IconFolder size={14} />} onClick={() => p.onAdd(true)}>
          Klasör…
        </Button>
        {has && (
          <>
            <Button size="compact-xs" variant="default" leftSection={<IconRoute size={14} />} onClick={p.onTrack}>
              Fotoğraflardan iz oluştur
            </Button>
            <Button size="compact-xs" variant="light" color="red" leftSection={<IconTrash size={14} />} onClick={p.onClear}>
              Tüm fotoğrafları kaldır
            </Button>
          </>
        )}
      </div>
    </>
  );
}
