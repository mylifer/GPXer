import { expect, test } from "./app";

test("çöp kutusu: eşitlemede silinen kayıt geri getirilir, öbürü kalıcı silinir", async ({ app, mock }) => {
  // Kayıt 7 eşitlemede silinmiş: kütüphanede yok, çöp kutusunda.
  const all = Array.from({ length: 7 }, (_, i) => `/kutuphane/kayit-${i + 1}.gpx`);
  let trash = [
    {
      original: "/kutuphane/kayit-7.gpx",
      trashed: "/kutuphane/.trash/1765300000000-kayit-7.gpx",
      deletedAt: 1765300000000,
      size: 2048,
      name: "Münih → Augsburg",
      start: 1719900000000,
      distanceM: 68000,
    },
    {
      original: "/kutuphane/eski.gpx",
      trashed: "/kutuphane/.trash/1765200000000-eski.gpx",
      deletedAt: 1765200000000,
      size: 1024,
      name: null,
      start: null,
      distanceM: null,
    },
  ];
  let restoredArgs: unknown = null;
  let purged: string[] = [];
  mock.library_files = () => all.slice(0, 6);
  mock.list_trash = () => trash;
  mock.restore_files = (a) => {
    restoredArgs = a.items;
    trash = trash.filter((t) => t.original !== "/kutuphane/kayit-7.gpx");
    return ["/kutuphane/kayit-7.gpx"];
  };
  mock.purge_trash_files = (a) => {
    purged = a.paths as string[];
    trash = trash.filter((t) => !purged.includes(t.trashed));
    return purged.length;
  };
  await app.reload();
  await expect(app.locator(".file-row")).toHaveCount(6);

  await app.keyboard.press("Control+k");
  await app.locator(".palette input").fill("Çöp kutusu");
  await app.keyboard.press("Enter");
  const rows = app.locator(".trash-table tbody tr");
  await expect(rows).toHaveCount(2);
  await expect(rows.first()).toContainText("Münih → Augsburg");
  await expect(rows.nth(1)).toContainText("eski.gpx");
  await expect(rows.nth(1)).toContainText("Tarihsiz");

  await app.getByLabel("Münih → Augsburg seçilsin").check();
  await app.getByRole("button", { name: /Geri getir/ }).click();
  await expect(app.locator(".file-row")).toHaveCount(7);
  expect(restoredArgs).toEqual([{ original: "/kutuphane/kayit-7.gpx", trashed: "/kutuphane/.trash/1765300000000-kayit-7.gpx" }]);
  await expect(rows).toHaveCount(1);

  await app.getByLabel("eski.gpx seçilsin").check();
  // Onay penceresinde "Sil"e basılır.
  mock["plugin:dialog|message"] = (a) => (a.buttons as { OkCancelCustom: string[] }).OkCancelCustom[0];
  await app.getByRole("button", { name: "Kalıcı olarak sil" }).click();
  await expect(app.getByText("Çöp kutusu boş.")).toBeVisible();
  expect(purged).toEqual(["/kutuphane/.trash/1765200000000-eski.gpx"]);
});
