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
  `denemeler: ada`, `parmak`, `veri` ya da `yuk`. Hepsi: `gh workflow run ios.yml -f tur=hepsi`.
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
  `swiftc -typecheck -swift-version 5 -I <TrackerCore.swiftmodule klasörü> servis-stub.swift Hizmetler/{Transfer,PhoneSync,Folders,AppData,Archive,History,LogStore,DetailCache,LongRecords}.swift`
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
- `ios/TrackerCore`: arayüzsüz çekirdek. `GPXReader` + `Clean` arşiv dosyalarını
  okur ve temizler, `Passport` dönem toplamlarını çıkarır.
- `ios/GPXerTracker/GPXerTracker/Ekranlar`: `RootView` (harita + kart), `Nav`
  (hangi ekran açık), `PassportArt` (renkli kartlar ve çizimler), `Design`
  (ortak satırlar, `Rolling`/`Drawn` canlandırmaları).
- `ios/GPXerTracker/GPXerTracker/Hizmetler`: `Recorder` (kayıt), `Archive`
  (bilgisayardan gelen kayıtlar), `Transfer` ve `PhoneSync` (ortak klasör).

Telefon ve masaüstü, iCloud'daki tek "GPXer klasörü" ile konuşur: telefon günleri
`GPXer-telefon/` altına yazar (süren gün `gpxer:open="1"` ile), masaüstü izlerini
`GPXer-esitleme/kayitlar/` altına kopyalar.

## Son durum (27 Aralık 2026)

- Masaüstü **0.9.56**: yeni simge. **0.9.55**: sistem genelinde hata denetimi. Yarım güzergâh dökümü
  saklanmaz (`roads.rs`, `Cached.whole`), çevrimdışı karo adresi hatırlanır, okunamayan
  dosyanın sağlık izi silinmez. 0.9.54: telefonun süren gününü gün bitmeden alır.
- iPhone **0.19.3** (derleme 53): kullanıcı "geçen yıllarda bugündeki yolculuğa dokununca kart
  tüm ekranı kaplıyor, yarısı harita olsun, yolun tamamını göreyim" dedi: tam boydaki kartta
  yolu olan ekran (`Route.onMap`) açılınca kart yarıya iner, geri dönünce liste yine tam
  boydadır (`Nav.opened`). Günün dosyasına ulaşılamazsa haritada kaydın tamamı çizilir.
- iPhone **0.19.2** (derleme 52): 0.19.1'in ekranlarına bakınca: dar telefonda tarih satırı
  sığmayınca saat görünmüyordu (değer artık başlığın hizasında, `ItemRow.tall`). Arkadan
  dönüşte harita yalnızca kullanıcı eliyle taşıdıysa eski yerini alır, yoksa yeniden
  ortalanır (`Coordinator.leaving`).
- iPhone **0.19.1** (derleme 51): kullanıcının iki ekran görüntüsünden. (1) Günün Akışı'nda en
  üstteki saat kesikti: liste bölümün köşesini yuvarlak kesiyor; ilk ve son saat köşeye
  denk gelirse içeri alınır (`DayRulerView.clear`). (2) "Geçen Yıllarda Bugün" ve kayıt
  listeleri dosya adı gösteriyordu: artık nereden nereye (`TripName` çekirdekte, `RouteName`),
  altında tam tarih ve saatler; kullanıcının verdiği ad korunur, dosya adı kaydın ekranında
  "Dosya" satırında. (3) Görüntüde harita bulunduğu yeri değil, başka bir ülkeyi gösteriyordu: arkaya
  geçince kalkan harita, hiç ortalanmamışsa ya da o arada ekran değişmişse de eski yerini
  alıyordu (`MapStage.Left`). Nedenin onda da bu olduğu kesin değil. Deneme: `-uyut SANİYE`.
