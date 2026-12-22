import { expect, test } from "./app";

test("ilçeler: gezilenler sayılır, gidilmemişler yakından uzağa listelenir", async ({ app }) => {
  await app.locator(".file-row").first().waitFor({ state: "attached" });
  await app.keyboard.press("Control+k");
  await app.locator(".palette input").fill("ilçeler");
  await app.keyboard.press("Enter");
  const dlg = app.locator(".modal", { hasText: "Gezilen ilçeler" });
  // Örnek kayıtlar İstanbul, Kocaeli, Ankara, Eskişehir ve Muğla'dan geçer.
  await expect(dlg.locator(".chart-title")).toHaveText(/Gezilen ilçeler: \d+ \/ 973/);
  const n = Number((await dlg.locator(".chart-title").innerText()).match(/: (\d+)/)![1]);
  expect(n).toBeGreaterThan(10);

  // Kadıköy'den gezilmiş sayılır; listede yok.
  const rows = dlg.locator(".district-list li");
  await expect(rows.first()).toBeVisible();
  await dlg.getByLabel("İlçe ya da il ara").fill("kadıköy");
  await expect(dlg.getByText("Aramaya uyan gidilmemiş ilçe yok.")).toBeVisible();

  // Uzaklıklar artan sırada.
  await dlg.getByLabel("İlçe ya da il ara").fill("");
  const dists = await dlg.locator(".district-dist").allInnerTexts();
  const km = dists.slice(0, 20).map((t) => (t.includes("buradasınız") ? 0 : parseFloat(t.replace(/\./g, "").replace(",", ".")) * (t.includes(" km") ? 1000 : 1)));
  expect([...km].sort((a, b) => a - b)).toEqual(km);

  // Bir ilçeye tıklanınca pencere kapanır, harita oraya gider.
  await rows.first().getByRole("button").click();
  await expect(dlg).toHaveCount(0);
});
