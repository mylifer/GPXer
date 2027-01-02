# GPXer: geliştirmeye devam notları

GPX görüntüleyici/arşiv masaüstü uygulaması (Tauri 2, React 19, TypeScript, Rust)
ve ona eşlik eden iPhone konum izleyicisi (`ios/`, SwiftUI; widget ve Apple Watch).
Kod, arayüz, yorumlar ve sürüm notları **Türkçedir**.

## Kullanıcıyla çalışma biçimi

- Türkçe, **kısa** ve sade yaz. Uzun metin ve seçenek listesi verme.
- Ne gerekiyorsa kendin karar ver ve yap; onay için durma.
- Hazır olanı bekletmeden yayınla, yeni istekler sonraki sürüme kalsın.
- **TestFlight'a her zaman sormadan, doğrudan yükle** (kullanıcının açık isteği).
  Uzun benzetici denemeleri yüklemeyi bekletmez; arkadan izlenir, çıkan hata
  sonraki sürümde düzeltilir.
- **Telefonda performans her şeyden önce gelir.** Bir kez telefonu kasmıştı,
  bir daha olmamalı. Kurallar: `ios/TASARIM.md`, "Hız".
- Tasarım örnekleri çizim ya da tuval olarak değil, **HTML sayfası** olarak verilir:
  telefonda ekran nasıl görünecekse (durum çubuğu, harita, kart, alt çubuk) birebir öyle.
- Görsel yön: Apple'ın Arkadaş Bul düzeni, Flighty'nin pasaportu (yalnızca
  esin; marka ve görselleri kopyalanmaz). Tutarsız yazı boyutu ve "yapay zekâ
  işi" görünüm istenmez. Pasaport ekranı beğenildi.

## Değişmez kurallar

- Depo **herkese açık**. Gerçek konum, iz, gezi, ekran görüntüsü, ad, e-posta ve
  anahtar asla gönderilmez; testler uydurma veriyle yazılır. Göndermeden önce:
  `git diff --cached | grep -E '^\+' | grep -E '[0-9]{2}\.[0-9]{4,}'`
