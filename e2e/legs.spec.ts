import { expect, test } from "./app";
import { SUMMARIES } from "./fixtures";
import type { FileSummary } from "../src/api";

test("kayıt içindeki ulaşım bölümleri listelenir, seçilir ve iz türe göre renklenir", async ({ app, mock }) => {
  // Her kaydın ilk üçte biri yürüyüş, kalanı araç.
  const withLegs = (s: FileSummary): FileSummary => {
    const [t0, t1] = [s.stats.startTime!, s.stats.endTime!];
    const mid = t0 + Math.round((t1 - t0) / 3);
    return {
      ...s,
      legs: [
        { start: t0, end: mid, mode: "foot", distanceM: 1500 },
        { start: mid, end: t1, mode: "vehicle", distanceM: 42000 },
      ],
    };
  };
  const byPath = new Map(SUMMARIES.map((s) => [s.path, withLegs(s)]));
  mock.load_files = (a) => (a.paths as string[]).map((p) => ({ status: "ok", file: byPath.get(p) }));
  let modes: unknown[] = [];
  mock.get_modes = () => modes;
  mock.set_mode = (a) => (modes = a.mode ? [a] : []);
  await app.reload();
  await app.locator(".file-row").first().dblclick();

  const btn = app.locator(".leg-list > button");
  await expect(btn).toContainText("🚶 1,50 km · 🚗 42,00 km");
  await btn.click();
  const rows = app.locator(".leg-list li button");
  await expect(rows).toHaveCount(2);
  const mode = app.getByRole("combobox", { name: "Ulaşım türü", exact: true }).nth(1);
  await expect(mode).toHaveValue("vehicle");
  // Tür elle düzeltilir, geri alınır.
  await mode.selectOption("train");
  await expect(btn).toContainText("🚆 42,00 km");
  await mode.selectOption("auto");
  await expect(btn).toContainText("🚗 42,00 km");
  // Bölüme tıklamak grafikte aralık seçer.
  await rows.nth(1).click();
  await expect(app.getByRole("button", { name: "Buradan böl" })).toBeVisible();

  await app.getByRole("combobox", { name: "İzi renklendir" }).selectOption("mode");
  await expect(app.locator(".legend", { hasText: "ulaşım türü" })).toContainText("Yaya");

  // Özet: türlere göre toplam.
  await app.getByRole("button", { name: /^Özet/ }).first().click();
  await expect(app.locator(".chip", { hasText: "Araç" })).toBeVisible();
});
