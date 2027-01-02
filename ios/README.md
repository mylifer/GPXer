# GPXer Tracker (iPhone)

Telefon cepteyken iz kaydeden iPhone uygulaması ve Apple Watch eşi. Konum
telefondan çıkmaz: ilçe, havalimanı ve yer adları cihazdaki veriden bulunur.

| Özellik | Nasıl |
| --- | --- |
| GPXer klasörü | iCloud Drive'da tek bir klasör seçilir; bilgisayarda da (Ayarlar → GPXer klasörü) aynısı. Aktarma, iki yönlü eşitleme, arşiv ve yedek bunu kullanır; parolalı yedek ayrıdır. |
| Masaüstüne aktarma | Günün GPX'i GPXer klasörüne yazılır. Süren gün yolda 15 dakikada bir (uygulama öndeyken 5; düşük güçte ya da telefon ısındıysa 30) ve bir yere varınca yeniden yazılır; dosyadaki `gpxer:open` işareti gün bitince kalkar. Süren günü yalnızca 0.9.54 ve sonrası masaüstü alır (`live`), eskisine biten günler gider. Sonradan düzeltilen gün yeniden yazılır, masaüstü eskisinin yerine koyar; masaüstünde düzenlenmiş güne dokunmaz. Aktarılan günün sınırları saklanır: başka saat dilimine gidince arada saat kaybolmaz. |
| İki yönlü eşitleme | Yer adları, notlar ve ulaşım türleri aynı klasördeki `GPXer-telefon/` üzerinden masaüstüyle (0.9.48 ve sonrası) eşitlenir. Her cihaz yalnızca kendi dosyasını yazar; her öğede en son değişiklik geçerlidir. |
| Öğrenen ulaşım türü | Düzeltilen yolculuğun yolu saklanır; aynı yoldan benzer hızla yapılan yolculuklar (dönüş ve geçmiş günler dahil) o türü alır. |
| İz düzeltme | Yolculuk ya da duruş silinir, duruşlar birleştirilir, duruşun yeri kaydırılır. Ham günlük değişmez, her düzeltme geri alınır. |
| Yedek | GPXer klasörü seçiliyse ham günlük, notlar, yerler, düzeltmeler ve sesler altı saatte bir kendiliğinden `GPXer-telefon-yedek/<kutu>/` altına yazılır (sıkıştırılmış, şifresiz). Her kurulum yeni kutu açar, eskisinin üzerine yazılmaz; geri yükleme bütün kutuları birleştirir. İstenirse bunun yerine seçilen ayrı klasöre şifreli yazılır (parola → PBKDF2, dosya başına AES-GCM). Parola unutulursa o yedek açılamaz. |
| Görünüm | Arkada tek harita, önünde yarım ya da tam boyda duran ve aşağı çekilince gezinme çubuğuna dek küçülen kart; Bugün, Geçmiş, Yerler ve Pasaport kartın içindedir. Kurallar [TASARIM.md](TASARIM.md) içinde. |
| Ayrıntılar | Gün, kayıt ve ay ekranlarında ortalama ve en yüksek hız, hareket süresi, tempo, tırmanış, iniş, en yüksek ve en alçak rakım, nabız; yol boyunca rakım ve hız grafiği. Uçuş ve durulan süre hıza katılmaz. |
| Buraya ne zaman geldim? | Haritada basılı tutulan yerin (100 m, 500 m ya da 2 km) içinden geçilen günler: ilk ve son geliş, gün sayısı, telefonun günlerinde durulan süre, her satırda geliş saati (geçilen yerde ve bilgisayar kayıtlarında satır ekrana gelince izden bulunur). Aylar süren kayıtta hangi gün gelindiği dosyası okunarak bulunur; okunana dek kaydın tarih aralığı yazar. Haritada izin yalnızca oradan geçen kısmı çizilir (iki yanında 1 km; 2 km'lik çevrede 4 km). |
| Gezdiğim Yerler | Yalnızca kanıtı olan yer sayılır (`Visited`): uçuşta üstünden geçilen, saati olmayan dosyadaki ve tek ölçümle değilen yer sayılmaz. Ülkeler, iller ve ilçeler tek ekranda (`VisitedView`): kaçına gidildiği, ne kadarının gezildiği, gün sayısı, ilk gidiş, gidilmeyenler. Sıra ve harita (boyalı ya da sisli) sağ üstteki menüdedir. Dünya ~460 m'lik karelere bölünür, içinden geçilen kare gezilmiştir (`Explored`); uçuşlar sayılmaz. |
| İl sayfası | Bir ildeki gidişler, gün sayısı, ilçeler, durulan yerler, fotoğraflar (`City`). |
| Yolculuklar: Uçuşlar | Uçuşlar haritada yay, listede yıl yıl (`Flight`). Telefonun günlerinde kayıttan; bilgisayarın kayıtlarında hızdan ve iki havalimanı arasındaki boşluktan bulunur, eksik olabilir. |
| Yolculuklar: Yollar | Şehirler arasında kaç kez gidip gelindiği, ilki, en hızlısı (`Road`). Bir şehirde toplam iki saatten az durmak moladır. Saatler bilgisayar kayıtlarının dosyasından bir kez okunur (`Trace`, `Traces`); okunana dek kısa kaydın iki ucu kullanılır. Arada kayıt yoksa yolculuk sayılmaz. |
| Rekorlar | En kuzey, güney, doğu ve batı nokta, evden en uzak yer, en yüksek rakım, arka arkaya yola çıkılan günler (`Bests`). Ev, "Ev" adlı yer, yoksa en çok kalınandır. Rakım için bütün dosyalar bir kez okunur; tek ölçümün sıçraması ve uçaktaki yükseklik sayılmaz. |
| Fotoğraflardan geçmiş | Açılırsa, kaydı olmayan günlerde fotoğraf çekilen yerler gösterilir (`PhotoDay`, `PhotoLife`). Yalnızca yer ve saat okunur, resimler açılmaz; aynı gün yetişilemeyecek kadar uzaktaki (başkasından gelen) fotoğraf atılır, yanlış gün elle çıkarılır. Kilometrelere katılmaz. |
| Pasaport | Haftanın, ayın, yılın ve bütün zamanların renkli kartları: izlerin haritası, illerin ve ülkelerin damgaları, gezilen iller, en uzun gün, ulaşım, yerler. Resimler kullanıcının verisinden çizilir. Telefonun günleri ve bilgisayarın kayıtları birlikte; ikisinde de olan gün bir kez sayılır. Resim olarak paylaşılır. |
| Durduğum Yerler | Yerler sekmesinde: bu hafta, bu ay, bu yıl ya da bütün zamanlarda her yerde geçen süre, ziyaretler ve son gidiş. |
| Arama | Yer, ilçe, not ve arşiv kayıtlarında; Türkçe harflere duyarsız. |
| Geçen yıllarda bugün | Kendi günlerinden ve arşivden: nereden nereye, tam tarih ve saatler. |
| Geziler | Birkaç gün bir gezide toplanır; PDF ya da resim olarak paylaşılır. Gizli yerler her zaman çıkarılır. |
| Rota izleme | Eski bir iz izlenir; dört ölçüm ve 15 sn süren sapmada bildirim gelir. GPS izleme boyunca açık kalır. |
| Siri ve Kısayollar | Buraya not, bugün ne kadar, en son ne zaman gittim (il, ilçe ya da ad verilen yer), kaydı başlat/durdur; Eylem düğmesine de atanabilir. |
| Sağlık'taki rotalar | Ayarlar > Sağlık'taki Rotalar açılınca Apple Watch'un ve başka uygulamaların Sağlık'a yazdığı yürüyüş, koşu, bisiklet rotaları bir kez okunup geçmişe katılır (`HealthRoutes`, `HealthRoute`). Telefonun kaydettiği günler ve bilgisayarda kaydı olan saatler atlanır. Yalnızca uygulama öndeyken, teker teker okunur; kapatınca telefondaki kopyalar silinir. |
| Kayıt Durumu | Ayarlar'da ve Bugün'ün menüsünde. **Yola Çıkış Kontrolü:** izinler, kesin konum, pil, Düşük Güç Modu, boş yer tek yerde. **Kayıt Karnesi:** son 30 günün denetimi; "Özeti Gönder" hepsini konumsuz metin olarak paylaşır, başında telefonun durumu ve belleğin neye gittiği yazar. |
| Saat Kaydırıcısı | Günün Akışı'nın başında: parmak gezerken haritadaki nokta o anda bulunulan yere gider. Yolculuklar geniş, duruşlar dar çizilir; yolculuğa dokununca bütün eni kaplar ve harita ona yakınlaşır. Rakım ve hız grafiklerinde de gezilir. |
| Uzun zamandır gidilmeyen | Gezdiğim Yerler'in bir sırası: en az 3 gün gidilmiş, bir yıldır gidilmeyen iller ve ilçeler, son gidilen yıla göre. |
| Kayıt güvencesi | Uygulama 45 dakika ses vermezse, kayıt kapalı unutulursa, izin değişirse ya da disk dolarsa bildirim. "Sustu" bildirimi önceden kurulup ertelenir; uygulama ölse de çalar. |
| Gün akışı | Duruş → yolculuk → duruş. Duruşa dokununca ad verilir ya da düzeltilir, yolculuğa dokununca ulaşım türü değişir. |
| Not | Yazı ya da ses. Masaüstünde kaydın harita notu olur (eski masaüstünde GPX'teki `<wpt>`); ses dosyası aynı klasördeki `notlar/` içinde. |
| Fotoğraf | O gün çekilenler: konumu olan yerine, olmayan saatine göre ize konur. GPX'e yazılmaz. |
| Yeni ilçe | İlk kez girilen ilçede bildirim. Sınırlar masaüstünün `tr-ilceler.geojson` dosyasıdır. |
| Harita çizgileri | Ayarlar > Harita Çizgileri: kalınlık (1-8), telefonun ve bilgisayarın izlerinin rengi, stil (beyaz kenarlı, düz, ışıltılı, kesikli, noktalı). Günün haritasında ulaşım türünün renkleri istenirse kapatılır. Çok kayıtlı haritalarda çizgi yarı kalınlıkta ve düzdür. |
| Bilgisayardaki izler | GPXer klasöründeki (istenirse ayrı bir klasördeki) GPX'ler bir kez okunur; bilgisayarda “İzlerimi telefonda ve diğer bilgisayarlarda göster” açıksa bütün kütüphane gelir. Geçmiş her açıldığında ve uygulamaya dönünce yeniden bakılır; izler gelmiyorsa eksik adım yazar. Telefonda zaten olan günler ve aynı kaydın kopyaları gösterilmez. İzler 12 m'ye sadeleştirilip saklanır; sonra internet gerekmez (harita zemini dışında). Ayarlar > Pasaport'tan yalnızca Pasaport'un dışında da bırakılabilir. |
| Tek harita | Geçmiş'te telefonun günleri ve bilgisayarın kayıtları birlikte; yıla ve kaynağa göre süzülür, aranır. |
| O gün neredeydim? | Takvimde kayıtlı günler işaretlidir; **gün, hafta, ay ya da birkaç gün** seçilir, izleri birlikte haritaya gelir (`DaySet`, `PeriodView`). Bugün'ün başlığında ve Geçmiş'in takviminde aynı seçici vardır. Çok günlük kayıttan yalnızca seçilen günler okunur. |
| Canlı Etkinlik | Kilit ekranında ve Dynamic Island'da günün yolu: yükselen çizgi (noktalı olan son 30 günün ortalaması) ve saat saat, ulaşım türünün renginde çubuklar. Island'ın küçük hâlinde her zaman bugünün kilometresi yazar. Yolda 2 dakikada bir (uygulama öndeyken yarım, telefon ısındıysa 5), dururken 10 dakikada bir güncellenir; süreyi sistem işletir. iOS yalnızca uygulama öndeyken ya da Kısayollar'dan başlatmaya izin verir; kayıt sürdükçe kalır, sekiz saat sonra sistem kaldırır (uygulama açılınca yeniden başlar). Yokken Island'da iOS'un konum işareti görünür; o büyümez. |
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

**GPS yalnızca gerekince çalışır.** Dururken doğruluk 100 m'ye indirilir ve
yirmi saniyede bir ölçüm alınır (konum servisi kapanmaz, uygulama uyutulmaz).
Bu ölçümler ize girmez, belirgin uzaklaşınca GPS'i uyandırır.
Bu, "Her Zaman" izninde iOS'un konum işareti olmadan çalışmanın şartıdır; işaret
Island'ın ortasını kaplayıp Canlı Etkinlik'i kenara iter. Ayarlar'da "Konum
İşaretini Gizle" kapatılırsa `CLBackgroundActivitySession` ve 3 km kullanılır. Yürüyüş/araç bildirimi, 100 m'lik
çitten çıkış ya da sistemin kaba konumu GPS'i uyandırır.

**Gidilen yol yola oturtulur** (`RoadMatcher`): Türkiye'nin araç ve yaya yolları uygulamanın
içindedir (`Veri/yollar.bin`), hiçbir yere sorulmaz. Ölçümlere yakın ve birinden ötekine
yolla gidilebilen zincir seçilir; yürürken yalnızca yolun hemen yanındaki kısımlar oturur, trene ve
yolu olmayan yere dokunulmaz. Dururken GPS uyuduğu için yolun başı ölçülmeyebilir: durakla ilk ölçümün
arası düz çizgi değil, sokaklardan en kısa yoldur (tahmindir). Yol verisi eksik ya da kaymış olabilir: kesin
ölçüm (±10 m ve altı) çizgiyle 6 m'den (kaba ölçümde belirsizliğinin iki katından) fazla çelişirse o parçada ölçülen
çizgi kalır (`RoadTrust.swift`), geçiş 40 m'ye yayılır. Ay ve geçmiş haritalarında bu çizgi en çok
1 m sadeleşir (`simpleLines`), yola oturmayan iz 4 m. Ham günlük değişmez. Yol verisi: © OpenStreetMap katkıcıları (ODbL), Overture Maps.

**Tahmin belli olur** (`RoadGuess`): arka arkaya iki ölçüm en az 20 sn ve 100 m aralıklıysa aradaki yol ölçülmemiştir; noktaları
`TrackPoint.guess` ile işaretlenir, günün haritasında soluk çizilir. Uzunluğa ve toplamlara etkisi yoktur.

**Kayıt kendini denetler** (`TrackAudit`): çizgi, telefonun kesin ölçümleriyle iki yönden karşılaştırılır; kayma, gidilmeyen
yere giren uç, kopukluk ve sıçrama gün ekranının altında saatleriyle yazar. Biten gün bir kez, arka planda (`History`),
süren gün yalnızca istenince denetlenir. "Özeti Gönder" konumsuz metindir; kullanıcıdan hata için önce bu istenir.

**Araçta en üst güç istenir** (`Engine.isDriving`): navigasyon doğruluğu ve "araç" türü. Hareket
algılayıcısı araca bindiğini iki dakika geç söyleyebildiği için hızdan da anlaşılır; ışıkta beklerken
beş dakika sürer. Yürürken, Düşük Güç Modu'nda ve telefon kapanma sınırına kadar ısınınca (`critical`) istenmez. Uydu kopup dönünce
süresi ve o anki koşullar ham günlüğe yazılır ("uydu koptu: …").

**Uydu bekçisi** (`SignalGuard`): yolda uydu 12 saniye (uykudan yeni kalkıldıysa 35) gelmezse GPS isteği yenilenir;
sonra 30, 45, 60 ve 90 saniyede bir, sırayla iki yolla: güç 3 saniye düşürülüp geri verilir ("kıs-aç") ya da 25
saniyelik ayrı bir istek açılır ("ikinci istek"). Uzun tünelde telefon konumu saniye saniye kendisi sürdürürken
dokunulmaz. Günlükte "gps yenilendi: …" ve "uydu döndü: …" satırları hangisinin işe yaradığını gösterir.

**Arkada telefonu yormaz.** Kayıt sürerken iOS uygulamayı uyutmaz; bu yüzden
ekrana ait her iş uygulama arkaya geçince durur: harita bellekten kalkar, arşiv
okuma bekler, ekran değerleri yalnızca değişince yazılır. Aktarma, özet ve yedek
düşük öncelikle çalışır. Gerçek yük (işlemci, bellek, ısı) Ayarlar'da görünür ve
saatte bir ham günlüğe yazılır.

**Boşluğun nedeni yazılır:** sinyal yok (metro), uçuş, uygulama kapalı. Araçla geçilen tünel, telefonun
tahminiyle çizilip çıkışa bağlanır.
Uçuş; hız ve GPS yüksekliğiyle tanınır. Uydu görülmüyorsa kabin basıncının kalkıştaki düşüşünden (`FlightSense`:
10 dakikada 45 hPa) anlaşılır; bunun için havalimanında uyurken dakikada bir basınca bakılır. İnince kesin konum
beklenmez, aynı yerden gelen üç kaba konum yeter. Basınç kabinde yükseklik için kullanılmaz.
Uydu en çok 20 dakika koparsa arası yoldan tamamlanır (`RoadBridge`): saniyede 2,5 metreden hızlı aşılan boşluk
araçla, yavaşı yaya geçilmiştir. İze giremeyecek kadar kaba konumlar (350 metreye dek) atılmaz, boşluğun yanında
saklanır (`Segment.hints`) ve birkaç yoldan hangisinin seçileceğini söyler. Süre ya da uzunluk uymuyorsa boşluk kalır.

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
5. Bugün'de **Konum Kaydı**'nı açın → konum için **Uygulamayı Kullanırken**, ardından gelen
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

Sonra **Geçmiş**'ten her gün için **GPX** ve **Ham günlük**ü AirDrop'la
Mac'e gönderin. GPX'i masaüstü GPXer'da eskisiyle karşılaştırın. Günlük özeti:

```sh
cd ios/TrackerCore
swift run -c release replay ~/Downloads/ham-*.jsonl > iz.gpx
```

Bu; GPS'in açık kaldığı süreyi, sessiz kalınan süreleri ve pil düşüşünü yazar.

> **Ham günlükler evinizin yerini içerir ve bu depo herkese açıktır.** `ham-*.jsonl`
> git tarafından yok sayılır; GPX dosyalarını da depoya koymayın.
