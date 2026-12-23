# GPXer Tracker (iPhone)

Telefon cepteyken iz kaydeden iPhone uygulaması ve Apple Watch eşi. Konum
telefondan çıkmaz: ilçe, havalimanı ve yer adları cihazdaki veriden bulunur.

| Özellik | Nasıl |
| --- | --- |
| Masaüstüne aktarma | Biten günün GPX'i gece yarısından sonra seçilen iCloud Drive klasörüne yazılır; masaüstü GPXer o klasörü izler. Süren gün yazılmaz, çünkü masaüstü büyüyen dosyayı yeni kayıt sayar. |
| Kayıt güvencesi | Uygulama 45 dakika ses vermezse, kayıt kapalı unutulursa, izin değişirse ya da disk dolarsa bildirim. "Sustu" bildirimi önceden kurulup ertelenir; uygulama ölse de çalar. |
| Gün akışı | Duruş → yolculuk → duruş. Duruşa dokununca ad, yolculuğa dokununca ulaşım türü değişir. |
| Not | Yazı ya da ses. GPX'te `<wpt>`; ses dosyası aynı klasördeki `notlar/` içinde. |
| Fotoğraf | O gün çekilenler: konumu olan yerine, olmayan saatine göre ize konur. GPX'e yazılmaz. |
| Yeni ilçe | İlk kez girilen ilçede bildirim. Sınırlar masaüstünün `tr-ilceler.geojson` dosyasıdır. |
| Arşiv | Seçilen klasördeki GPX'ler bir kez okunur, 12 m'ye sadeleştirilip saklanır; sonra internet gerekmez (harita zemini dışında). |
| Uçuş | İki uca 10 km'den yakın havalimanı akışta ve GPX'in `<desc>` alanında yazar. |
| Gizlilik | Face ID kilidi; gizli yerlerin çevresi (en az 300 m) paylaşılan dosyadan çıkarılabilir. |
| Widget | Bugünkü mesafe ve kaydın durumu; ana ekran ve kilit ekranı. |
| Apple Watch | Yürüyüş, koşu, bisiklet antrenmanı (Sağlık'a yazılır); nabız telefondaki ize işlenir. |

## Nasıl çalışır?

**Ham veri kaynaktır, iz ondan üretilir.** Her ölçüm, hareket bildirimi ve
dakikalık pil düzeyi olduğu gibi `ham/ham-YYYY-AA-GG.jsonl` dosyasına (UTC
günü) yazılır. GPX bu günlüğün yeniden oynatılmasıyla çıkar; bu yüzden
algoritma düzeltilince eski günler de düzelir.

**Dururken iz tek noktadır.** Durulduğu anlaşılınca (hareket algılayıcı ve
konumların yayılımı) yer, ölçümlerin ağırlıklı ortalamasına sabitlenir. GPX'e
yalnızca varış ve ayrılış noktası, aynı koordinatla yazılır. Duruş, ancak
gerçekten *ilerlenince* biter: uzağa sıçrayan ölçüm yetmez, ölçümlerin aynı
yöne, makul hızla ve sıçramadan gitmesi gerekir. Durmadan hemen önceki
90 saniye bekletilir; o arada başlayan titreme geriye dönük silinir.

**GPS yalnızca gerekince çalışır.** Dururken doğruluk 3 km'ye indirilir (konum
servisi kapanmaz, uygulama uyutulmaz). Yürüyüş/araç bildirimi, 100 m'lik
çitten çıkış ya da sistemin kaba konumu GPS'i uyandırır.

**Boşluğun nedeni yazılır:** sinyal yok (metro, tünel), uçuş, uygulama kapalı.
Uçuş; hız ve GPS yüksekliğiyle tanınır, basınç ölçer kabinde kullanılmaz.

- `TrackerCore/`: motor, günlük, GPX yazıcısı. Yalnızca Foundation; Linux'ta
  da sınanır: `swift test -c release -Xswiftc -enable-testing`
  (`SEEDS=300` daha çok senaryo dener).
  Gün akışı, ilçe, gizlilik ve GPX okuma da buradadır.
- `GPXerTracker/GPXerTracker/`: uygulama. `Hizmetler/` donanımı ve dosyaları,
  `Ekranlar/` arayüzü tutar; iz kararı vermezler.
- `GPXerTracker/Widget/` ve `GPXerTracker/Saat/`: widget ve Apple Watch uygulaması.
- `deneme/sahte-gun.py`: benzetici için uydurma gün.

