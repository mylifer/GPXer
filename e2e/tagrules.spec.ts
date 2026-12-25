import { emit, expect, ruleStore, test } from "./app";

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

  // Kural saklanır: pencere yeniden açılınca durur.
  await dlg.getByRole("button", { name: "Kapat" }).last().click();
  await app.keyboard.press("Control+k");
  await app.locator(".palette input").fill("Etiket kuralları");
  await app.keyboard.press("Enter");
  await expect(app.getByLabel("Geçtiği yer")).toHaveValue("ankara");
});

const RULE = { id: "r1", tag: "Ankara yolu", from: "", to: "", days: [], minKm: 0, maxKm: 0, activity: "", text: "ankara", created: 1, updated: 1 };
const openRules = async (app: import("@playwright/test").Page) => {
  await app.keyboard.press("Control+k");
  await app.locator(".palette input").fill("Etiket kuralları");
  await app.keyboard.press("Enter");
};

test("eski sürümün tercihlerdeki kuralları bir kez arka uca taşınır", async ({ app, mock }) => {
  const store = ruleStore(mock);
  const key = "gpxer.prefs.v1";
  // Uygulama açılmadan önce, bir kez: eski sürümün bıraktığı tercihler.
  await app.addInitScript(
    ([k, rule]) => {
      if (sessionStorage.getItem("eski")) return;
      sessionStorage.setItem("eski", "1");
      localStorage.setItem(k as string, JSON.stringify({ ...JSON.parse(localStorage.getItem(k as string) ?? "{}"), tagRules: [rule] }));
    },
    [key, { ...RULE, created: undefined, updated: undefined }] as const,
  );
  await app.reload();
  await expect.poll(() => store.rules.map((r) => r.tag)).toEqual(["Ankara yolu"]);
  await expect.poll(() => app.evaluate((k) => JSON.parse(localStorage.getItem(k)!).tagRules, key)).toEqual([]);
  await openRules(app);
  await expect(app.getByLabel("Geçtiği yer")).toHaveValue("ankara");
});

test("eşitlemeyle gelen kural açık pencereye girer, yazılan korunur; gelen kayda kural uygulanmaz", async ({ app, mock }) => {
  const store = ruleStore(mock);
  const settings = mock.get_settings({}) as object;
  mock.get_settings = () => ({ ...settings, syncFolder: "/Drive/GPXer" });
  const tagged: unknown[] = [];
  mock.add_tag = (a) => (tagged.push(a.paths), {});
  const [first] = (await mock.load_files({ paths: mock.library_files({}) })) as { file: { path: string } }[];
  let synced = 0;
  mock.sync_now = () => {
    synced++;
    if (synced === 1) store.rules = [...store.rules, RULE];
    const added = synced === 2 ? [{ status: "ok", file: { ...first.file, path: "/lib/gelen.gpx", fileName: "gelen.gpx", name: "Öbür cihazdan" } }] : [];
    return { pushed: 0, pulled: added.length, removedLocal: 0, removedRemote: 0, conflicts: [], keptMine: [], waiting: 0, metaChanged: false, placesChanged: false, bookmarksChanged: false, rulesChanged: synced === 1, added, updated: [], removed: [], at: 1 };
  };
  await app.clock.install();
  await app.reload();
  await app.locator(".file-row").first().waitFor({ state: "attached" });
  await openRules(app);
  await app.getByRole("button", { name: "Kural ekle" }).click();
  await app.getByPlaceholder("ör. işe gidiş").pressSequentially("yarim");
  await app.clock.fastForward(9000);
  await expect.poll(() => synced).toBe(1);
  const tags = app.getByPlaceholder("ör. işe gidiş");
  await expect(tags).toHaveCount(2);
  await expect(tags.nth(0)).toHaveValue("Ankara yolu");
  await expect(tags.nth(1)).toHaveValue("yarim");
  await tags.nth(1).press("Escape");
  await expect.poll(() => store.rules.map((r) => r.tag).sort()).toEqual(["Ankara yolu", "yarim"]);
  await app.clock.fastForward(15 * 60_000);
  await expect.poll(() => synced).toBe(2);
  await app.clock.runFor(2000);
  await expect(app.getByText("Öbür cihazdan").first()).toBeVisible();
  expect(tagged).toEqual([]);
});

