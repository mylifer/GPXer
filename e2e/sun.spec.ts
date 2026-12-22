import { expect, test } from "./app";
import { SUMMARIES, detail } from "./fixtures";

test("akşam başlayan kayıtta gün batımı ve karanlıkta geçen kısım", async ({ app, mock }) => {
  // İlk kayıt 1 Mayıs 2023 18:30 (İstanbul) başlasın: batış ~20:01.
  const s = SUMMARIES[0];
  const shift = Date.parse("2023-05-01T15:30:00Z") - s.stats.startTime!;
  const evening = {
    ...s,
    times: s.times.map((l) => l.map((t) => (t == null ? t : t + shift))),
    stats: { ...s.stats, startTime: s.stats.startTime! + shift, endTime: s.stats.endTime! + shift },
  };
  const all = [evening, ...SUMMARIES.slice(1)];
  const byPath = new Map(all.map((x) => [x.path, x]));
  mock.load_files = (a) => (a.paths as string[]).map((p) => ({ status: "ok", file: byPath.get(p) }));
  mock.load_detail = (a) => detail(byPath.get(a.path as string)!);
  await app.reload();
  await app.locator(".file-row", { hasText: "İstanbul → Ankara" }).first().click();
  const sun = app.locator(".stat", { hasText: "Gün doğumu / batımı" });
  await expect(sun).toContainText(/☀ 06:0\d · 🌙 20:0\d/);
  const dark = app.locator(".stat", { hasText: "Karanlıkta" });
  await expect(dark).toBeVisible();
  await expect(dark).toContainText(/km · \d/);
});