- Konum telefondan çıkmaz: çevrimiçi adres sorgusu yok, veri uygulamanın içinde.
- Anahtarlar yalnızca GitHub gizli değişkenlerindedir.
- Arşiv dosyaları (kullanıcının GPX'leri) değiştirilmez.
- Çekme isteği istenmedikçe açılmaz.

## Yayın

Dal: `claude/gpx-file-viewer-da4btd` (varsayılan dal). Başka hesapla ya da dalla
çalışılsa da yayın yalnızca bu dala gönderilince çıkar.

- **Masaüstü:** sürüm numarası değişip gönderilince kendiliğinden yayımlanır.
  Yerleri: `package.json`, `package-lock.json` (iki yerde), `src-tauri/Cargo.toml`,
  `src-tauri/tauri.conf.json`, `Cargo.lock`.
- **iPhone:** `ios/SURUM.md` değişip gönderilince TestFlight'a yüklenir. Önce
  `project.pbxproj` içinde `MARKETING_VERSION` ve `CURRENT_PROJECT_VERSION`
  (hepsi) artırılır. Sıra: kodu SURUM.md'siz gönder → `Derleme` ve `Kayıt
  motoru` geçince (yaklaşık 10 dk) SURUM.md'yi gönder → kendiliğinden başlayan
  "Kayıt ve veri" denemesine arkadan bak.
- `ios/**` altına her gönderme süren derlemeyi iptal eder: toplu gönder.
- **Uzun benzetici denemeleri her gönderide çalışmaz** (kullanıcının onayı, 27 Aralık
  2026): bütün projeler aynı 5 Mac'i paylaşıyor, bu denemeler ötekileri saatlerce
  bekletiyordu. Gönderide `Derleme` ve `Kayıt motoru`; yeni sürümde "Kayıt ve veri";
  her gece 05.17'de `ios/` değiştiyse hepsi (`ios-denemeler.yml`). Sabahki sonuca
  oturum başında bakılır, çıkan hata sonraki sürümde düzeltilir.
- Ara turda bir deneme gerçekten gerekiyorsa gönderi notuna başlığın altında, ayrı
  satırda yazılır: `denemeler: gun kapali` (yalnızca o ekranlar, adları temasız),
  `denemeler: ada`, `parmak`, `veri` ya da `yuk` (`yuk bellek`: ekranların belleği, `yuk okuma`: GPX okuma, 5 dk). Ekran adlarının yanına `+takvim` (takvimde parmakla gün seçme) ya da `+saat` (Saat Kaydırıcısı) eklenir. Hepsi: `gh workflow run ios.yml -f tur=hepsi`.
- Yayımlanmış sürümler (Releases) silinip değiştirilmez.

## Denetimler

```sh
npx vitest run                          # masaüstü birim testleri
npm run build && npx playwright test --trace off --workers=2
CARGO_INCREMENTAL=0 CARGO_PROFILE_DEV_DEBUG=0 CARGO_PROFILE_TEST_DEBUG=0 cargo test --workspace
cd ios/TrackerCore && swift test        # iPhone kayıt motoru (Linux'ta da çalışır)
swiftc -parse ios/GPXerTracker/GPXerTracker/*/*.swift   # SwiftUI Linux'ta yalnızca ayrıştırılır
sh ios/deneme/tasarim.sh                # tasarım kuralları
```

Bulut ortamında disk azdır: Rust derlemesi yukarıdaki değişkenlerle yapılır.
SwiftUI'ın gerçek derlemesi GitHub'daki `iPhone` işindedir. `ios/deneme/araclar/`:

- `swift-indir.py`: Linux'a Swift kurar.
- `servis-stub.swift`: `Hizmetler/` dosyalarını Linux'ta tür denetiminden geçirir:
  `swiftc -typecheck -swift-version 5 -I <TrackerCore.swiftmodule klasörü> servis-stub.swift Hizmetler/{Transfer,PhoneSync,Folders,AppData,Archive,History,LogStore,DetailCache,LongRecords,Roads}.swift`
- `hazirla.sh`: GitHub işlerinde benzeticiyi derlemeyle aynı anda açar, uygulamayı kurar.
- `../parmak/`: kartı gerçek dokunuşla çeken deneme (XCUITest) ve kaydını kare kare dizen araç.
- `cokme.py`: benzeticide oluşan çökme raporunun özetini iş günlüğüne yazar.
- `derle.sh`: son gönderinin derlemesini bekler, hataları yazar (`gh` ister).
- `ekranlar.sh`, `sayfa.py`: benzetici ekranlarını iş günlüğünden çıkarıp yan yana dizer.

Benzeticide ilk açılış bazen boş ekran verir ya da `simctl` takılır; ikinci
çekime (`-2`) bakılır, takılırsa iş yeniden çalıştırılır.

## Nerede ne var

- `README.md`: masaüstü özellikleri ve yapısı. `ios/README.md`: izleyicinin
  çalışması, TestFlight, saha denemesi. `ios/TASARIM.md`: ekran kuralları.
- `crates/gpx-core`: GPX okuma, istatistik, GPS temizliği. `src-tauri/src/phone.rs`,
  `sync.rs`: telefonla ortak klasör.
- `ios/TrackerCore`: arayüzsüz çekirdek. `GPXReader` (`GPXScan`) + `Clean` arşiv dosyalarını
  okur ve temizler, `Passport` dönem toplamlarını çıkarır.
- `ios/GPXerTracker/GPXerTracker/Ekranlar`: `RootView` (harita + kart), `Nav`
  (hangi ekran açık), `PassportArt` (renkli kartlar ve çizimler), `Design`
  (ortak satırlar, `Rolling`/`Drawn` canlandırmaları).
- `ios/GPXerTracker/GPXerTracker/Veri/yollar.bin`: Türkiye'nin araç ve yaya yolları (64 MB, Overture/OpenStreetMap);
  `ios/deneme/araclar/yollar.py` üretir. Çekirdekte `RoadNet` okur, `RoadMatcher` çizgiyi yola oturtur,
  `RoadGround` çizginin altına çizilecek yolları verir (Apple'ın haritasında yeni yol olmayabilir).
- `ios/GPXerTracker/GPXerTracker/Hizmetler`: `Recorder` (kayıt), `Archive`
  (bilgisayardan gelen kayıtlar), `Transfer` ve `PhoneSync` (ortak klasör).

Telefon ve masaüstü, iCloud'daki tek "GPXer klasörü" ile konuşur: telefon günleri
`GPXer-telefon/` altına yazar (süren gün `gpxer:open="1"` ile), masaüstü izlerini
`GPXer-esitleme/kayitlar/` altına kopyalar.

## Devir teslim (bütün yapay zekâ araçları için)

Bu projede farklı zamanlarda farklı araçlar çalışır (Claude, Codex, Antigravity).
Ortak hafıza sohbetler değil, bu depodur.

- **Başlarken:** depoyu güncelle, `DURUM.md`'yi ve son commit'leri oku. Not kodla
  çelişirse koda güven ve notu düzelt.
- **İş bitince ya da yarım kalınca**, son yanıttan önce `DURUM.md`'yi güncelle: şu anki
  durum, yarım kalanlar, denenip işe yaramayanlar, kullanıcının kararları ve nedenleri,
  sıradaki adım. Kullanıcıdan hatırlatma ya da onay bekleme.
- `DURUM.md` değişiklik listesi değildir, onu git tutar. En üstte güncel durum durur;
  eskiyen ayrıntı kısaltılır ya da silinir (git geçmişinde kalır).
- Kalıcı kurallar `DURUM.md`'ye değil bu dosyaya yazılır.
- Not, kodla aynı commit'te gider. Yalnızca not değiştiyse başlığa `[skip ci]` yazılır.
- Depo **herkese açık**: şifre, anahtar, gerçek kişisel veri (ad, e-posta, konum, tutar) yazılmaz.
- `.devir/denetle.sh` bunu kendiliğinden denetler: kod değişip not güncellenmediyse
  işi bitirmeden seni bir kez geri gönderir. Kaldırma, devre dışı bırakma.