test("açılış: eski kayıtlara kural uygulanmaz, izlenen klasöre yeni düşene uygulanır", async ({ app, mock }) => {
  ruleStore(mock, [RULE]);
  const tagged: string[] = [];
  mock.add_tag = (a) => (tagged.push(...(a.paths as string[])), {});
  await app.reload();
  await app.locator(".file-row").first().waitFor({ state: "attached" });
  await app.waitForTimeout(500);
  expect(tagged).toEqual([]);

  // Uygulama kapalıyken izlenen klasöre bir kayıt düşmüş.
  const settings = mock.get_settings({}) as object;
  mock.get_settings = () => ({ ...settings, watchedFolders: ["/izlenen"] });
  const load = mock.load_files;
  const [first] = (await load({ paths: mock.library_files({}) })) as { file: object }[];
  mock.expand_paths = (a) => (a.paths as string[]).map((p) => (p === "/izlenen" ? "/izlenen/yeni.gpx" : p));
  mock.load_files = async (a) => {
    const paths = a.paths as string[];
    const old = (await load({ paths: paths.filter((p) => !p.startsWith("/izlenen")) })) as unknown[];
    return [
      ...old,
      ...paths
        .filter((p) => p.startsWith("/izlenen"))
        .map(() => ({ status: "ok", file: { ...first.file, path: "/kutuphane/yeni.gpx", fileName: "yeni.gpx", name: "Yeni düşen", startPlace: "Ankara" } })),
    ];
  };
  await app.reload();
  await expect.poll(() => tagged).toEqual(["/kutuphane/yeni.gpx"]);
});

test("telefonun süren gününe kural gün bitince uygulanır", async ({ app, mock }) => {
  ruleStore(mock, [RULE]);
  const tagged: string[] = [];
  mock.add_tag = (a) => (tagged.push(...(a.paths as string[])), {});
  const library = mock.library_files({}) as string[];
  const load = mock.load_files;
  const [first] = (await load({ paths: library })) as { file: object }[];
  const day = "/kutuphane/GPXer-2026-01-02.gpx";
  let open = true;
  // Açılışta kütüphanede yarım duran gün; sonra telefon yeniden yazar.
  mock.library_files = () => [...library, day];
  mock.load_files = async (a) => {
    const paths = a.paths as string[];
    const old = (await load({ paths: paths.filter((p) => !p.includes("GPXer-2026")) })) as unknown[];
    const file = { ...first.file, path: day, fileName: "GPXer-2026-01-02.gpx", name: open ? "Yarım gün" : "Biten gün", startPlace: "Ankara", open };
    return [...old, ...paths.filter((p) => p.includes("GPXer-2026")).map(() => ({ status: "ok", file }))];
  };
  await app.reload();
  await expect(app.getByText("Yarım gün").first()).toBeVisible();
  await emit(app, "watched-paths", ["/izlenen/GPXer-2026-01-02.gpx"]);
  await app.waitForTimeout(500);
  expect(tagged).toEqual([]);
  open = false;
  await emit(app, "watched-paths", ["/izlenen/GPXer-2026-01-02.gpx"]);
  await expect.poll(() => tagged).toEqual([day]);
  await expect(app.getByText("Biten gün").first()).toBeVisible();
});

test("kaydın yanıtı yazarken gelirse yazılan değer geri dönmez", async ({ app, mock }) => {
  const store = ruleStore(mock, [RULE]);
  const save = mock.update_tag_rules;
  mock.update_tag_rules = async (a) => {
    const r = save(a);
    await new Promise((ok) => setTimeout(ok, 40));
    return r;
  };
  await app.reload();
  await app.locator(".file-row").first().waitFor({ state: "attached" });
  await openRules(app);
  const text = app.getByLabel("Geçtiği yer");
  const tag = app.getByPlaceholder("ör. işe gidiş");
  // Her kutu değişiminde kayıt gider, yanıtı öbür kutuya yazarken gelir.
  for (let i = 0; i < 6; i++) {
    await tag.fill(`etiket ${i}`);
    await text.fill("");
    await text.pressSequentially(`yer ${i} uzunca bir ad`, { delay: 5 });
    await expect(text).toHaveValue(`yer ${i} uzunca bir ad`);
    await expect(tag).toHaveValue(`etiket ${i}`);
  }
  await app.keyboard.press("Escape");
  await expect.poll(() => store.rules.map((r) => [r.tag, r.text])).toEqual([["etiket 5", "yer 5 uzunca bir ad"]]);
});