- iPhone **0.19.0** (derleme 50): kullanıcı "haritada mavi çizgiler çok kalın, ayarlardan
  inceltme, renk ve stil değiştirme ekle" dedi: Ayarlar > Harita Çizgileri (`LineLook`,
  `LineSettings`). Varsayılan kalınlık 5 → 3 (çok izde 2,5 → 1,5). Ekranlar artık renk değil
  `Paint`/`Size` verir. Kesikli iz `DashPath` (çekirdek) ile kare kare çizilir. Benzeticide
  ayar ekranı iki temada, kesikli ve noktalı iz haritada görüldü, düzgün; telefonda denenmedi.
  Noktalar soluk kaldığı için irileştirildi (yüklenmedi, sonraki sürümde). 0.18.5'ten sonra eklenen küçük yedek önlemi (`ham` klasörü) de bunun içinde.
- iPhone **0.18.5** (derleme 49): kullanıcının yedeği kapalıydı, parola istemedi: GPXer
  klasörü seçiliyse yedek kendiliğinden ve şifresiz yazılır (`OpenVault`,
  `GPXer-telefon-yedek/<kutu>/`, altı saatte bir). Kutunun adı `veri/yedeklenen-acik.json`'da
  durur: kayıtlar kaybolursa yeni kutu açılır, eskisinin üzerine yazılmaz. Geri yükleme
  kendiliğinden değil, Ayarlar'dan. Parolalı yedek (`Vault`) seçenek olarak durur.
  Kod Linux'ta uydurma veriyle uçtan uca denendi (yazma, yalnızca değişeni yazma, veri
  kaybı, yeni telefonda birleştirme, bozuk dosya, klasör değişimi): geçti. Benzeticide
  parolalı ve parolasız yedek yazılıp aynen geri döndü ("Kayıt ve veri"; önceki üç tur
  denemenin sırası, yavaş açılış ve 40 dk sınırı yüzünden kalmıştı).
  Kullanıcı gerçek telefonda doğruladı: "Son Yedek" doluyor, geri yükleme "Geri yüklendi"
  diyor. Kullanıcıya ayrıca TestFlight sürümlerinin 90 günde
  açılmaz olduğu söylendi (ayda bir kendiliğinden yükleme ya da App Store); karar vermedi.
- iPhone **0.18.4** (derleme 48): Geçmiş hafifletildi (günlükte 704 MB tutuyordu, bir kez
  öndeyken donup kapanmış). Sekmeye her girişte liste ve bütün izler yeniden hazırlanıyor,
  dört eski dizin bellekte kalıyordu: artık anahtar değişmedikçe hazırlanmaz (`Listed`),
  dizini yalnızca haritadaki katman tutar, bugünün izi ayrı çizgidir, iki renk tek katmanda
  (`Line.under`), küçük resimler satır görününce (`Thumbs`). `arsiv.json` çizgileri sıkı
  yazar (`PackedLines`; eski biçim okunur, bir kez çevrilir): 2.500 uydurma kayıtta (Linux)
  açılışta okuma 1 sn → 0,1 sn, tepe 150 → 53 MB. Telefonda ne kadar düştüğü ölçülmedi;
  yeni günlükte "yük:" satırındaki Geçmiş değeri 704 ile karşılaştırılır.
  Benzeticide (2.500 uydurma kayıt) Geçmiş 191 MB, yedi kez girip çıkınca 154 MB: birikmiyor.
- iPhone **0.18.3** (derleme 47): kullanıcı "yeni ilçeye girince bildirim geliyordu, artık
  gelmiyor" dedi. Algılama sağlam (onun gününde 14 giriş yakalandı); bilgisayardaki bütün
  kayıtların ilçeleri de "bilinen" sayıldığı için hiçbiri yeni çıkmıyordu. Bildirim artık
  yalnızca telefonun günlerine bakar (`AppData.phoneDistricts`, `veri/telefon-ilceleri.json`),
  bilgisayar kaydında olan ilçede önceki kaydın ayı yazar (`ArchiveRecord.last`). Uygulama
  açıkken de görünür (`Alerts.Front`). Telefonunda bildirim izninin açık olduğu bilinmiyor:
  kapalıysa Ayarlar'da yazar.
