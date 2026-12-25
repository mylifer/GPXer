# GPXer

Windows ve macOS'ta çalışan, yüzlerce GPX günlüğünü aynı anda rahatça açabilen
bir GPX görüntüleyici. FIT (Garmin vb.), TCX ve KML dosyalarını ve Google Konum Geçmişi (Takeout `Records.json`, aylık anlamsal geçmiş, telefondaki Zaman Çizelgesi dışa aktarımı) JSON dosyalarını da açar. [Tauri 2](https://tauri.app) (Rust) + React + MapLibre GL
ile yazılmıştır.

## Özellikler

**Harita**
- İz (track), rota (route) ve işaret noktaları (waypoint); sade, koyu, sokak,
  topoğrafik ve uydu altlıkları.
- İz üzerinde gezinince o noktanın tarihi ve saati görünür. Seçili izde
  mesafe, yükseklik, hız ve varsa nabız/kadans/güç/sıcaklık da gösterilir;
  grafikteki imleç de aynı noktaya gider. Kutuda o an geçilen sokak ile
  mahalle/ilçe de yazar (OpenStreetMap vektör karolarından; altlıktan
  bağımsız, gezilen ya da indirilen yerlerde internetsiz).
- Üst üste binen izlere tıklayınca hangisinin seçileceği sorulur.
- *Güzergâh* (ayrıntı paneli): kaydın geçtiği yollar sırayla, mesafeleri ve
  mahalle/ilçeleriyle; bir yola tıklayınca o bölüm seçilir. Özet'te en çok
  geçilen yollar ve ilçe ilçe geçilen mahalleler.
- *Geçmiş yıllarda bugün*: açılışta günde bir kez "1 yıl önce bugün…" kartı;
  Özet'te bütün yıllar.
- *Günlük notları*: Gün akışında her güne not ("kimle, nereye"); gezi
  hikâyesinde ve "Geçmiş yıllarda bugün"de görünür, eşitlenir ve yedeklenir.
- *Burada ne zaman bulundum?* (haritada sağ tık): o noktadan geçtiğiniz bütün
  anlar, ilk/son ve yıllara göre dağılım.
- *Arşiv* (Ayarlar → Yedek): kayıtların içerik parmak izi saklanır, kaybolan ve bozulan
  dosyalar haftalık denetimde bildirilir; seçilen klasöre otomatik yedek (son 5
  yedek kalır); GPXer olmadan da okunabilen açık arşiv dışa aktarımı (orijinal
  dosyalar, CSV liste, JSON bilgiler, HTML dizin).
- *Gelişmiş arama*: metin, tarih, hafta içi/sonu, tür, etiket, kişi ve mesafe
  aralığı bir arada; uyan kayıt sayısı önizlenir, aramalar adıyla saklanır ve
  komut paletinden yeniden uygulanır.
- *Kişiler*: kayıtlara birlikte olunan kişiler eklenir; Özet'te kimlerle kaç
  gün ve ne kadar yol gidildiği, ada tıklayınca o kayıtlar.
- *Kayıt kapsamı* (Özet): her yılın her ayında kaç günün kaydı olduğu ve hiç
  kaydı olmayan uzun dönemler (eksik GPS'i bulmak için).
- *Fotoğraf klasörü izleme*: eklenen fotoğraf klasörüne yeni fotoğraf düşünce
  (telefondan aktarma, bulut eşitlemesi) kendiliğinden haritaya ve çekildiği
  kayda yerleşir.
- *iPhone'daki GPXer ile eşitleme*: telefon uygulamasının ([ios/](ios/README.md))
  klasörü GPXer klasörü olarak seçiliyse yer adları, harita notları ve ulaşım türü düzeltmeleri iki
  yönlü eşitlenir; telefonda düzeltilen gün eskisinin yerine geçer (gün
  burada da düzenlenmişse dokunulmaz, yenisi ayrı kayıt olur). Ulaşım türü
  kaydın bölüm listesinden de değiştirilir (raylı, vapur, uçak dahil). Telefondan
  gelen kayıtlar listede işaretlidir; *iPhone* düğmesi yalnızca onları gösterir.
- *Yıllık albüm (PDF)*: kapakta yıl kartı, her ay için izler, kayıtlar,
  kimlerle gidildiği, günlük notları ve o ay çekilen fotoğraflar.
- *Konum geçmişi*: Google'ın Records.json'ı ve telefonun Timeline.json'ı
  (Android/iOS) açılır; yıllara yayılan geçmiş aylık kayıtlara bölünür.
- *Kayıtsız dönemleri doldurma* (Özet → Kayıt kapsamı): o dönemde çekilmiş
  fotoğraflardan iz, konum geçmişi açma ya da "bilerek boş" işareti.
- *Ziyaret defteri*: duraklardaki kafe, lokanta, müze… adları (OpenStreetMap);
  Özet'te en çok gidilen mekânlar, ilk ve son ziyaret.
- *İkinci yedek klasörü ve yedek doğrulama*: otomatik yedek ikinci bir yere de
  kopyalanır; ayda bir son yedek açılıp her kayıt yeniden okunur. Otomatik
  yedekler isteğe bağlı parolayla şifrelenir (AES-256).
- *Yaşam dönemleri* (Özet): günlerin başladığı yere göre "ev" dönemleri ve
  taşınmalar; geziler her dönemin evine göre bulunur.
- *Belge iliştirme*: bilet, fatura, ses kaydı… kayda iliştirilir; yedeğe,
  açık arşive ve cihazlar arası eşitlemeye dahildir.
- *Açık arşiv haritası*: dışa aktarılan index.html'de internetsiz, etkileşimli
  harita.
- *Kişi albümü*: bir kişiyle yapılan bütün yolculuklar tek PDF'te.
- *Kilometre defteri*: bir etiketin (ör. "iş") yıllık kilometre ve yakıt
  dökümü, CSV.
- Seçili iz hıza, yüksekliğe, nabza, kadansa ya da güce göre renklendirilebilir.
- Tüm izler dosya rengiyle ya da tarihe göre (eskiden yeniye) renklenir;
  dosya rengi değiştirilebilir ve kalıcıdır.
- Isı haritası: yüzlerce kayıtta en çok geçilen yerler.
- Harita görüntüsü PNG olarak kaydedilebilir.
- Duraklamalar: seçili kayıtta 2 dakikadan uzun duraklamalar haritada
  işaretlenir; *Harita → Duraklamalar* tüm kayıtlarda en sık duraklanan yerleri
  gösterir.
- Alan filtresi: *Filtrele → Alan seç* ile haritada bir dikdörtgen çizilir, liste o
  alandan geçen kayıtlara filtrelenir ("buradan hangi günler geçtim").

**Grafik ve istatistik**
- Mesafe, toplam/hareket süresi, ortalama/maksimum hız, tempo, tırmanış/iniş,
  en düşük/en yüksek nokta; varsa ortalama/maksimum nabız, kadans, güç, sıcaklık.
- Yükseklik, hız, nabız, kadans, güç ve sıcaklık ortak eksenli ayrı
  şeritlerde; yatay eksen mesafe ya da zaman.
- Grafikte sürükleyerek aralık seçilir: aralığın mesafe, süre, hız, tırmanış
  ve nabız bilgisi; haritada vurgulama; aralığı kırpma ya da kaydı o noktadan
  bölme.
- Oynatma: iz, kaydın gerçek zamanına göre 10×–600× hızla canlandırılır,
  harita imleci takip eder.
- Özet paneli: aylık/yıllık mesafe, süre, tırmanış ve kayıt sayısı grafikleri
  (tabloya çevrilebilir), rekorlar. Çubuğa tıklayınca liste o döneme filtrelenir.
- Takvim: yılın her günü o günkü mesafeye göre renklenir; güne tıklayınca liste
  o güne filtrelenir.
- Çok günlük kayıtlar (aylarca, yıllarca süren telefon kayıtları) gün gün
  sayılır: takvim, tarih filtresi, özet grafikleri ve toplamlar her günün
  gerçek mesafesini kullanır. Tarih filtresi açıkken haritada kaydın yalnızca
  o tarihlere düşen kısmı çizilir; listede "bu aralıkta X km" görünür. Kayıt
  panelindeki *Gün* seçiciyle (‹ › düğmeleriyle) kaydın tek bir günü seçilir,
  istatistikleri görülür, haritada gösterilir, kırpılabilir.
- Tekrarlanan güzergâhlar: aynı yoldan yapılan kayıtlar kendiliğinden
  gruplanır; süreler zaman içinde, en iyi kayıt ve liste filtresiyle görülür.
- İki kaydı karşılaştırma: iki kayıt seçip *Karşılaştır*; hız/nabız vb. üst
  üste, her noktadaki zaman farkı ve aynı anda başlamış gibi "yarıştırma".
- Etkinlik türü (yürüyüş, koşu, bisiklet, araç) hız ve kadanstan tahmin edilir,
  elle değiştirilebilir; istenirse eşikler türe göre seçilir.
- GPS gürültüsü temizlenir: izden bir ya da birkaç noktalığına uzağa çıkıp
  geri dönen noktalar ve segment başındaki/sonundaki kopuk konumlar atılır;
  düz giden hızlı hareket (uçak, tren) korunur. Bir yerde 10 dakikadan uzun
  süre 120 m içinde kalındığında (ev, iş yeri) oluşan konum titremesi
  duraklamanın merkezindeki tek noktaya indirilir. *Harita* menüsündeki
  *GPS gürültüsünü temizle* anahtarıyla açılıp kapatılır (duraklama kısmı
  Ayarlar'dan ayrıca kapatılabilir); orijinal dosya değişmez.
- Kayıt boşlukları (uçuş, sinyal kaybı: 10 dakikadan uzun ve 2 km'den uzak ya
  da uçuş hızında 20 km'den uzun iki nokta arası) izi böler; haritada düz
  çizgiyle birleştirilmez. Seçili kayıtta boşluklar kesik çizgiyle gösterilir,
  üstüne gelince süresi ve mesafesi görünür; *Harita* menüsündeki *Boşluklar*
  kutusuyla gizlenebilir.

**Yolculuklar, yerler ve fotoğraflar**
- Uçuşlar: kayıttaki uçuş hızındaki boşluklar uçuş olarak listelenir (Özet →
  ✈ Uçuşlar: tarih, nereden → nereye, mesafe, süre, yıllık toplam);
  *Harita → Uçuşlar* haritada yay olarak çizer.
- Yerlere ad verme: bir duraklamaya ya da sık duraklanan yere tıklayıp *Bu
  yere ad ver…* (ör. Ev, İş). Adlar başlangıç/bitiş yerlerinde ve aramada
  kullanılır; Özet'te "Yerlerde geçen süre" aylık tablosu; Ayarlar'da düzenleme.
- *Tarihe git* (G): bir tarih ve saat girilir, o anda hangi kayıtta ve nerede
  olduğunuz haritada gösterilir.
- Gezilen ülkeler ve şehirler: Özet'te yıl yıl ülkeler (gün sayısıyla), en çok
  bulunulan şehirler ve ilk ziyaret tarihleri.
- Fotoğraflar: *Harita → Fotoğraflar* (ya da fotoğrafları pencereye bırakın).
  Konumu olan fotoğraflar oraya, olmayanlar çekim saatine göre ize yerleşir;
  fotoğraf makinesinin saati yanlışsa ± saat düzeltmesi yapılabilir.
- Çakışan kayıtlar: aynı zaman aralığını içeren kayıtlar (ör. günlük kayıt ve
  uzun telefon kaydı) ⧉ ile işaretlenir, *⧉ Çakışanlar* ile filtrelenir,
  karşılaştırılabilir.

**Kütüphane ve liste**
- Açılan dosyaların kopyası uygulamanın veri klasöründe saklanır ve her
  açılışta yüklenir; aynı kayıt (farklı adla kaydedilmiş olsa bile) ikinci kez
  eklenmez.
- Özetler önbelleğe alınır: değişmemiş dosyalar yeniden okunmaz.
- Başka izlenen klasörler (Ayarlar → Eşitleme): Garmin gibi kaynakların klasörlerine
  eklenen yeni GPX/FIT/TCX/KML dosyaları kendiliğinden kütüphaneye girer.
- Liste aya, yıla ya da geziye göre gruplanır; grupların toplamları görünür.
  Geziler kendiliğinden bulunur: evden (günlerin çoğunun başladığı yer) 50 km'den
  fazla uzaklaşan, aralarında 48 saatten uzun boşluk olmayan kayıtlar bir gezi
  olur ("Marmaris gezisi · 9–14.07"). Gezi başlığındaki *Seç* gezinin bütün
  kayıtlarını seçer: tek dosyada dışa aktarılabilir ya da *Gezi hikâyesi…* ile
  bütün gezi tek sayfalık bir HTML'de (harita, günler, geceler, fotoğraflar)
  paylaşılabilir.
- Her kaydın başlangıç ve bitiş yeri ("Kadıköy → Beşiktaş") çevrimdışı
  bulunur. Yer adları GeoNames verisinden gelir; Türkiye'deki yaklaşık 920
  yer adının Türkçe yazımı (ş, ç, ğ, ı, ö, ü) uygulamada bir tabloyla
  düzeltilir, tabloda olmayan küçük yerlerde harfler eksik kalabilir.
- Etiketler ve notlar; tür ve etikete göre filtreleme; arama ad, yer, etiket ve
  notta yapılır. Çoklu seçimde toplu etiketleme.
- `gg.aa.yyyy` biçiminde tarih filtresi (yazarak ya da takvimden), hazır
  aralıklar (bugün, bu hafta, bu ay, son 30 gün, bu yıl…) ve yıl/ay seçimi.
- Ctrl/⌘ ve Shift ile çoklu seçim: birleştirme, CSV'ye aktarma,
  gösterme/gizleme, kaldırma.
- Kaldırılan kayıtlar çöp kutusuna gider; hemen "Geri al" ile geri gelir,
  30 gün sonra silinir.
- Filtreler, gizlenen izler, seçim, harita konumu ve panel boyutu açılışlar
  arasında hatırlanır; *Filtreleri sıfırla* hepsini birden kaldırır.
- Binlerce kayıtlık listeler de akıcıdır (yalnızca görünen satırlar çizilir).
- Kütüphaneyi boşaltma Ayarlar'dadır ve onay ister.

**Dışa aktarma ve ayarlar**
- Yükseklik düzeltme: telefon GPS'inin gürültülü yüksekliği, ayrıntı
  panelindeki *Diğer → Yüksekliği düzelt* ile arazi yüksekliğiyle (Copernicus DEM,
  Open-Meteo; internet gerekir) değiştirilir. Önceki hal saklanır, geri
  alınabilir.
- Yıl kartı: Özet penceresinin sonunda seçilen yılın toplamları, gidilen
  ülkeler, en çok bulunulan yerler, en uzun yolculuk ve yılın izleri
  paylaşılabilir bir görüntü (PNG, 1080 × 1350) olarak kaydedilir.
- Yola oturtma: seyrek noktalı kayıtlar (Google konum geçmişi, dakikada bir
  nokta alan uygulamalar) *Diğer → Yola oturt* ile OpenStreetMap yollarına
  eşleştirilir (OSRM, routing.openstreetmap.de; etkinlik türüne göre araç,
  bisiklet ya da yaya). Noktalar arası düz çizgiler izlenen yol olur; geri
  alınabilir.
- Seçili ya da filtrelenmiş kayıtlar tek dosyada birleştirilerek GPX, KML,
  TCX ya da FIT olarak dışa aktarılabilir.
- Özet tablosu CSV olarak (Türkçe Excel'in doğrudan açacağı biçimde), seçili
  kayıt GPX, KML (Google Earth), TCX ya da FIT (Garmin Connect, Strava) olarak
  kaydedilebilir. FIT, TCX ve KML dosyaları kütüphaneye GPX'e çevrilerek
  alınır.
- Ayarlar: etkinlik türüne göre hazır eşikler, duruyor sayılma hızı,
  yükseklik gürültü eşiği; saatlerin bilgisayarın ya da kaydın yapıldığı yerin
  saat dilimine göre gösterilmesi; izlenen klasörler. Hesaplama ayarı
  değişince kayıtlar yeniden hesaplanırken eski liste görünür kalır ve
  ilerleme haritada gösterilir.

**Planlama, analiz ve paylaşım**
- Gezilen iller/ülkeler (*Harita* menüsü; yurtdışında eyalet ve bölgeler), keşif kareleri, konaklama yerleri, günlük
  zaman çizelgesi (soldaki *Günler*), hava durumu geçmişi (ayrıntı paneli).
- Rota planlama (soldaki *Rota*), plan-gerçek karşılaştırma (plan
  ile kayıt karşılaştırıldığında), A→B güzergâh arama (sağ tık → *Buradan (A)* /
  *Buraya (B)*).
- Özet penceresinde yıllık hedefler, sürüş alışkanlıkları, yer bazlı
  istatistik, yılları karşılaştırma; yakıt ve maliyet (Ayarlar'dan tüketim/fiyat).
- Haritada nokta düzenleme (taşı, aralık sil, geri al), yer imleri, özel
  harita katmanları (XYZ adresi), 3B arazi, çevrimdışı harita önbelleği.
- Yolculuk videosu, HTML gezi hikâyesi, fotoğraflardan iz oluşturma,
  Strava/Garmin/Takeout zip içe aktarma, izlenen klasör bildirimi.
- Gizlilik bölgeleri (adlandırılmış yer → *Gizli*): dışa aktarma, PNG, video ve
  kartlarda o çevredeki noktalar çıkarılır. Yedekler parolayla şifrelenebilir.
- Komut paleti (Ctrl/⌘+K) ve İngilizce arayüz (Ayarlar → Genel).
- İki görünüm: **Modern** (varsayılan; açık/koyu tema) ve **Klasik** (ilk tasarım).
  Ayarlar → Genel → Arayüz. Modernde solda sık kullanılan işler yazılı durur,
  ötekiler *Diğer* menüsündedir; filtreler *Filtrele*, harita seçenekleri
  *Harita*, kaydın türü, etiketi, kişileri ve notu *Bilgiler* altında açılır.
  Açık filtreler etiket olarak görünür, tıklanınca kalkar. Bu belgedeki yerler
  Modern görünüme göredir.
- Haritada yer arama (Ctrl/⌘+F): adlandırılmış yerler, yer imleri, çevrimdışı
  ~145 bin yerleşim ve çevrimiçi adres araması (OpenStreetMap: Photon, bulamazsa
  Nominatim). "cd", "sk", "blv", "mah" gibi kısaltmalar anlaşılır.
  Cadde ve sokaklar da aranır: haritada gezilen ya da çevrimdışı için indirilen
  bölgelerdeki cadde, sokak, mahalle, mekân ve zirve adları (Sade/Koyu altlık,
  yakınlaştırma 13 ve üstü) otomatik dizine eklenir ve internetsiz bulunur.
  Bir ilin ya da görünen alanın bütün sokakları *Harita → Sokakları
  çevrimdışı aramaya ekle* ile önceden indirilebilir. Aranan çıkmazsa arama
  panelindeki *Tanılama* her kaynağın ne döndürdüğünü gösterir.
- Tek *GPXer klasörü* (Ayarlar → Eşitleme → GPXer klasörü): Drive, iCloud, Dropbox ya da
  OneDrive'daki bir klasör hem iPhone hem diğer bilgisayarlar için kullanılır.
  *iPhone ile eşitle* telefonun günlerini getirir (süren gün de yolda birkaç
  dakikada bir güncellenir); *İzlerimi telefonda ve
  diğer bilgisayarlarda göster* bu bilgisayardaki izleri klasöre kopyalar. Bilgisayarların kendi alanı
  (`GPXer-esitleme/`) taranmaz, aynı kayıt iki kez alınmaz. Yedek ayrıdır
  (Ayarlar → Yedek): silme eşitlenir, yedekten dönülür.
- Bilgisayarlar arasında eşitlenenler: kayıtlar, etiket/notlar, yerler,
  yer imleri ve etiket kuralları; açılışta ve 15 dakikada bir. Bir kayıt yalnızca öbür cihazda
  açıkça silindiyse silinir; aynı adla farklı içerik çakışma olarak bildirilir.
- On binlerce kayıtlık kütüphanede de akıcı: filtre değişince harita verisi
  yeniden gönderilmez, özet önbelleği yalnızca değişen kayıtları yazar.

**Açma yolları ve klavye**
- Sürükle-bırak, *Dosya Aç…* (Ctrl/⌘+O), *Klasör Aç…* (Ctrl/⌘+Shift+O),
  `.gpx`, `.fit`, `.tcx`, `.kml` dosyalarına çift tıklama.
- ↑/↓ listede gezinir, Boşluk oynatır/durdurur, Esc seçimi kaldırır,
  Ctrl/⌘+0 tüm kayıtlara yakınlaştırır, Ctrl/⌘+B kenar çubuğu,
  Ctrl/⌘+Shift+H ısı haritası, Ctrl/⌘+I özet, Ctrl/⌘+E CSV, Ctrl/⌘+Shift+E
  PNG, Ctrl/⌘+S farklı kaydet, Ctrl/⌘+, ayarlar. Tüm kısayollar ve fare
  hareketleri uygulamada *?* düğmesiyle (ya da ? tuşuyla) görülür.

## Çok sayıda dosyada performans

- GPX dosyaları Rust tarafında akış tabanlı (streaming) bir XML ayrıştırıcıyla
  okunur ve tüm işlemci çekirdeklerinde paralel işlenir. Örnek ölçüm: toplam
  1,16 milyon nokta içeren 300 günlük log tek çekirdekte 0,7 saniyede yüklendi.
- Harita için her rota Douglas–Peucker ile ~4 m toleransla sadeleştirilir
  (örnekte 1,16 milyon nokta → 62 bin) ve tüm rotalar tek bir WebGL katmanında
  çizilir.
- Bellekte yalnızca özet ve sadeleştirilmiş çizgi tutulur. Grafik verisi bir
  dosya seçildiğinde yeniden okunur ve 4000 noktaya indirgenir (LTTB).

## Kurulum dosyalarını almak

Her push'ta GitHub Actions Windows (`.msi` ve `.exe`) ile macOS (`.dmg`,
Apple Silicon) kurulum dosyalarını üretir. Bunları
**Actions → Derleme → ilgili çalıştırma → Artifacts** bölümünden
indirebilirsiniz.

## Yeni sürüm yayımlamak

1. `package.json`, `src-tauri/Cargo.toml` ve `src-tauri/tauri.conf.json`
   içindeki sürümü artırın (ör. `0.2.1`).
2. Push'layın. O sürümün etiketi (`v0.2.1`) henüz yoksa derleme etiketi ve
   GitHub sürümünü kendisi oluşturur. İsterseniz etiketi elle de
   push'layabilirsiniz.
3. Kurulu uygulamalar açılışta yeni sürümü bulup güncellemeyi önerir
   (ya da menüden *Güncellemeleri Denetle…*).

Güncellemeler imzalıdır. Repo ayarlarında `TAURI_SIGNING_PRIVATE_KEY` ve
`TAURI_SIGNING_PRIVATE_KEY_PASSWORD` gizli değerleri tanımlı olmalıdır;
açık anahtar `tauri.conf.json` içindedir.

### Kod imzalama

İş akışı, aşağıdaki gizli değerler repo ayarlarında (*Settings → Secrets and
variables → Actions*) tanımlandığında paketleri kendiliğinden imzalar.
Tanımlı değilse paketler imzasız derlenir.

| Platform | Gizli değerler |
|---|---|
| macOS (Developer ID + noter onayı) | `APPLE_CERTIFICATE` (base64 .p12), `APPLE_CERTIFICATE_PASSWORD`, `APPLE_SIGNING_IDENTITY` (ör. `Developer ID Application: Ad (TEAMID)`), `APPLE_ID`, `APPLE_PASSWORD` (uygulamaya özel parola), `APPLE_TEAM_ID` |
| Windows (Authenticode) | `WINDOWS_CERTIFICATE` (base64 .pfx), `WINDOWS_CERTIFICATE_PASSWORD` |

Sertifika dosyasını base64'e çevirmek için: `base64 -i sertifika.p12 | pbcopy`
(macOS) ya da `[Convert]::ToBase64String([IO.File]::ReadAllBytes("sertifika.pfx"))`
(PowerShell).

İmza yokken:

- **Windows:** SmartScreen uyarısında *Ek bilgi → Yine de çalıştır*.
- **macOS:** ilk açılışta uygulamaya sağ tıklayıp *Aç* deyin. "Hasarlı"
  uyarısı çıkarsa Terminal'de `xattr -cr /Applications/GPXer.app`.

## Geliştirme

Gereksinimler: [Rust](https://rustup.rs), Node.js 22.12+ ve
[Tauri ön koşulları](https://tauri.app/start/prerequisites/)
(Windows'ta WebView2 ve MSVC Build Tools, macOS'ta Xcode Command Line Tools).

```sh
npm install
npm run tauri dev      # geliştirme modunda çalıştır
npm run tauri build    # bu işletim sistemi için kurulum dosyası üret
cargo test -p gpx-core -p gpxer # çekirdek ve uygulama testleri
npm test               # arayüz birim testleri (Vitest, src/**/*.test.ts)
npm run build && npm run e2e # uçtan uca arayüz testleri (Playwright, e2e/)
```

Uçtan uca testler derlenmiş arayüzü tarayıcıda, Tauri yerine sahte bir arka
uçla (`e2e/app.ts`) ve yapay kayıtlarla (`e2e/fixtures.ts`) açar; ilk seferde
`npx playwright install chromium` gerekir. Yeni bir arayüz hatası
düzeltildiğinde aynı hatayı yakalayan bir test de eklenmesi iyi olur.

CI'daki *Testler* işi ayrıca `cargo fmt --all --check` ve
`cargo clippy --workspace --all-targets -- -D warnings` çalıştırır; push'lamadan
önce bunları da yerelde denemek iyi olur.

Yayımlanan sürümler yalnızca Windows x64 ve macOS Apple Silicon (arm64) için
derlenir; Linux ve Intel Mac paketi yoktur (kaynaktan derlenebilir).

Ölçüm/deneme aracı:

```sh
cargo run --release -p gpx-core --example dump -- ozet.json klasor/*.gpx
```

## Proje yapısı

```
crates/gpx-core/   GPX/FIT/TCX/KML okuma ve yazma, istatistik, sıçrama temizleme,
                   duraklar, tür tahmini, sadeleştirme, kırpma/bölme/birleştirme
src-tauri/         Masaüstü uygulaması: komutlar (lib.rs), kütüphane ve önbellek (library.rs),
                   yer adları (geo.rs), dışa aktarma (export.rs), kırp/böl/birleştir
                   (edit.rs), fotoğraflar, menü, ayarlar ve klasör izleme
src/               React arayüzü
  components/      Görünümler (liste, kayıt paneli, grafik, özet, pencereler)
  hooks/           Uygulama durumu: yükleme, filtreler, dışa aktarma, klavye…
  map/             Harita katmanları, GeoJSON, açılır pencereler, altlıklar
  lib/, *.ts       Saf mantık (günler, uçuşlar, çakışmalar, güzergâhlar,
                   fotoğraflar, biçimlendirme); *.test.ts birim testleri
assets/icon.svg    Uygulama simgesi kaynağı (`npx tauri icon assets/icon.png`)
```

Harita altlıkları © OpenStreetMap katkıcıları, OpenFreeMap (OpenMapTiles), OpenTopoMap ve Esri'dir. Sade ve Koyu altlıklar vektördür; her yakınlaşmada keskin kalır (OpenFreeMap erişilemezse Esri raster altlığa dönülür).
İnternet bağlantısı olmadan rotalar yine çizilir, yalnızca altlık görünmez.
