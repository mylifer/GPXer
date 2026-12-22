import { expect, test } from "./app";

test("takvime aktarma: görünen kayıtlar ve geziler .ics dosyasına yazılır", async ({ app, mock }) => {
  let ics = "";
  let savedAs = "";
  mock.pick_save_path = (a) => (savedAs = `/Belgeler/${a.defaultName}`);
  mock.write_text_file = (a) => {
    ics = a.contents as string;
    return null;
  };
  await app.keyboard.press("Control+k");
  await app.locator(".palette input").fill("Takvime aktar");
  await app.keyboard.press("Enter");
  await expect.poll(() => ics).toContain("BEGIN:VCALENDAR");
  expect(savedAs).toBe("/Belgeler/gpxer-takvim.ics");
  const flat = ics.replace(/\r\n /g, "");
  expect(flat.match(/BEGIN:VEVENT/g)!.length).toBeGreaterThanOrEqual(6);
  expect(flat).toContain("SUMMARY:🚗 İstanbul → Ankara");
  expect(flat).toContain("DTSTART:20230501T060000Z");
  await expect(app.locator(".toast")).toContainText("takvim dosyasına aktarıldı");
});