- iPhone **0.18.2** (derleme 46): kullanıcı "ara sokaklarda köşeleri kesiyor, düz çizgiyle
  dönüyor" dedi ve ham günlük gönderdi. Telefon her saniye ±8 m'lik düzgün konum vermiş;
  köşeyi biz kesiyorduk. Motorun payı araçta 3 m'ydi (`Engine.detail` artık 0,7), Geçmiş ve
  ay haritalarınınki 12 m'ydi (`simpleLines` artık 4; kaydın kendi ekranı `TrackDetail.lines`
  ile 2). Kaba yazılıp düzgün ilerleyen ölçüm yumuşatılmaz ve atılmaz (`Engine.jitter`).
  Onun gününde nokta sayısı 1,6 kat, yol uzunluğu %0,2 arttı, zikzak dönmedi (`CornerTests`).
  Bilgisayar kayıtları çok kayıtlı haritalarda 12 m'de kaldı: değişirse bütün dosyalar
  yeniden okunur. Çizginin yolun üstüne oturması ölçülmedi (yol verisi yok); GPS'in kendi
  hatası ±8 m sürer.
  "Kayıt ve veri" işi bu sürümde kaldı: ayrıntıya eklenen `lines` alanı denemenin
  yanlış dosyayı seçmesine yol açtı; uygulamanın değil denemenin eksiğiydi, düzeltildi.
- iPhone **0.18.1** (derleme 45): 0.18.0'ın tam denemesinde uygulama bir kez, ülke
  sınırları (`ulkeler.geojson`) okunurken kapandı (`Districts.init`). Dosya sağlam, Linux'ta
  60 eşzamanlı okumada yinelenmedi, neden **bulunmadı**; eksik nokta artık kapatmaz, okuma
  bir kez yinelenir.
- iPhone **0.18.0** (derleme 44): kullanıcı iki şey istedi: rakım ve hız grafiğinde
  parmakla gezip saatini görmek (`ProfileChart`; `TrackDetail.Sample.t`, `rule` 2:
  bilgisayar kayıtlarının ayrıntısı ekranı açılınca bir kez yeniden okunur) ve üstteki
  tarih seçicinin sadeleşmesi (`DayBar` yerine tek satırlık `DayHead`; içteki ekranın
  düğmeleri `headMenu` ile menüye girer). Benzeticide iki temada görüldü; parmakla
  gezinme yalnızca `-grafikSec YES` ile denendi, gerçek dokunuşla değil. 0.17.6'nın
  "Kayıt ve veri" işi süren gün 3 dk'da yazılmadığı için kalmıştı: iz okunmadan yakılan
  sıra (`Transfer.sendToday`) düzeltilince geçti. TestFlight işi "No simulator runtime
  version" derse makinenin eksiğidir: `rerun-failed-jobs`. Yükleme sırada kalırsa süren
  `iPhone` işi yer tutuyordur (aynı anda az sayıda Mac).
- iPhone **0.17.6** (derleme 43): kullanıcı ısınmayı "hareket halinde, arka planda 1 saat
  yol gidince" hissettiğini söyledi. O saatlerin günlüğünde işlemci yalnızca %1,2, ısı 2,
  saniyede bir GPS ölçümü, pil saatte ~%25 (telefonun bütün kullanımı). İşlemci değil;
  arkadayken Canlı Etkinlik 30 sn → 2 dk, iCloud'a gönderim 2-5 dk → 15 dk yapıldı.
  Isı 2 olunca `Recorder.hot`: GPS 10 m doğruluk, basınç ölçer kapalı, kart 5 dk, gönderim
  30 dk. Isı her değişince günlüğe "ısı N: …" yazılır. İşe yaradığı **doğrulanmadı**; asıl
  payın GPS'in kendisinde (ya da yanında açık navigasyonda) olması mümkün.