Havalimanları [airportsdata](https://github.com/mborsetti/airportsdata)'dan
(MIT, © Mike Borsetti).

## Başarı ölçütleri

Benzetimdeki sonuçlar yalnızca motorun mantığını sınar. Asıl ölçütler telefonda:

| Ölçüt | Hedef |
| --- | --- |
| Durulan yerde üretilen iz | 0 m |
| Durağın gerçek yere uzaklığı | 25 m'den az |
| Bilinen bir yolun mesafe hatası | %2'den az |
| Kaçan ayrılış | hiç |
| Yola çıkışın geç fark edilmesi | 90 sn'den az |
| Uygulamanın gün içinde sessiz kaldığı süre | 5 dk'dan az |
| Pil (tipik gün, iPhone'un Pil ekranı) | günde %8'den az |

## TestFlight

`ios/SURUM.md` değişip gönderilince `.github/workflows/testflight.yml` uygulamayı
arşivler, imzalar ve yükler. Bir kez hazırlanması gerekenler:

1. [Identifiers](https://developer.apple.com/account/resources/identifiers/list) →
   **+** → App IDs → App → *Explicit* `com.mylifer.gpxer.tracker`.
2. [App Store Connect → Apps](https://appstoreconnect.apple.com/apps) → **+** →
   New App → iOS, bu kimlik. Ad App Store'da benzersiz olmalıdır; telefondaki adı
   etkilemez.
3. [Integrations → Team Keys](https://appstoreconnect.apple.com/access/integrations/api) →
   **+** → yetki **Admin** (imzalama daha azını kabul etmiyor). `.p8` dosyası yalnızca
   bir kez indirilebilir.
4. [Depo gizlileri](https://github.com/mylifer/GPXer/settings/secrets/actions):
   `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY` (`.p8` dosyasının bütün metni),
   `APPLE_TEAM_ID` ([Membership](https://developer.apple.com/account#MembershipDetailsCard)).
5. Uygulamanın **TestFlight** sekmesi → Internal Testing → **+** → grup açın,
   *Enable automatic distribution* açık kalsın, kendinizi ekleyin.

## Kurulum (Mac, TestFlight olmadan)

1. `GPXerTracker/GPXerTracker.xcodeproj` dosyasını Xcode'la açın.
2. Soldan **GPXerTracker** projesi → **Signing & Capabilities** → **Team**:
   geliştirici hesabınız. Aynısını **GPXerWidget** ve **GPXerSaat** için de yapın;
   App Group ve HealthKit yetkilerini Xcode kendisi kaydeder. Saat uygulaması için
   Xcode → Settings → Components'ta **watchOS** kurulu olmalıdır
   (`xcodebuild -downloadPlatform watchOS`).
3. iPhone'u kabloyla bağlayın. Telefonda **Ayarlar → Gizlilik ve Güvenlik →
   Geliştirici Modu** açık olmalı.
4. Xcode'da telefonu seçip ▶︎'ya basın. Kurulunca Xcode'u durdurup uygulamayı
   **telefondan** açın: hata ayıklayıcı bağlıyken pil ve arka plan davranışı
   gerçek değildir.
5. **Kaydı başlat** → konum için **Uygulamayı Kullanırken**, ardından gelen
   soruda **Her Zaman**; **Hareket ve Fitness** için **İzin Ver**. Ekranda
   turuncu uyarı kalmamalı.

Team seçimi `project.pbxproj` dosyasını değiştirir; bu değişikliği göndermeyin.

## Saha denemesi

Şu anki izleyicinizle yan yana, en az üç gün. Uygulamayı yukarı kaydırarak
kapatmayın: iOS bunu "artık çalışma" diye yorumlayabilir. İçinde şunlar olsun:

- evde ve iş yerinde uzun duruş, arada evin içinde dolaşma
- kısa duruş (kafe, market)
- yürüyüş, araç (kırmızı ışıklarla), varsa metro ve uçuş
- bir gece telefon hiç ellenmeden

Pil için ilk gün yalnızca bu uygulama, ikinci gün yalnızca eskisi çalışırsa
karşılaştırma anlamlı olur; ikisi birlikteyken GPS'i ortak kullanırlar.

Sonra **Günler** ekranından her gün için **GPX** ve **Ham günlük**ü AirDrop'la
Mac'e gönderin. GPX'i masaüstü GPXer'da eskisiyle karşılaştırın. Günlük özeti:

```sh
cd ios/TrackerCore
swift run -c release replay ~/Downloads/ham-*.jsonl > iz.gpx
```

Bu; GPS'in açık kaldığı süreyi, sessiz kalınan süreleri ve pil düşüşünü yazar.

> **Ham günlükler evinizin yerini içerir ve bu depo herkese açıktır.** `ham-*.jsonl`
> git tarafından yok sayılır; GPX dosyalarını da depoya koymayın.
