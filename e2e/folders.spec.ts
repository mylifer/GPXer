import type { Page } from "@playwright/test";
import { expect, test } from "./app";

const STATS = { movingSpeedMs: 0.5, elevationThresholdM: 3, cleanSpikes: true, perType: false, collapseStays: true };

async function openSettings(app: Page) {
  await app.keyboard.press("Control+k");
  await app.locator(".palette input").fill("Ayarlar");
  await app.keyboard.press("Enter");
}

test("Ayarlar → GPXer klasörü: tek klasör telefon ve bilgisayarlar için kaydedilir", async ({ app, mock }) => {
  let saved: Record<string, unknown> | null = null;
  mock["plugin:dialog|open"] = () => "/Drive/GPXer";
  mock.set_settings = (a) => {
    saved = a.settings as Record<string, unknown>;
    return [];
  };
  await openSettings(app);
  const box = app.getByTestId("main-folder");
  const phone = box.getByLabel("iPhone ile eşitle");
  const computers = box.getByLabel("Diğer bilgisayarlarla eşitle");
  await expect(phone).toBeDisabled();
  await expect(computers).toBeDisabled();
  await box.getByRole("button", { name: "Klasör seç…" }).click();
  await expect(phone).toBeChecked();
  await expect(computers).not.toBeChecked();
  await computers.check();
  await expect(box.getByRole("button", { name: "Şimdi eşitle" })).toBeDisabled();
  await app.getByRole("button", { name: "Kaydet", exact: true }).click();
  await expect.poll(() => saved).not.toBeNull();
  expect(saved).toMatchObject({ mainFolder: "/Drive/GPXer", watchedFolders: ["/Drive/GPXer"], syncFolder: "/Drive/GPXer" });
});

test("eski ayarlar yeni ekranda yerini bulur ve kaydedince değişmez", async ({ app, mock }) => {
  let saved: Record<string, unknown> | null = null;
  mock.get_settings = () => ({ stats: STATS, watchedFolders: ["/telefon", "/garmin"], syncFolder: "/Drive/GPXer", backupFolder: "/Yedek", backupDays: 7 });
  mock.set_settings = (a) => {
    saved = a.settings as Record<string, unknown>;
    return [];
  };
  await app.reload();
  await app.locator(".file-row").first().waitFor({ state: "attached" });
  await openSettings(app);
  const box = app.getByTestId("main-folder");
  await expect(box).toContainText("/Drive/GPXer");
  await expect(box.getByLabel("iPhone ile eşitle")).not.toBeChecked();
  await expect(box.getByLabel("Diğer bilgisayarlarla eşitle")).toBeChecked();
  const extra = app.getByTestId("extra-folders");
  await expect(extra).toContainText("/telefon");
  await expect(extra).toContainText("/garmin");
  await app.getByRole("button", { name: "Kaydet", exact: true }).click();
  await expect.poll(() => saved).not.toBeNull();
  expect(saved).toMatchObject({ watchedFolders: ["/telefon", "/garmin"], syncFolder: "/Drive/GPXer", backupFolder: "/Yedek" });
});