- iPhone **0.17.5** (derleme 42): ısınma ve sık kapanma sürüyor, neden **bulunmadı**.
  Kullanıcının günlüğü (0.17.2 öncesi): öndeyken 220-737 MB, hiç açılmayan saatlerde bile
  235-340 MB tutuluyor; hiç ekran açmayan süreç 50 MB. iOS'un arkada kapattığı sanılıyor.
  `LoadMeter.rest` arkada belleği geri verir ("arkaya geçti: X MB, sonra Y MB" notu),
  `SystemReport` MetricKit'in kapanış, takılma ve işlemci raporlarını ham günlüğe yazar
  (`Diagnosis`; adımlar TestFlight işinin `simgeler` dosyasıyla `atos -o … -offset` ile okunur).
  Arşivi okumak tek başına en çok ~120 MB (2.500 kayıt, Linux). `denemeler: yuk` işinin
  işlemci sayıları güvenilmez (tur tura %6-47; 0.17.2 karşılaştırmasında süreç hiç
  kapanmamıştı), bellek satırları (`BELLEK`) kullanılır.
  Benzeticide (0.17.5, 2.500 uydurma kayıt) hiçbir ekran 211 MB'ı geçmedi (en çok Yerler;
  Bugün 115), arkaya geçince de belirgin düşmedi: telefondaki 400-737 MB orada yinelenmiyor.
  Pasaport, Keşif ve Rekorlar 30 sn'de açılamadığından ölçülmemiş sayılır. `sample` yavaş
  makinede hiç sonuç vermedi.
  Sıradaki adım: kullanıcıdan bir günlük ham kayıt istemek, "sistem:", "takılma",
  "yük:" ve "arkaya geçti" satırlarına bakmak.
