# Tasarım kuralları (iPhone)

Örnek alınan düzen Apple'ın Arkadaş Bul uygulamasıdır: arkada harita, önünde
kart, kartın altında sekmeler. Kural basittir: **sistemde karşılığı olan şey
elle çizilmez.** Ortak parçalar `Ekranlar/Design.swift` içindedir.

## Yazı

Yalnızca sistem yazı biçimleri kullanılır; elle punto, harf aralığı, dar ya da
tamamı büyük harf yazı yoktur. Böylece yazı boyutu ayarı her yerde çalışır.

| Nerede | Biçim |
| --- | --- |
| Sekme başlığı | gezinme çubuğunun büyük başlığı (Bugün'de aynı boyda `DayHead`) |
| İç ekran başlığı | gezinme çubuğunun küçük başlığı |
| Dönemin ana sayısı (ekranda bir tane) | `largeTitle`, kalın |
| Ölçü değeri | `title3`, yarı kalın |
| Bölüm başlığı | sistemin belirgin bölüm başlığı |
| Satır başlığı | `headline` |
| Alt yazı, sağdaki değer, ölçü adı | `subheadline`, ikincil renk |
| Açıklama | bölümün alt yazısı |

## Düzen

- Bütün listeler sistemin gruplu listesidir (`screenList()`); elle çerçeve,
  gölge ve renk geçişi yoktur. Renkli kart Pasaport'tadır; öteki ekranlarda
  yalnızca **bir** tane olur (günün kartı, Gezdiğim Yerler).
- Gün, yolculuk, yer, not, kayıt: hepsi aynı satırdır (`ItemRow`): simge,
  başlık, tek satır alt yazı, sağda **tek** değer.
- Aynı bilgiyi gösteren ikinci ekran açılmaz: yenisi varolanın seçeneği ya da sırası olur.
  Yerler'de üç giriş vardır: Gezdiğim Yerler, Yolculuklar, Rekorlar; altında Durduğum Yerler.
- Asıl bilgisi haritada olan ekran (gün, kayıt, gezi, Gezdiğim Yerler, Yolculuklar) açılınca kart tam boydaysa yarıya iner ki harita
  görünsün; geri dönünce liste eski boyundadır (`Nav.opened`).
- Kaydın adı nereden nereye gidildiğidir (`RouteName`): "Bornova → Çeşme". Dosya adı,
  yalnız yıl ya da sıra numarası başlık olmaz; kullanıcının verdiği ad korunur.
- Listede bölümün köşesi yuvarlak kesilir: kenara dayanan yazı 12 punto içeride durur.
- Gün ekranında Günün Akışı satır listesi değil, saat cetvelidir (`DayRulerView`,
  hesabı çekirdekte `DayRuler`): uzun süren uzun görünür, renk ulaşım türüdür.
  Kart zemini yoktur. Tam saatler, satıra dokununca açılan menünün başındadır.
- Geçmiş'te satırın simgesi, günün izinin küçük resmidir (`RouteThumb`).
  Bilgisayardan gelen kayıt satırda ve haritada mordur, alt yazısı bilgisayar
  simgesiyle başlar; telefonunki telefon simgesiyle.
- Yan yana en çok dört ölçü durur (`CardFacts`).
- Seçenekler sistemin parçalı düğmesi (`Segments`) ya da menüsüdür.
- Çubukta en çok iki düğme olur; gerisi menüye girer.

## Renk

- Vurgu sistemin mavisidir. İzler haritada mavi, bilgisayarın izleri mordur; tek
  günün haritasında yolculuklar ulaşım türünün rengindedir.
- İzlerin kalınlığını, rengini ve stilini kullanıcı seçer (Ayarlar > Harita
  Çizgileri, `LineLook`). Ekran renk ya da kalınlık vermez, çizginin ne olduğunu
  söyler (`MapScene.Paint`, `MapScene.Size`). Satırların simge renkleri değişmez.
- Ölçülmeyen yol (uydu yokken yoldan tamamlanan) günün haritasında aynı renkte ama
  **soluk** çizilir; kesik çizgi değildir, o yalnızca yolu bilinmeyen boşluktur.
- Kırmızı yalnızca geri alınması zor işlerde ve hatada, turuncu uyarıda.

## Pasaport

Uygulamanın görsel ekranı: renkli kartlar (`PassportArt.swift`). Kuralı şudur:
**her kartın resmi kullanıcının verisinden çizilir** (izlerin haritası, ilk
gidişlerin damgaları, gezilen iller, yılın günleri, en uzun günün yolu). Süs için görsel ve
renk eklenmez; bir kart bir renk ailesidir. Yazılar yukarıdaki ölçekten gelir.
Arkadaki harita bu sekmede uydu görüntüsüdür.

## Canlı Etkinlik

Kilit ekranında Pasaport'un lacivert kartı, içinde yan yana iki grafik: solda
günün yükselen çizgisi, sağda saatler (`Widget/LiveArt.swift`). Dynamic Island'ın
küçük hâlinde sağda her zaman **bugünün** kilometresi durur. Kart 160 pt'yi
geçemediği için yazı boyutu ayarı burada `large`'da durur. Sayıları çekirdekteki
`DayChart` hazırlar; widget yalnızca çizer. Durum 4 KB'ı geçemez (testi var).

## Hız

- Çizimler ve toplamlar ana iş parçacığında hazırlanmaz: `Task.detached` hesaplar,
  ekran yalnızca hazır yolu boyar. Canlandırma bir kez, açılışta çalışır
  (`Rolling`, `Drawn`, `arrives`); süren animasyon ve zamanlayıcı yoktur.
- Açılış canlandırması (`Splash`) yalnızca uygulama sıfırdan açılırken bir kez
  oynar, dokunuşu tutmaz ve bütünüyle Core Animation'a verilir. Zemini açılış
  ekranınınkiyle aynıdır (`AcilisZemini`). Hareketi Azalt açıksa yalnızca solar.
- Ekranlar arşivin `edition` sayısı değişmedikçe yeniden hesaplamaz.
- Binlerce iz MapKit'e tek çizgi olarak verilmez (`Line.heavy`): çekirdekteki
  `TrackIndex` arka planda kurulur, harita her kareyi yalnızca bir kez ve
  yalnızca içinden geçen parçalarla çizer; aynı yolun üstünden bir daha geçilmez.
- Çizgi ayarı değişince hazır dizinler yeniden kurulmaz, yalnızca boyanır. Işıltı ve
  kesik binlerce izde çizilmez. Kesikli iz `DashPath` ile, yalnızca karedeki parçasıyla
  çizilir: uzun yolun tamamını kesiklere bölmek telefonu yorardı.
- Uzun listede her öğe tek görünümdür (`HistoryRow`); `ForEach` içinde `if`
  bütün satırları birden kurdurur. Süzme ve aylara bölme arka plandadır.
- Arkadayken arşiv okunmaz, harita durur.
- Süren günde listeyi kuran görünüm `recorder.drawn`'ı okumaz: onu yalnızca haritanın
  parçası (`DayStage`) okur, liste en çok 20 saniyede bir yenilenir (`DayView.tick`).
  Yenileme aralığı `Recorder.pace`'tedir; dururken ve telefon ısınınca seyrekleşir.
- Yük benzeticide ölçülür: gönderi notuna `denemeler: yuk ESKİ_İŞ_NUMARASI` yazılınca
  `deneme/yuk.sh` işlemci payını eski sürümle yan yana verir.
- Sis (`FogRenderer`) harita karesi başına sınırlı iş yapar: uzaktan bakınca
  büyük kareler kullanılır. Süren bir çizim yoktur.
- Bütün dosyaların okunmasını gerektiren bilgi (`Traces`) yalnızca onu gösteren
  ekran açılınca, uygulama öndeyken, tek tek ve aralıklı okunur; bir kez.
- Bilgisayar kaydının ayrıntısı yalnızca ekranı (ya da ayı) açılınca dosyadan
  okunur ve saklanır (`DetailCache`); açılışta ve taramada hesap yapılmaz.
  Grafikler en çok 120 noktadır.

## Davranış

- Kart hiç kapanmaz; yarım ya da tam boydan kısa bir çekişle gezinme çubuğuna
  dek küçülür (`Nav.peek`). Çubuk kartın içindedir, bu yüzden çekerken de yerinde
  kalır. Çubuk boyundayken içerik çizilmez. Sekmeye dokununca kart açılır.
- Haritanın sol üstünde Ayarlar, sağ üstünde harita düğmeleri durur. Uygulamanın
  bütün ayarları `SettingsView`'dadır.
- Rakım ve hız grafiğinde parmakla gezilir (`ProfileChart`): değer ve geçilen saat,
  çizginin üstünde bunun için boş duran yerde yazar; satırın boyu değişmez.
- Saat Kaydırıcısı (`HourScrub`): yolculuklar geniş, duruşlar dar çizilir (`ScrubScale`); gerçek saatle
  kısa yolculuk parmağa sığmıyordu. Yolculuğa dokununca bütün eni kaplar, harita ona yakınlaşır; "Tüm Gün"
  geri döner. Basılı tutunca ya da yana kaydırınca gezilir, dikey çekiş listenindir.
  Noktayı `MapStage.probe` oynatır, SwiftUI sahnesi değişmez. İz yalnızca parmak ekrandayken taranmaya
  hazırlanır; görünmeyen yerde harita bir kez günün tamamına uzaklaşır, parmak kalkınca eski yerine döner.
- Telefonun kayda hazır olup olmadığı tek ekrandadır (`StatusView`): uygun olan satır
  gri, düzeltilecek olan turuncu ve ne yapılacağıyla yazılır.
- Hız, süre, rakım ve nabız gün, kayıt ve ay ekranlarında aynı parçalarla
  gösterilir (`Details.swift`). Ölçülemeyen değer yazılmaz.
- Dört sekme: Bugün, Geçmiş, Yerler, Pasaport. Arama Geçmiş'in içindedir.
- Bugün sekmesi günün tamamını gösterir, ayrıntı için başka ekrana girilmez:
  şu anki durum, Günün Akışı, kart, ayrıntılar. Geçmiş gün ve süren gün aynı
  ekrandır (`DayView`). Başlık tek satırdır (`DayHead`): gün ya da ay (dokununca
  takvim), önceki/sonraki, menü. İçteki ekranın düğmeleri `headMenu` ile o menüye girer.
- Kayıt sürekli açık kalan bir ayardır: düğme değil, "Konum Kaydı" anahtarıdır.
  Açıkken Bugün'ün sonunda, kapalıyken en üstte durur; kapatırken onay istenir.
- Düğme ve menü adlarında her sözcük büyük harfle başlar ("Tümünü Gör");
  cümlelerde başlamaz.

`ios/deneme/tasarim.sh` elle punto, renk geçişi ve elle çerçeve kullanımını
denetler; GitHub her göndermede çalıştırır.
