import { expect, openFilters, test } from "./app";

test("filtreler tek düğmenin ardında; etkin olanlar etiketinden kaldırılır", async ({ app }) => {
  const rows = app.locator(".file-row");
  const all = await rows.count();
  await expect(app.getByLabel("Başlangıç")).toHaveCount(0);
  await openFilters(app);
  await app.locator('select[title="Hazır aralıklar"]').selectOption("today");
  const chips = app.locator(".active-filter");
  await expect(chips).toHaveCount(1);
  await expect(rows).toHaveCount(0);
  // Kapalıyken de hangi filtrenin etkin olduğu görünür ve kaldırılabilir.
  await openFilters(app);
  await expect(app.getByLabel("Başlangıç")).toHaveCount(0);
  await chips.first().click();
  await expect(chips).toHaveCount(0);
  await expect(rows).toHaveCount(all);
});

test("sıralama ve gruplama menüsü", async ({ app }) => {
  await app.getByRole("button", { name: "Sıralama ve gruplama" }).click();
  await app.getByRole("menuitem", { name: "Ad", exact: true }).click();
  await app.getByRole("menuitem", { name: "Gruplama yok" }).click();
  await app.keyboard.press("Escape");
  await expect(app.locator(".group-head")).toHaveCount(0);
  const names = await app.locator(".file-row .file-name").allInnerTexts();
  expect(names).toEqual([...names].sort((a, b) => a.localeCompare(b, "tr")));
});

test("harita menüsü: altlık, katman ve görüntü tek yerde", async ({ app }) => {
  const open = app.getByRole("button", { name: /^Harita( \d+)?$/ });
  await open.click();
  const menu = app.locator(".map-panel");
  await menu.getByRole("radio", { name: "Topoğrafik" }).click();
  await expect(menu.getByRole("radio", { name: "Topoğrafik" })).toHaveAttribute("aria-checked", "true");
  await menu.getByLabel("Duraklamalar").check();
  await menu.getByText("Isı haritası").click();
  await expect(menu.getByLabel("İz renkleri")).toBeDisabled();
  for (const name of ["Uçuşlar", "Boşluklar", "3B arazi", "Yer imleri", "GPS gürültüsünü temizle"]) await expect(menu.getByLabel(name)).toBeVisible();
  for (const name of ["Fotoğraf dosyaları…", "Harita görüntüsünü kaydet", "Görünen alanı çevrimdışı için indir"]) await expect(menu.getByRole("button", { name })).toBeVisible();
  // Esc yalnızca menüyü kapatır; açık katmanlar düğmede sayılır.
  await app.keyboard.press("Escape");
  await expect(menu).toHaveCount(0);
  await expect(open).toContainText("2");
});

test("soldaki çubuk: ekleme ve öteki araçlar menüde", async ({ app, mock }) => {
  let asked = 0;
  mock["plugin:dialog|open"] = () => {
    asked++;
    return null;
  };
  await app.getByRole("button", { name: "Kayıt ekle" }).click();
  await app.getByRole("menuitem", { name: /Klasör aç/ }).click();
  await expect.poll(() => asked).toBe(1);
  await app.getByRole("button", { name: "Diğer araçlar" }).click();
  await app.getByRole("menuitem", { name: /Kayıt listesini gizle/ }).click();
  await expect(app.locator(".sidebar")).toHaveCount(0);
  // Liste gizliyken geri açan düğme menüde değil, çubuğun başında durur.
  await app.getByRole("button", { name: /Kayıt listesini göster/ }).click();
  await expect(app.locator(".sidebar")).toBeVisible();
});

test("kayıt paneli: bilgiler kapalı başlar, seyrek işler Diğer'de", async ({ app }) => {
  await app.locator(".file-row").first().click();
  const panel = app.locator(".detail");
  await expect(panel.locator(".meta-editor")).toHaveCount(0);
  await panel.getByRole("button", { name: /^Bilgiler/ }).click();
  await expect(panel.locator(".meta-editor")).toBeVisible();
  await expect(panel.getByTestId("file-info")).toContainText("nokta");
  await panel.getByRole("button", { name: "Diğer", exact: true }).click();
  for (const name of ["Hikâye", "Video", "Yüksekliği düzelt"]) await expect(app.getByRole("menuitem", { name })).toBeVisible();
  await app.getByRole("menuitem", { name: /Noktaları düzenle/ }).click();
  // Kip açıkken düğmesi görünür, oradan kapatılır.
  await panel.getByRole("button", { name: "Noktaları düzenle" }).click();
  await expect(panel.getByRole("button", { name: "Noktaları düzenle" })).toHaveCount(0);
  await expect(panel.locator('select[title="Oynatma hızı"]')).toHaveCount(0);
  await panel.getByRole("button", { name: "Oynat" }).click();
  await expect(panel.locator('select[title="Oynatma hızı"]')).toBeVisible();
});

for (const classic of [false, true])
  test.describe(classic ? "klasik" : "modern", () => {
    test.use({ classic });
    test("çift tıklama aynı kaydı seçer: ilk tıkta çıkan ipucu listeyi kaydırmaz", async ({ app }) => {
      const row = app.locator(".file-row", { hasText: "Münih → Augsburg" }).first();
      const before = (await row.boundingBox())!.y;
      await row.dblclick();
      await expect(app.locator(".multi-hint")).toBeVisible();
      expect((await row.boundingBox())!.y).toBe(before);
      await expect(app.locator(".detail")).toContainText("Münih → Augsburg");
    });
  });
