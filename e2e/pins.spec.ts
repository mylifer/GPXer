import { expect, test } from "./app";
import { SUMMARIES } from "./fixtures";

test("harita notları: haritada sağ tıklayıp eklenir, iğneden düzenlenir, listeden silinir", async ({ app, mock }) => {
  test.setTimeout(120_000);
  const s = SUMMARIES[0];
  const saved: { pins?: { text: string; time: number | null }[] }[] = [];
  let meta: Record<string, unknown> = {};
  mock.get_meta = () => meta;
  mock.set_meta = (a) => {
    saved.push(a.value as (typeof saved)[number]);
    meta = { ...meta, [a.path as string]: a.value };
    return null;
  };
  await app.reload();
  await app.locator(".file-row", { hasText: "İstanbul → Ankara" }).first().dblclick();
  await app.waitForTimeout(1500);

  // İzin üzerindeki bir noktayı bul (bilgi kutusu açılır) ve sağ tıkla.
  const box = (await app.locator(".maplibregl-canvas").boundingBox())!;
  const popup = app.locator(".hover-popup");
  let at: { x: number; y: number } | null = null;
  const mid = box.y + box.height / 2;
  for (const dy of [0, 30, -30, 60, -60, 90, -90, 120, -120]) {
    for (let x = box.x + 40; x < box.x + box.width - 40 && !at; x += 5) {
      await app.mouse.move(x, mid + dy);
      if (await popup.isVisible()) at = { x, y: mid + dy };
    }
    if (at) break;
  }
  expect(at, "iz bulunamadı").not.toBeNull();
  await app.mouse.click(at!.x, at!.y, { button: "right" });
  await app.getByRole("menuitem", { name: /Seçili kayda not ekle/ }).click();
  const dlg = app.locator(".modal", { hasText: "Harita notu ekle" });
  await dlg.locator("input").fill("Burada mola verdik");
  await dlg.getByRole("button", { name: "Kaydet" }).click();
  await expect.poll(() => saved.at(-1)?.pins?.[0]?.text).toBe("Burada mola verdik");
  // Not ize bağlanır: zamanı kaydın aralığında.
  const t = saved.at(-1)!.pins![0].time!;
  expect(t).toBeGreaterThanOrEqual(s.stats.startTime!);
  expect(t).toBeLessThanOrEqual(s.stats.endTime!);

  // Listede ve haritada görünür; iğneye tıklayınca düzenlenir.
  await expect(app.locator(".pin-list")).toContainText("Burada mola verdik");
  await app.locator(".pin-note").click();
  const edit = app.locator(".modal", { hasText: "Harita notunu düzenle" });
  await edit.locator("input").fill("Çay molası");
  await edit.getByRole("button", { name: "Kaydet" }).click();
  await expect(app.locator(".pin-list")).toContainText("Çay molası");

  await app.locator(".pin-list").getByRole("button", { name: "Notu sil" }).click();
  await expect.poll(() => saved.at(-1)?.pins).toEqual([]);
  await expect(app.locator(".pin-note")).toHaveCount(0);
});
