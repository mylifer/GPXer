import { expect, test } from "./app";
import { SUMMARIES } from "./fixtures";
import type { FileSummary } from "../src/api";

test.describe("İngilizce", () => {
  test.use({ en: true });
  test("komut paletindeki katman komutları çevrilir", async ({ app }) => {
    await app.keyboard.press("Control+k");
    const pal = app.locator(".palette");
    await expect(pal).toContainText("Heatmap: turn o");
    const text = (await pal.innerText()).split("\n");
    expect(text.filter((l) => /: (aç|kapat)$/.test(l))).toEqual([]);
  });
});

test("zamansız kayıt karşılaştırmaya girince hata çıkmaz", async ({ app, mock }) => {
  const src = SUMMARIES[SUMMARIES.length - 1];
  const timeless: FileSummary = {
    ...src,
    path: "/k/zamansiz.gpx",
    fileName: "zamansiz.gpx",
    name: "Zamansız",
    times: src.times.map((l) => l.map(() => null)),
    stats: { ...src.stats, startTime: null, endTime: null, durationMs: 0, movingMs: 0 },
    visits: [],
  };
  const two = [SUMMARIES[0], timeless];
  mock.library_files = () => two.map((s) => s.path);
  mock.load_files = (a) => (a.paths as string[]).map((p) => ({ status: "ok", file: two.find((s) => s.path === p) }));
  await app.reload();
  await app.locator(".file-row").nth(1).waitFor();
  await app.locator(".file-row").first().click();
  await app.locator(".file-row").nth(1).click({ modifiers: ["Control"] });
  // `app` fikstürü sayfa hatası çıkarsa testi düşürür.
  await expect(app.getByText("Zamansız").first()).toBeVisible();
});
