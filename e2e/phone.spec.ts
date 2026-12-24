import type { Page } from "@playwright/test";
import { expect, openFilters, openMore, test } from "./app";
import { SUMMARIES } from "./fixtures";

const phone = { ...SUMMARIES[0], path: "/kutuphane/GPXer-2025-03-04.gpx", fileName: "GPXer-2025-03-04.gpx", name: "Telefon günü" };
const all = [...SUMMARIES, phone];

for (const classic of [false, true])
  test.describe(classic ? "klasik" : "modern", () => {
    test.use({ classic });
    test("iPhone'dan gelen kayıt işaretlenir ve filtrelenir", async ({ app, mock }) => {
      const button = app.getByRole("button", { name: /iPhone \(/ });
      await expect(button).toHaveCount(0);
      await load(app, mock);
      await expect(app.locator(".phone-badge")).toHaveCount(1);
      await expect(app.locator(".file-row", { hasText: "Telefon günü" }).locator(".phone-badge")).toBeVisible();
      if (!classic) await openFilters(app);
      await button.click();
      await expect(app.locator(".file-row")).toHaveCount(1);
      await expect(app.locator(".file-row")).toContainText("Telefon günü");
      await app.locator(".file-row").click();
      await expect(app.locator(".detail-header")).toContainText("iPhone'dan geldi");
      await button.click();
      await expect(app.locator(".file-row").nth(1)).toBeVisible();
    });
  });

test("gelişmiş arama: kaynağa göre", async ({ app, mock }) => {
  await load(app, mock);
  await openMore(app, "Gelişmiş arama");
  const count = app.getByTestId("adv-count");
  await app.getByLabel("Kaynak").selectOption("phone");
  await expect(count).toContainText("1 kayıt");
  await app.getByLabel("Kaynak").selectOption("other");
  await expect(count).toContainText(`${SUMMARIES.length} kayıt`);
});

async function load(app: Page, mock: Record<string, (a: Record<string, unknown>) => unknown>) {
  mock.library_files = () => all.map((s) => s.path);
  mock.load_files = (a) => (a.paths as string[]).map((p) => ({ status: "ok", file: all.find((s) => s.path === p) }));
  await app.reload();
  await app.locator(".file-row").first().waitFor({ state: "attached" });
}