- iPhone **0.17.4** (derleme 41): tüneller çizilir (kullanıcının isteği: "tünelden geçtim,
  uygulama bunu öngöremez mi"). Araçtayken uydu kesilince iOS konumu hızsız, belirsizliği
  büyüyerek (149 m'ye dek) saniye saniye sürdürüyor; motor 65 m'den sonrasını atıyordu.
  Artık `Engine.inTunnel` biriktirir, çıkışta `joinTunnel` gerçek yere bağlar (`TunnelTests`).
  Çıkışla uyuşmazsa boşluk kalır. Onun gününde ~3,5 km'lik boşluk doldu; telefonun tahmini
  çıkışta ~850 m geride kaldığı için son parça düz çizgidir.
- iPhone **0.17.3** (derleme 40): kullanıcı "günlük kaydım epey bozuk" dedi, ekran
  görüntüsü ve ham günlük gönderdi. GPS hep en yüksek doğrulukta istenmiş, ama telefon
  birkaç dakika 40-670 m hatalı konum vermiş (sinyal kötü; motorun ya da uykunun suçu
  değil). Kaba noktalar çizgiye giriyordu: `Engine.isStray` atar, `smoothed` belirsizliğe
  göre genişler (`PrecisionTests`). Onun gününde zikzak gitti; o sokaklarda çizgi yine
  yoldan 30-60 m kayabilir, sinyalsiz yer kesik çizgi kalır. Gün içindeki "açıldı"
  notlarının çoğu o günkü TestFlight güncellemeleriyle aynı saatte. Bellek öndeyken
  400-670 MB, ısı 2: 0.17.2'den sonraki günlükte yeniden bakılmalı.
- iPhone **0.17.2** (derleme 39): kullanıcı "telefon çok ısınıyor ve kasıyor" dedi.
  Çekirdek hesaplar ucuz çıktı (en ağırı 2 ms); 0.17.0'dan beri Bugün'ün bütün listesi
  5 sn'de iki kez baştan kuruluyordu, ayrıldı (`DayStage`, `tick`, `Recorder.pace`).
  Nedenin bu olduğu telefonda doğrulanmadı. Sürerse Ayarlar'daki "Ekran Açıkken" ve
  "Arka Planda" yükü sorulur.
- iPhone **0.17.1** (derleme 38): süren kısa yolculuğun yazısı (`DayRuler`: son satır
  hep yazılır). 0.17.0'ın ekranları (Bugün, Dün, Ay, şehir yüzdeleri, açık temada
  açılış) benzeticide görüldü, düzgün; koyu tema işi yavaşlayan benzeticide takıldı.
- iPhone **0.17.0** (derleme 37): Bugün kartı günün tamamını gösterir ve `DayBar` ile
  gün/ay değiştirir (kullanıcının isteği: "ekstra detaya girmemem lazım, düne ve bir
  önceki aya dönebileyim"). `DayView()` süren gün, `DayView(day:)` geçmiş gün; akış
  arka planda çıkarılır (`collect`). Seçim `Nav.day` ve `Nav.month`. Benzeticide
  `-bak GÜN` ve `-bakAy AY`.
- iPhone **0.16.0** (derleme 36): il ve ilçe ilerlemesi (kullanıcının isteği:
  "İstanbul'un %20'si", uygulamayı yormadan). Hesap Keşif Haritası'nınkiyle aynı ve
  ortak (`Exploring`): ekran açılınca, arka planda, aynı anda bir kez; son yüzdeler
  `ilerleme.json`'da saklanır. Linux'ta 2.500 kayıt için ~0,15 sn. Payda ilin bütün
  yüzölçümüdür (orman ve göl dahil).
- iPhone **0.15.0** (derleme 35): açılış canlandırması (`Splash.swift`); beş HTML
  örnekten "4 Konan nokta" seçildi. Ayrı pencere, yalnızca soğuk açılışta, Core
  Animation ile. Face ID açıksa kilit geçilince oynar. Benzeticide `-acilisAn 1.08`
  o anda dondurur (`acilis-*` ekranları).
- iPhone **0.14.1** (derleme 34): yeni simge "Meridyen, gece" (kullanıcı 12 sade
  adaydan seçti; süslü üç boyutluları beğenmedi, **sade ama modern** istiyor). Kaynağı
  `assets/icon.svg`; telefon ve saatte aynı şekil köşesiz zeminde, tek renkli hâli
  `icon-tek-renk.png`. Açılış canlandırması 0.15.0'da.
- iPhone **0.14.0** (derleme 33): Günün Akışı saat cetveli oldu (beş HTML örnekten
  "2 Cetvel" seçildi): `DayRuler` (çekirdek), `DayRulerView`. Yazısı sığmayan kısa
  yolculuğun çubuğuna dokunulur. Bugün sekmesindeki son dört satır eski biçimde.
  Benzeticide iki temada da düzgün; kesilen son saat yazısı 0.14.1'de düzeltildi.
- iPhone **0.13.2** (derleme 32): 0.10.10'dan sonra da evde ~200 m'lik gidiş-dönüş
  çizgisi kalıyordu (kullanıcının ekran görüntüsü). Uyanık GPS bina içinde kayıp geri
  geliyor, hızı da bildirildiği için yürüyüş sanılıyor. `Engine.outing`: 300 m içinde
  kalıp aynı yere dönen çıkışta algılayıcının gördüğü hareket (`reach`) o yola
  yetmiyorsa çıkış geri alınır. Sınama: `testDriftAtHomeLeavesNoSpike`,
  `testShortErrandIsKept`. Hareket izni kapalıysa çalışmaz; evde durmadan yürünürken
  kayarsa ayırt edilemez. Sürerse o günün ham günlüğü istenir.
- iPhone **0.13.1** (derleme 31): 0.13.0'ın kesilen satırları ve Rekorlar haritasının
  ortalanması. `testBasiliTut`'un takılması benzeticidendir (SimMetalHost çöküyor,
  eski sürümde de yinelendi); uygulamada araştırılmaz.
- iPhone **0.13.0** (derleme 30): kullanıcının üçüncü seçimi (4, 6): Rekorlar
  (`Bests`, `BestsView`) ve Yollarım (`Road`, `RoadsView`). Saat ve rakım için
  dosyalar bir kez okunur (`Trace`, `Traces`): Yollarım yalnızca birden çok ile
  değen uzun kayıtları, Rekorlar hepsini okur. Hesap değişirse `Trace.rule` artar.
- iPhone **0.12.2** (derleme 29): aynı denetim. Ağır ekranlar `History.past`
  (geçmiş gün değişince), ötekiler `History.edition` ile yenilenir; harita anahtarları
  ad ve konumu da içerir (`MapStage`, `DayView`). `Engine.forget` süzgeçte bekleyen
  noktayı da düşürür. Yedek klasörü ve çağrıyla kesilen ses kaydı telefonda denenmedi.
- iPhone **0.12.1** (derleme 28): 0.12.0'ın küçük düzeltmeleri. Açık temada ayar
  düğmesinin camı bazı benzetici görüntülerinde çizgili çıkıyor, aynı kodla
  ötekilerde düzgün; benzetici hatası olabilir, telefonda görülürse bakılmalı.
  Yavaş benzeticide Pasaport'un **ilk** açılışı 18-27 sn boş kalıyor (uygulama %0-4
  işlemci: ilk uydu görüntüsünü bekliyor), sonrakiler 2-5 sn; hızlı turda 1,4 sn.
  Açık tema işi iki kez bunun ardından dondu. Telefonda yavaşlık bildirilirse bakılmalı.
