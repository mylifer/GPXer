import { expect, test } from "./app";

test("etiket kuralı: uyan kayıtlar sayılır ve etiket eklenir", async ({ app, mock }) => {
  const added: { paths: string[]; tag: string }[] = [];
  mock.add_tag = (a) => {
    const paths = a.paths as string[];
    added.push({ paths, tag: a.tag as string });
    return Object.fromEntries(paths.map((p) => [p, { tags: [a.tag], note: "", activity: null }]));
  };
  await app.keyboard.press("Control+k");
  await app.locator(".palette input").fill("Etiket kuralları");
  await app.keyboard.press("Enter");
  const dlg = app.locator(".modal", { hasText: "Etiket kuralları" });
  await expect(dlg).toContainText("Henüz kural yok.");
  await dlg.getByRole("button", { name: "Kural ekle" }).click();
  await expect(dlg).toContainText("Etiket yazın.");
  await dlg.getByLabel("Etiket", { exact: true }).fill("Ankara yolu");
  await expect(dlg).toContainText("En az bir koşul seçin.");
  await dlg.getByLabel("Geçtiği yer").fill("ankara");
  // İstanbul → Ankara ve Ankara → Eskişehir.
  await expect(dlg).toContainText("2 kayıt uyuyor, 2 kayıtta etiket eksik.");
  await dlg.getByRole("button", { name: "Uygula", exact: true }).click();
  await expect(dlg).toContainText("2 kayıt uyuyor, 0 kayıtta etiket eksik.");
  expect(added).toHaveLength(1);
  expect(added[0].tag).toBe("Ankara yolu");
  expect(added[0].paths).toHaveLength(2);

  // Kural tercihlerde saklanır: pencere yeniden açılınca durur.
  await dlg.getByRole("button", { name: "Kapat" }).last().click();
  await app.keyboard.press("Control+k");
  await app.locator(".palette input").fill("Etiket kuralları");
  await app.keyboard.press("Enter");
  await expect(app.getByLabel("Geçtiği yer")).toHaveValue("ankara");
});
