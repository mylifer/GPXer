import { answer, emit, expect, test } from "./app";

/** Genel denetimde bulunan hataların gerileme testleri. */

const openPalette = async (app: import("@playwright/test").Page, text: string) => {
  await app.keyboard.press("Control+k");
  await app.locator(".palette input").fill(text);
  await app.keyboard.press("Enter");
};

test("gelişmiş arama: ondalıklı kilometre virgülle yazılabilir", async ({ app }) => {
  await app.getByRole("button", { name: /Gelişmiş arama/ }).first().click();
  const km = app.getByLabel("En az km");
  await km.pressSequentially("2,5");
  await expect(km).toHaveValue("2,5");
  await app.getByRole("button", { name: "Sıfırla" }).click();
  await expect(km).toHaveValue("");
});

test("yer imi düzenleyicisi listenin üzerinde açılır", async ({ app, mock }) => {
  mock.get_bookmarks = () => [{ id: "y1", name: "Çeşme", note: "", lat: 41, lon: 29, wish: false, created: 1 }];
  await app.reload();
  await app.locator(".file-row").first().waitFor({ state: "attached" });
  await openPalette(app, "Yer imleri listesi");
  const list = app.getByRole("dialog").first();
  await expect(list).toContainText("Çeşme");
  await list.getByRole("button", { name: "Çeşme düzenle" }).first().click();
  const editor = app.getByRole("dialog").last();
  await expect(editor.locator("input").first()).toHaveValue("Çeşme");
  // Üstte: gerçek tıklama araya giren pencereye takılmaz.
  await editor.locator("input").first().click({ timeout: 2000 });
  await editor.getByRole("button", { name: "Kapat" }).click({ timeout: 2000 });
});

test("menü komutu açık pencerenin arkasında çalışmaz", async ({ app }) => {
  await openPalette(app, "Ayarlar");
  await expect(app.getByRole("dialog")).toHaveCount(1);
  await emit(app, "menu", "trash");
  await expect(app.getByRole("dialog", { name: "Ayarlar" })).toBeVisible();
  await app.keyboard.press("Escape");
  await emit(app, "menu", "settings");
  await expect(app.getByRole("dialog", { name: "Ayarlar" })).toBeVisible();
});

test("filtreyle gizlenen kayıt çoklu seçimde kalmaz", async ({ app }) => {
  const rows = app.locator(".file-row");
  await rows.nth(0).click({ modifiers: ["Control"] });
  await rows.nth(1).click({ modifiers: ["Control"] });
  await expect(app.getByText("2 kayıt seçili")).toBeVisible();
  await app.getByRole("button", { name: /Gelişmiş arama/ }).first().click();
  await app.getByLabel("Metin", { exact: true }).fill("hiçbir kayda uymayan metin");
  await app.getByRole("button", { name: "Uygula" }).click();
  await expect(app.getByText(/kayıt seçili/)).toHaveCount(0);
});

test("eşitleme: kayıtların çoğu kaybolduysa silmeden önce sorulur", async ({ app, mock }) => {
  const calls: unknown[] = [];
  const settings = mock.get_settings!({}) as Record<string, unknown>;
  mock.get_settings = () => ({ ...settings, syncFolder: "/Drive/GPXer" });
  let asked = 0;
  const reply = (yes: boolean) => (a: Record<string, unknown>) => {
    asked++;
    return answer(yes)(a);
  };
  mock["plugin:dialog|message"] = reply(false);
  mock.sync_now = (a) => {
    calls.push(a.allowMass);
    if (!a.allowMass) throw "TOPLU_SILME:12";
    return { pushed: 0, pulled: 0, removedLocal: 0, removedRemote: 12, conflicts: [], keptMine: [], waiting: 0, metaChanged: false, placesChanged: false, bookmarksChanged: false, added: [], updated: [], removed: [], at: 1 };
  };
  await app.reload();
  await app.locator(".file-row").first().waitFor({ state: "attached" });
  await openPalette(app, "Şimdi eşitle");
  await expect.poll(() => asked).toBe(1);
  expect(calls).toEqual([false]);
  mock["plugin:dialog|message"] = reply(true);
  await openPalette(app, "Şimdi eşitle");
  await expect.poll(() => calls).toEqual([false, false, true]);
  await expect(app.getByText("12 silme öbür cihazlara bildirildi")).toBeVisible();
});

test("açılışta okunamayan veri dosyası bildirilir", async ({ app, mock }) => {
  mock.startup_problems = () => ["Yer imleri bozuk (x); y adıyla saklandı ve boş başlandı. Yedekten ya da eşitlemeden geri yükleyebilirsiniz."];
  await app.reload();
  await expect(app.getByText(/Yer imleri bozuk/)).toBeVisible();
});