- iPhone **0.12.0** (derleme 27): kullanıcının ikinci seçimi (3, 4, 5): Şehirlerim
  (`City`), Keşif Haritası (`Explored`, `FogRenderer`), Uçuşlarım (`Flight`).
  Aylar süren dosyaların günleri `LongRecords` ile bir kez okunup saklanır.
- iPhone **0.11.1** (derleme 26): fotoğraflardan geçmiş (`PhotoDay` çekirdekte,
  `PhotoLife` ve `PhotosView`). Kullanıcı açmadıkça çalışmaz, yalnızca ilgili ekran
  açılınca bakar, toplamlara katılmaz.
- iPhone **0.11.0** (derleme 25): kullanıcı geçmiş özelliklerinden üçünü seçti:
  "Buraya ne zaman geldim?" (`Spot`, `SpotView`; haritada basılı tutunca), "İlkler"
  (`First`, `FirstsView`) ve 0.11.1'deki fotoğraflardan geçmiş. Yol tarifi türü
  özellikler (arabam nerede, kaçta varırım) istenmiyor.
- iPhone **0.10.10** (derleme 24): 0.10.6'dan beri uykuda gelen ağ konumları
  (`hidesMark`) GPS'i sık uyandırıyor ve evde dururken zikzak çizdiriyordu
  (kullanıcının ekran görüntüsü; benzetimde yinelendi). `Engine.asleep`: uykudaki
  konum ize girmez, yalnızca GPS'i uyandırır; hızsız konumla yola çıkış için daha
  çok kanıt istenir. Sınama: `testNetworkFixesWhileResting`.
- iPhone **0.10.9** (derleme 23): Ayarlar'da Pasaport'a bilgisayar kayıtlarını
  katma anahtarı (`Archive.inPassport`). 0.10.8 ayrıca yüklenmedi, bunun içinde.
- iPhone **0.10.8** (derleme 22): kullanıcı "En Uzun Gün 849 km gösteriyor, data
  inince 810'a düşüyor" dedi. `Passport.distinct` en uzun tek kaydı seçiyordu:
  sabah + akşam (849) varken bütün günün dosyası (810) okununca toplam düşüyordu.
  Artık en uzun toplam alınır (`dayNeverShrinks`). Nedenin onda da bu olduğu
  uydurma veriyle bulundu, dosyaları görülmedi; sürerse ekran görüntüsü istenir.
- iPhone **0.10.7** (derleme 21): Island'ın küçük hâlinde sol boşluk düzeltildi.
- iPhone **0.10.6** (derleme 20): `CLBackgroundActivitySession`'ın konum işareti
  Island'ın ortasını kaplıyor, kart kenara düşüyordu (kullanıcının ekran
  görüntüsüyle doğrulandı; benzetici bunu göstermez). "Her Zaman" izninde oturum
  kaldırıldı (`Recorder.hidesMark`), uykuda 100 m ve süzgeçsiz çalışır. Kullanıcı
  telefonu yeniden başlatınca düzeldiğini söyledi. **İzlenecek:** arka planda kayıt
  kesiliyor mu, pil? Kesilirse Ayarlar'da "Konum İşaretini Gizle" kapatılır.
