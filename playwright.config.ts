import { defineConfig } from "@playwright/test";

/** Uçtan uca arayüz testleri: derlenmiş arayüz (dist) sahte arka uçla açılır.
 * Önce `npm run build`. */
export default defineConfig({
  testDir: "e2e",
  timeout: 60_000,
  // Her test kendi sayfasıyla açılır: aynı dosyadakiler de paralel koşar.
  fullyParallel: true,
  retries: 0,
  // CI'da başarısızlıklar GitHub'da doğrudan not olarak da görünür.
  reporter: process.env.CI ? [["list"], ["github"]] : "list",
  use: {
    baseURL: "http://localhost:4183",
    viewport: { width: 1440, height: 900 },
    locale: "tr-TR",
    timezoneId: "Europe/Istanbul",
    screenshot: "only-on-failure",
    // CI'da iz dosyası saklanmıyor; kaydı yalnızca testleri yavaşlatır.
    trace: process.env.CI ? "off" : "retain-on-failure",
    launchOptions: {
      executablePath: process.env.PW_CHROMIUM || undefined,
      // Harita WebGL ister; ekran kartı olmayan makinede yazılımsal çizim.
      args: ["--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"],
    },
  },
  webServer: {
    command: "npx vite preview --port 4183 --strictPort",
    url: "http://localhost:4183",
    reuseExistingServer: !process.env.CI,
  },
});
