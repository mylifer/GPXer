import { expect, test } from "./app";
import { SUMMARIES } from "./fixtures";

test("seçilen parçadan geçişler süreleriyle listelenir", async ({ app, mock }) => {
  // İlk kaydın bir gün sonra yarı hızla tekrarı.
  const first = SUMMARIES[0];
  const t0 = first.stats.startTime!;
  const again = {
    ...first,
    path: "/kutuphane/tekrar.gpx",
    fileName: "tekrar.gpx",
    name: "Aynı yol, yavaş",
    times: first.times.map((l) => l.map((t) => (t == null ? t : t0 + 86_400_000 + (t - t0) * 2))),
    stats: { ...first.stats, startTime: t0 + 86_400_000, endTime: t0 + 86_400_000 + (first.stats.endTime! - t0) * 2 },
  };
  const all = [...SUMMARIES, again];
  const byPath = new Map(all.map((s) => [s.path, s]));
  mock.library_files = () => all.map((s) => s.path);
  mock.load_files = (a) => (a.paths as string[]).map((p) => ({ status: "ok", file: byPath.get(p) }));
  mock.record_roads = () => [{ name: "D-100", small: null, big: "Kartal", from: 10, to: 60, distM: 18000 }];
  await app.reload();
  await app.locator(".file-row", { hasText: "İstanbul → Ankara" }).first().click();
  await app.getByRole("button", { name: /Güzergâh/ }).click();
  await app.locator(".route-list ol li").first().getByRole("button").click();
  await app.getByRole("button", { name: "Geçişler" }).click();

  const dlg = app.locator(".modal", { hasText: "Bu parçadan geçişler" });
  const rows = dlg.locator("tbody tr");
  await expect(rows).toHaveCount(2);
  // En yeni üstte: yavaş tekrar ikinci sırada (süresi iki katı).
  await expect(rows.nth(0)).toContainText("🥈");
  await expect(rows.nth(1)).toContainText("🥇");
  await expect(rows.nth(1)).toHaveClass("current");
  await expect(dlg).toContainText("2 geçiş");
  await rows.nth(0).getByRole("button").click();
  await expect(dlg).toHaveCount(0);
  await expect(app.locator(".detail")).toContainText("Aynı yol, yavaş");
});