- iPhone **0.10.5** (derleme 19): kart uygulama açılır açılmaz başlar, bir saat
  durunca kalkmaz; durumu Ayarlar'da yazar (`LiveTrip.status`).
- iPhone **0.10.4** (derleme 18): Pasaport'ta En Uzun Gün, çok günlük dosyanın
  tamamını açıyordu. Artık `Route.opening(gün)` toplamların kaynağını
  (`Passport.sources`) kullanır, çok günlük kayıtta tek gün `RecordDayView` ile açılır.
- iPhone **0.10.3** (derleme 17): Canlı Etkinlik `Canvas` ile çizilince içi boş
  kalıyordu; 0.10.2'den beri yalnızca `Shape`. Benzeticide üç hâl de dolu görüldü
  (küçük hâl ana ekrana dönünce 15 sn'den geç geliyor). Kullanıcı 0.10.3'ten sonra
  "Island büyümüyor" dedi: kısa dokunuş mu, basılı tutma mı, bilinmiyor.
  Yalnız bu deneme için gönderi notu: `denemeler: ada`. Süren denemeyi iptal
  etmeden yüklemek için TestFlight işi elle başlatılır (`workflow_dispatch`),
  notlar `[skip ci]` ile gider.
- iPhone **0.10.1** (derleme 15): bilgisayardaki bütün kayıtlar açıkken harita ve
  liste kasıyordu. İzler artık `TrackIndex` ile kare kare çizilir, Geçmiş listesi
  arka planda hazırlanır. `testHarita` 2.500 uydurma kayıtla haritada gezinir,
  yeni ve eski çizimi (`-eskiCizim YES`) karşılaştırır (`FrameMeter`).
  **Dikkat:** 0.12.0'a dek bu ölçüm okyanusun üstünde yapılmış (uzak kayıt haritayı
  oraya ortalıyordu), sonuçları iz çizimini göstermez. Ölçüm İstanbul'un şehir
  sayfasına taşındı; `harita-*-bas` ve `harita-*` resimlerinde iz görünmeli.
  Benzetici boş denizde de ~10 kare/sn verir: kare sayısı izlerin yükünü ayırt etmez.
  Çekirdekte ölçüldü (2.500 iz, 1 milyon nokta, Linux, hızlı derleme): `TrackIndex`
  harita karesi başına ortalama 0,4-3,8 ms, en çok 20 ms, en çok ~4.700 nokta; boyama
  süresi dahil değil. `testBasiliTut`'ta ilk basış bir kez kaçtı (dört turda bir).
- iPhone **0.10.0** (derleme 14): Canlı Etkinlik yeniden çizildi (kullanıcının
  13 örnekten seçtiği "yan yana"): Island'da günün kilometresi, kilit ekranında
  yükselen çizgi ve saat çubukları (`DayChart`, `Widget/LiveArt.swift`). Parmak
  işindeki `testAda` üç hâlin resmini çeker (`-canliOrnek YES`, uydurma gün).
- iPhone **0.9.0** (derleme 13) TestFlight'a gönderildi: çubuğa dek küçülen kart
  (çubuk hiç kaybolmaz), gün/kayıt/ay ayrıntıları, haritadan açılan Ayarlar.
  Parmak denemesi (`ios/deneme/parmak`) kartı gerçek dokunuşla çekti ve geçti;
  "açar açmaz çek" bölümü üç açılışın birinde araç ölçeği yanlış verdiği için
  sonuçsuz kaldı. Açık temada küçülmüş karta sonradan bakıldı, düzgün.
- iPhone **0.8.1** (derleme 12). 0.8.0 ile gelenler: olanaksız
  günlerin ayıklanması, kapalı kartta gezinme çubuğu, günün kartı, Geçmiş'te iz
  resimleri, yılın günleri. 0.8.1 ile gelenler: düzgün dünya haritası, okyanusta
  görünen hatalı noktaların ayıklanması, kısa çekişle kapanan kart,
  iPhone/Bilgisayar ayrımı ve bilgisayar kayıtlarını gizleme, canlanan sayılar.
