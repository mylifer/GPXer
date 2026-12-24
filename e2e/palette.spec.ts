import { expect, test } from "./app";

test("palet: duran fare seçimi değiştirmez, yazıp hemen Enter ilk sonucu açar", async ({ app }) => {
  await app.mouse.move(640, 330);
  await app.keyboard.press("Control+k");
  const active = app.locator(".palette li.active");
  await expect(active).toHaveCount(1);
  const first = await app.locator(".palette li").first().innerText();
  await expect(active).toHaveText(first.replace(/\n/g, ""));
  await app.locator(".palette input").fill("kayıt");
  await expect(app.locator(".palette li").first()).toHaveClass(/active/);
  await app.mouse.move(640, 300, { steps: 5 });
  await expect(app.locator(".palette li").first()).not.toHaveClass(/active/);
  // Yazma ve Enter aynı anda: önceki seçim numarası kullanılmamalı.
  await app.locator(".palette input").evaluate((el: HTMLInputElement) => {
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")!.set!.call(el, "Ayarlar");
    el.dispatchEvent(new Event("input", { bubbles: true }));
    el.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true, cancelable: true }));
  });
  await expect(app.getByRole("dialog", { name: "Ayarlar" })).toBeVisible();
});
