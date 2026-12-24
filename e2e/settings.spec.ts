import { expect, openSettings, test } from "./app";

const DAY = 86_400_000;
const STATS = { movingSpeedMs: 0.5, elevationThresholdM: 3, cleanSpikes: true, perType: false, collapseStays: true };

test("ayarlar panosu: gerçek durumu gösterir, şemadan ilgili ayara gidilir", async ({ app, mock }) => {
  mock.get_settings = () => ({ stats: STATS, mainFolder: "/Drive/GPXer", watchedFolders: ["/Drive/GPXer"], syncFolder: null, backupFolder: "/Yedek", backupDays: 7 });
  mock.archive_info = () => ({ lastBackup: Date.now() - 2 * DAY - 1000, lastAutoBackup: null, lastCheck: null });
  await app.reload();
  await app.locator(".file-row").first().waitFor({ state: "attached" });
  await openSettings(app);
  const dialog = app.getByRole("dialog", { name: "Ayarlar" });
  await expect(app.getByTestId("settings-hero")).toContainText("Her şey yolunda");
  await expect(dialog.getByRole("region", { name: "Yedek" })).toContainText("Son yedek: 2 gün önce");
  await expect(dialog.getByRole("region", { name: "iPhone" })).toContainText("Telefondan henüz gün gelmedi.");
  await expect(dialog.getByRole("region", { name: "Arşiv" })).toContainText("Denetlenmedi");
  await app.getByTestId("device-map").getByRole("button", { name: /Diğer bilgisayarlar/ }).click();
  await expect(dialog.getByRole("heading", { name: "Eşitleme" })).toBeFocused();
  await expect(app.getByTestId("main-folder")).toContainText("/Drive/GPXer");
  await dialog.getByRole("button", { name: "Ayarlar", exact: true }).click();
  await expect(app.getByTestId("device-map")).toBeVisible();
});

test("ayarlar panosu: yedek yoksa ve gecikmişse uyarır", async ({ app, mock }) => {
  await openSettings(app);
  await expect(app.getByRole("heading", { name: "Ayarlar", exact: true, level: 2 })).toBeFocused();
  await app.keyboard.press("Shift+Tab");
  await expect(app.getByRole("button", { name: "Kaydet", exact: true })).toBeFocused();
  const hero = app.getByTestId("settings-hero");
  await expect(hero).toContainText("güncel yedeği yok");
  await expect(app.getByRole("dialog").getByRole("switch", { name: "iPhone ile eşitle" })).toBeDisabled();
  // Elle alınan yedek panoya hemen yansır.
  mock.archive_info = () => ({ lastBackup: Date.now(), lastAutoBackup: null, lastCheck: null });
  mock["plugin:dialog|save"] = () => null;
  await app.getByRole("dialog").getByRole("button", { name: "Yedek al…" }).click();
  await app.getByRole("dialog", { name: "Yedek parolası" }).getByRole("button", { name: "Vazgeç" }).click();
  await expect(hero).toContainText("Her şey yolunda");
  await app.keyboard.press("Escape");
  mock.get_settings = () => ({ stats: STATS, watchedFolders: [], syncFolder: null, backupFolder: "/Yedek", backupDays: 7 });
  mock.archive_info = () => ({ lastBackup: Date.now() - 40 * DAY, lastAutoBackup: null, lastCheck: null });
  await app.reload();
  await app.locator(".file-row").first().waitFor({ state: "attached" });
  await openSettings(app);
  await expect(hero).toContainText("Otomatik yedek gecikti");
});

test("ayarlar: kaydedilmemiş değişiklikler sayfalar arasında korunur ve sayılır", async ({ app, mock }) => {
  let saved: Record<string, unknown> | null = null;
  mock.set_settings = (a) => {
    saved = a.settings as Record<string, unknown>;
    return [];
  };
  await openSettings(app);
  const dialog = app.getByRole("dialog", { name: "Ayarlar" });
  const status = dialog.locator(".set-save [role=status]");
  await expect(status).toHaveText("");
  await dialog.getByRole("button", { name: /Hesaplama/ }).click();
  await dialog.getByRole("switch", { name: "GPS gürültüsünü temizle" }).uncheck();
  await expect(dialog.getByRole("switch", { name: "Uzun duraklamalardaki titremeyi tek noktaya indir" })).toBeDisabled();
  await expect(status).toHaveText("1 değişiklik kaydedilmedi");
  await dialog.getByRole("button", { name: "Ayarlar", exact: true }).click();
  await dialog.getByRole("button", { name: /Genel/ }).click();
  await dialog.getByLabel("Mesafe (km)").fill("5000");
  await expect(status).toHaveText("2 değişiklik kaydedilmedi");
  await dialog.getByLabel("Mesafe (km)").fill("0");
  await expect(status).toHaveText("1 değişiklik kaydedilmedi");
  await dialog.getByRole("button", { name: "Kaydet", exact: true }).click();
  await expect.poll(() => saved).not.toBeNull();
  expect((saved!.stats as Record<string, unknown>).cleanSpikes).toBe(false);
});