- 0.8.1'in bütün benzetici denemeleri geçti. Kartın kapanması parmakla değil
  komutla denendi (`-cek YES`).
- Açık temada Geziler ekranının bir görüntüsünde kartın üstünde noktalı bozulma
  vardı (`light-geziler`); benzeticinin çizim hatası olabilir, kesin değil.
  Yeniden görülürse araştırılmalı.

### Kullanıcıdan beklenen

- 0.19.1'de kayıt adları (nereden nereye) anlaşılır mı? Harita açılışta yanlış yerde kalıyor mu?
- 0.19.0'da çizgi kalınlığı iyi mi, kesikli/noktalı stilde harita akıcı mı?
- TestFlight'a ayda bir kendiliğinden yükleme kurulsun mu? (Soruldu, yanıt yok.)
- 0.18.4'te Geçmiş daha akıcı mı? Bir günlük ham kayıt (Geçmiş'in belleği).
- 0.18.3'te telefonla ilk kez girilen ilçede bildirim geliyor mu?
- 0.18.2'de ara sokak köşeleri düzeldi mi? Sürerse hangi ekranda (Bugün, geçmiş gün, Geçmiş)?
- 0.18.0'da grafikte parmakla gezmek rahat mı, liste kaydırmayı bozuyor mu? Yeni başlık iyi mi?
- 0.17.6'da uzun yolda ısınma azaldı mı? Bir günlük ham kayıt ("ısı", "sistem:", "takılma").
- Bugün'de akışın yeri ve gün/ay geçişi rahat mı? Konum Kaydı anahtarının sona inmesi sorun mu?
- Şehirlerim'deki yüzdeler inandırıcı mı, çok mu düşük kalıyor?
- Açılış canlandırması akıcı mı, nokta haritadaki yere tam konuyor mu?
- Yollarım'da sayılar ve süreler inandırıcı mı? Rekorlar'da yanlış yer ya da
  rakım var mı, ilk okuma telefonu yoruyor mu?
- Keşif haritası akıcı mı, yüzdeler inandırıcı mı? Uçuşlarda eksik ya da uydurma var mı?
- "Fotoğraflardan" yanlış gün gösteriyor mu, kaç yeni gün buldu?
- 0.13.2'de evde dururken çizgi bitti mi, kısa yürüyüşler (bakkal) silinmiyor mu? Pil?
- Günün Akışı'nın saat cetveli okunaklı mı? Kısa yolculuğa dokunmak kolay mı?
- 0.10.9'da En Uzun Gün'ün kilometresi artık sabit mi?
- 0.10.6'dan beri kayıt arka planda kesintisiz mi, pil nasıl?
- Bilgisayardaki bütün kayıtlar açıkken harita artık akıcı mı?
- Yeni Canlı Etkinlik gerçek telefonda okunaklı mı, ortalama ona doğru geliyor mu?
- Kısa çekişle küçülme (`Nav.edge`, `Nav.resized`) gerçek telefonda rahat mı,
  uygulama açılır açılmaz da tutuyor mu?
- 27 Haziran 2017'deki 33.000 km düzeldi mi? Dosya görülmedi, neden tahmindi.
- Pasaport haritasında okyanustaki ve Amerika'daki hatalı noktalar gitti mi?
- Süren gün bilgisayara gerçekten birkaç dakikada geliyor mu?

### Yapılabilecekler (istenmedi, sorulmadan başlanmaz)

- Yıl özeti, kendiliğinden geziler, hayatım haritada, yaşadığım yerler, yılları
  karşılaştırma, harita posteri, geçmişte bugün, boş günleri elle doldurma
  (önerildi, seçilmedi).
  Yol tarifi türü özellikler istenmiyor.
- Nisan 2027'den önce Xcode 27 / iOS 27 SDK'ya geçiş (Apple zorunlu tutuyor).
