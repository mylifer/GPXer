# Devir notu: GPXer

> Kalıcı kurallar `AGENTS.md`'de; burada nerede kaldığımız yazar.

## Son durum (2 Ocak 2027)

- **Kullanıcı (2 Ocak) harita ekranı ve günün ham günlüğünü attı: çizgi yolların yanından, boşluktan geçiyor görünüyordu.** → **0.24.4** (derleme 81): sürüm notu gönderildi, TestFlight'a yükleniyor
  (iş 53284658905), "Kayıt ve veri" sürüyor (iş 53284668689). **Sıradaki adım:** ikisinin sonucuna bak, kullanıcıya haber ver; sonra ondan 0.24.4'ün "Özeti Gönder" metni beklenir (arşivin boyu orada).
  - **Kök neden çizgi değil, Apple'ın haritası:** orada yeni yapılmış yolu hâlâ eski düzeniyle çiziyor. Bizim yol verimiz (Overture/OpenStreetMap) güncel: araçtaki ölçümler o yolun ortasına ortanca
    2,5 m, çizgi ölçümlere araçta 2-2,6 m, yürürken 0,3-0,5 m. Günün denetimi: kayma 0, uç 0.
  - **Çözüm:** `RoadGround` çizginin geçtiği ve kestiği yolları verir, `MapStage.lay` onları Apple'ın yol renginde çizginin altına koyar. Yalnızca ekranın eni 2,5 km'den darken, standart haritada,
    ekran kadar yer için, arka planda. Bütün yollarımızı çizmek denendi: harita karışıyor, o yüzden yalnızca çizgininkiler. Bir bakış bilgisayarda 6-12 ms.
    Ekranlar iki temada da doğru (iş 53280061423). Başka yola değmeyen 80 m'den kısa parçalar (otopark aralıkları) çizilmez.
  - **Gece denemesi (2 Ocak, 53276848203):** "Kartı çekme", Island, veri ve koyu tema geçti; açık tema hatadan değil 45 dakikalık sınırdan yarım kaldı (36/52 ekran), sınır 75 oldu.
  - **Gerçek kusurlar da düzeldi** (`engineVersion` 17): araç yolun ortasında bitip durağa 11 m dik iniyordu, artık yanaşır (`docked`); dururken 17 m'lik uç (26 Aralık); uydu 32 sn yokken kavşakta fazladan
    halka (30 Aralık): giren ve çıkan yön aynıysa kendini kesen yol seçilmez (`onward`, `knotted`). Yedi gerçek günlüğün hepsinde denetim artık kayma 0, uç 0; ortanca ve %95 değişmedi.
  - **Karnedeki "843 MB" 0.24.3'ün değil**, son 24 saatte kalan 0.23.0'ın rekoruydu. 0.24.3'ün kendisi: önde en çok 519 MB (Pasaport; yığın 250, çizim 191), arkada 213-279 (önce 270-344). Artık yalnızca
    kurulu sürümün doruğu yazılır; özete arşivin boyu (kayıt, nokta, KB) ve harita dizini eklendi. **Belleğin sıradaki adımı bu sayılar gelince belli olur.**
- **Kullanıcı (2 Ocak): "Günün akışında 24 saatlik zamanda aktiviteler çok sınırlı bir alanda kalıyor, basılı tutarak haritada canlı izlemek çok zor."** → **0.24.1** (derleme 78),
  **TestFlight'ta** (iş 53230769177), "Kayıt ve veri" geçti (53230781463): kaydırıcıda yolculuklar geniş, duruşlar dar (`ScrubScale`); yolculuğa dokununca bütün eni kaplar, harita yakınlaşır. Basılı tutma ve yana kaydırma
  UIKit tanıyıcılarıdır (`HoldScrub`, `SlideScrub`). Ekranlar iki temada doğru; gerçek dokunuşta (`testSaat`, `+saat`) basılı tutma, yana kaydırma, büyütme ve dönüş çalıştı. Denemenin son adımı
  ekrandan çıkan cetvelin değerini okuduğu için kalmıştı, düzeltildi, **yeniden çalıştırılmadı**. `testTakvim` ve `testTarihSec` geçti: tarih seçicinin boyu dört seçenekte de aynı.
- **Kullanıcının bellek özeti geldi (2 Ocak, 0.23.0):** en çok 843 MB (Yolculuklar ekranı), arkada 344; yığın 386 (boş 168), çizim 193; bölge 2 (küçük yığın parçaları) 398, 100: 134, 3: 87. Yani
  yük çizim değil **bizim verimiz**: arşivin çizgileri bellekte `[[Double]]` dururdu. → **0.24.2** (derleme 79, TestFlight'ta, iş 53235909295): `ArchiveRecord.packed` ve `History.lines` sıkı durur (`PackedLines`, nokta 16 → ~4 bayt),
  haritaya `Tracks` verilir, parçalar okunurken tek tek açılır; `TrackIndex` binlerce küçük dizi yerine tek diziyle kurulur.
  - **Ölçüldü** (benzetici, 2500 uydurma kayıt, 0.24.1 → 0.24.2, iş 53229844990): Bugün önde 117 → 94, arkada 107 → 77 MB; Geçmiş 184 → 159; Pasaport 175 → 141; Yollar 133 → 113. Arşivsiz 82.
  - 0.24.2'nin ekranları (gun-saat, pasaport, yollar, burasi, sehir) ve `testSaat` geçti (iş 53234422371). `gun-saat`ta parmak çizgisinin çıkmaması uygulamadan değildi: `simctl terminate` yanıt
    vermeyince eski ekran çekiliyordu; artık süreç durdurulur.
  - **Kendi GPX okuyucumuz** → **0.24.3** (derleme 80) **TestFlight'ta** (iş 53237815031), "Kayıt ve veri" geçti (53237824059): `GPXScan` baytların üstünde gezer, nesne kurmaz. 600 bin noktalık dosya
    Linux'ta 3,7 sn → 0,27 sn işlemci, doruk 236 → 124 MB. Okuyamadığını (UTF-8 dışı, `DOCTYPE`) `XMLParser` okur. 1500 uydurma belgede ikisi aynı sonucu verdi (`GPXScanTests`).
  - **Çürüdü:** 843 MB'lık doruk `XMLParser`'ın geçici nesneleri değil. Mac'te 400 bin noktalık dosya okunurken bellek 111 MB'ı aşmadı (iş 53235933916). Geriye arşivin çizgileri kalıyor (0.24.2).
  - **Yayımlanan okuyucu Mac'te** (iş 53240597133, `denemeler: yuk okuma`): 600 bin nokta 17 sn → 0,85 sn işlemci (20 kat), okurken doruk 129 → 96 MB, duraklar hesaplanırken ikisinde de 140 MB.
  - Yeni tuzak: Swift Testing'in Linux'taki yazıcısı, kalan bir `#expect`i yazarken kendisi çökebiliyor ("Illegal instruction", `ConsoleOutputRecorder`). Çökme görünce önce yığına bakılır.
- **Kayıt karnesi (aynı metin):** 9 günün 5'i düzgün; ötekilere bakıldı. 25 Aralık 00.00.00 "kayma 68 m" gerçek bir hataydı: yoldayken gün değişince `GPX.clip` sınırdaki parçayı iki güne de
  yazmıyordu; 0.24.2'de çizgi tam gece yarısında bölünür (`engineVersion` 16). 28 Aralık 16.23 (885 sn, 275 m): kapalı yerde uydu yok, araç duruyor; iz bilinmiyor, kesik çizgi doğru.
  25 Aralık gecesi "kopuk 1879 sn 13 km": o saatin günlüğü elde yok; 20 dakikayı ve 10 km'yi aştığı için bilerek tamamlanmıyor. 26 ve 30 Aralık'taki birer küçük uç biliniyor.
- **Kullanıcı (2 Ocak): "Haftalık, aylık ya da birden fazla günü seçip izlerini görme filtrem yok."** → **0.24.0** (derleme 77), kodu gönderildi:
  - Sürüm notu gönderildi, **TestFlight'a yüklendi** (iş 53224702533); "Kayıt ve veri" geçti (53224717627). Ekranlar iki temada da doğru.
  - 0.24.1'de ayrıntısı okunamayan haftada boş kutu kalmaz. "Gün" seçicisi açılışta (`-gunSec`) ötekilerden uzun çıktı; gerçek dokunuşta da öyle mi, `testTarihSec` gösterecek.
    0.24.0'ın parmak denemesi (164819487703) 35 dakikada bitmedi, nedeni bilinmiyor; xcodebuild'e 25 dakikalık sınır kondu ki günlüğü kalsın.
  - Bugün'ün başlığı ve Geçmiş'in takvimi aynı seçiciyi kullanır: Gün, Hafta, Ay, Çoklu (`PickMode`, `PickCalendar`). Seçilen günler `DaySet`, ekranı `PeriodView` (eski `MonthView`).
  - Seçilmeyen günün izi haritaya çıkmaz: çok günlük bilgisayar kaydından yalnızca seçilen günler dosyasından okunur (`Passport.picks`, `GPXReader.part`).
  - Dokunarak seçme denemesi `testTakvim` (gönderi notunda `+takvim`).
- **Süren iş (1 Ocak akşamı, kullanıcı önerilerin "hepsini yap" dedi):**
  - **Sıradaki adım:** yalnızca bellek kaldı; kullanıcının 0.22.0 ya da sonrasından atacağı "Özeti Gönder" metni bekleniyor. Siri'nin ve Sağlık rotalarının telefonda çalışıp
    çalışmadığı da ondan öğrenilecek. Gece denemesinde (05.17) "Kartı çekme"ye bak.
  - **0.22.0** (derleme 75) TestFlight'ta, "Kayıt ve veri" geçti (iş 53181613546): Kayıt Durumu (`StatusView`: Yola Çıkış Kontrolü + Kayıt Karnesi), Saat Kaydırıcısı (`HourScrub`, `TrackClock`), Gezdiğim Yerler'de
    "Uzun Zamandır Gidilmeyen" ve Siri'ye "en son ne zaman gittim" (`LastVisit`). Siri cümlesi telefonda denenmedi: benzeticide Siri yok.
  - **"Kartı çekme" denemesi:** iş, `log show … | cut` borusunu açık tutan yetim süreç yüzünden asılıyordu; düzeltildi. Testin kendisinin 1 Ocak'ta neden kaldığı kanıtlanmadı
    (aynı gece iki ayrı makinede de benzetici çöktü, aynı kod sonra geçti); artık kalınca çökme raporunu da yazar.
  - **0.23.0'ın ilk derlemesi** 30 dakikalık sınırda kesilmişti (günlüksüz, nedeni bilinmiyor). Şüpheli ifadeler sadeleşince 11 dakikada geçti. Derleme adımı artık uzarsa ne derlediğini,
    iki saniyeden uzun süren ifadeleri de yazar: `PassportView.swift:349` 2-3,6 sn sürüyor, sadeleştirilebilir.
  - **Sağlık'taki eski rotalar**: **0.23.0** (derleme 76) TestFlight'ta (iş 53187984832; yeni HealthKit yetkisiyle hatasız yüklendi), "Kayıt ve veri" geçti (iş 53187993199). `HealthRoutes`, `HealthRoute`.
    Benzeticide Sağlık izni verilemez, gerçek okuma ancak telefonda görülür.
  - **Bellek ölçümü (benzetici, iş 164668974810, 2500 kayıtlık uydurma arşiv):** Bugün 159 MB, arkada 126; arşivsiz 92 → 90. Fark arşivin kendisi (~60 MB). Harita çizimi benzeticide
    uygulamanın hesabına yazılmıyor: telefondaki 500-690 MB'ın kalanı büyük olasılıkla odur, **kanıtlanmadı**. Karar için kullanıcının 0.22.0'dan atacağı "Özeti Gönder" metnine
    bakılacak ("bellek en çok … yığın …, çizim …"). Çizim büyükse günün çizgileri az katmanda birleştirilir; yığın büyükse arşivin çizgileri sıkı tutulur.
  - **Bellek, bilinen:** telefonda hiç öne gelmeyen süreç 47-55 MB; bir kez açılınca önde 500-690 MB, arkaya geçince 150-300 MB'ta kalıyor. Gerçek bellek uyarısı da düşürmedi (157 → 157 MB).
    Benzeticide Bugün 115 MB. `MemoryMap` belleğin dökümünü (yığın, çizim, sistem bölgeleri) ve ayakta kalan harita sayısını ham günlüğe yazar; `denemeler: yuk bellek` aynısını benzeticide verir.
- **Şu an:** iPhone **0.21.15** (derleme 74) TestFlight'ta, "Kayıt ve veri" geçti; **0.21.14** (derleme 73) TestFlight'ta, "Kayıt ve veri" geçti (iş 53155902621; 0.21.13'ünkü yarıda kesilmişti, aynı kod).
  Kullanıcıdan beklenen: gerçek yolculukta bakması ve "Özeti Gönder" metni. 0.21.13'te **Çizgilerin kaymasının kök nedeni bulundu:** kayıt motorunun çizgisi kesin GPS'e ortanca 0,2 m uzakta, yola oturtma
  (`RoadMatcher`, 0.21.0'dan beri) onu kaydırıyordu. ±2 m'lik ölçümleri bile "sıçrama" sayıp atlıyor, yandaki yola yapışıyor, gidilmeyen sokağa girip çıkıyor, otopark girişinde donuyordu.
  - **Çözüm (tek kural):** kesin ölçüm çizgiyle çelişirse ölçüm kazanır (`RoadTrust.swift`). Beş gerçek günlükte denetimin bulduğu kayma ve uç sayısı 14 → 2; çizgiden 5 m'den uzak ölçüm
    30 Aralık'ta %16 → %3, 31 Aralık'ta %15 → %3. Yenileme bilgisayarda 1 → 2-3 ms. Çizimlere gözle bakıldı. `engineVersion` 14.
  - **Kalan 2:** park ederken ±7-14 m'lik ölçümde 17 m'lik uç; uydu 32 sn yokken kavşakta fazladan halka (30 Aralık 05.08, `routes` uzun yolu seçiyor).
  - **Denetim** (`TrackAudit`): bu hataları bulan araç; kayma, uç, kopukluk, tahmin, sıçrama, konumsuz. Uygulamaya bağlandı, **0.21.14**'te: gün ekranının
    altında "Kayıt Denetimi" (biten gün `History`'de bir kez, süren gün düğmeyle), satıra dokununca haritada yeri, "Özeti Gönder" konumsuz metin.
- iPhone **0.21.12** (derleme 71) TestFlight'ta, "Kayıt ve veri" geçti (iş 53149570740). Kullanıcı yakınlaştırılmış harita ekranı atıp "hâlâ çizgiler düzgün çizilmiyor" dedi (Bugün sekmesi, çizgi
  sokağın birkaç metre yanında, köşeli, kavşağı kesiyor).
  - **Düzelen:** ay, geçmiş ve takvim haritaları günün çizgisini 4 m payla sadeleştiriyordu; yola oturmuş çizginin %15-21'i yoldan 2 m'den fazla ayrılıyordu. Artık yola
    oturmuş noktalarda (`TrackPoint.fine`) pay 1 m. Dört gerçek günlükte sade çizgi, gün haritasındaki kadar doğru (köşe sayısı 1,6-1,8 katı). Yola oturmayan iz 4 m'de
    kaldı: orada 1 m köşeyi 7 katına çıkarıyordu. `engineVersion` 13, özet anahtarı 8.
  - **Kanıtlanmadı:** ekrandaki çizginin nedeni kesin bu mu. Ekran süren günün haritasıysa bu düzeltme onu **değiştirmez**. Kesin cevap için o günün ham günlüğü gerekiyor.
  - **İşe yaramadı, yeniden deneme:** yol verisini ince üretmek (`yollar.py` payı 0,7 m, dosya 64 → 71 MB): ölçümlerin çizgiye uzaklığı değişmedi. Ekrandaki biçimi bütün
    Türkiye'nin yollarında aramak: yer bulunamadı.
  - **Bilinen sınır:** sokaklar Apple haritasından, çizgi OpenStreetMap yollarından; iki harita yer yer birkaç metre ayrıdır. Çizgiyi kesin GPS'e doğru kaydırmak denenmedi,
    hangisinin doğru olduğu eldeki günlüklerle gösterilemedi.
- **Söz verilen sağlamlık işleri** (kullanıcı 1 Ocak: "Sürekli yeni hata çıkıyor, kökten çözemiyor muyuz?"; yeni özellik yok, önce bunlar):
  - **İlk gerçek sonuç (kullanıcının gönderdiği 1 Ocak özeti, 0.23.0):** 820 kesin ölçüm, çizgiye uzaklık ortanca 1,7 m, %95'i 6 m; kayma, uç, kopukluk ve sıçrama yok. Üç kısa uydusuz
    yer yoldan tamamlandı (26, 33 ve 46 sn; toplam 667 m). En uzun kopma 46 sn (30 Aralık'ta 14 dk'ya varıyordu); bunun yenilemeden olduğu **tek günle kanıtlanmış sayılmaz**.
  - Kendi kaydını denetleme: 0.21.14. Kullanıcı hata için ekran ya da ham günlük yerine "Özeti Gönder" metnini atabilir.
  - Tahminin belli olması: **0.21.15** (derleme 74), `RoadGuess`; uydusuz kısım soluk çizilir. Gerçek günlüklerde yalnızca bilinen kopmaları buldu (25 Aralık'ta hiç, 30 Aralık'ta 13 parça). `engineVersion` 15.
  - Tek çizgi kuralı: telefonun bütün haritaları aynı `Roads.fit` çizgisinden gelir; çok günlü olanlarda sadeleştirme payı yolda 1 m, dışında 4 m. Başka kaynak kalmadı, ek iş gerekmedi.
    Bilgisayar arşivi kendi dosyalarındandır (`GPXReader.outline`, 12 m; ayrıntıda 2 m).
  - **İşe yaramadı:** 30 Aralık 05.08'deki kavşak halkası için uzun boşlukta hız payını 1,5 → 1,2 yapmak; sonuç aynı kaldı, geri alındı. Artık soluk çizilir.
- **1 Ocak gece denemesi (53121574758, 0.21.11):** açık tema ve Dynamic Island geçti; koyu tema benzeticide "SpringBoard probably crashed" ile kaldı; "Kartı çekme" ve
  "Kayıt ve veri" bir saatlik süre sınırına takıldı (nedeni bilinmiyor, günlüğü yok). 0.21.12'nin "Kayıt ve veri" sonucuna bak.
- iPhone **0.21.11** (derleme 70) TestFlight'ta. "Kayıt ve veri" **geçti** (iş 52993424337). Önce üç kez kalmıştı (bir çökme, iki
  yanıtsız açılış). Yan yana denendi: eski kod (0.21.10) da yeni kod da geçti; 0.21.9'un gece ekranları ise iki kez aynı biçimde kaldı ve çökme raporunda nedeni yazıyor:
  "Connection to SimMetalHost was lost", benzeticinin çizim programı (telefonda yoktur). Yine olursa ios.yml'deki `teshis` takılan süreci yazar. Kullanıcı: "Çözülemeyen şeyleri kökten çöz, kayıtta 0 hata istiyorum." Uydu kopması:
  - **Bulunan:** bütün Türkiye'nin tünel verisiyle karşılaştırıldı (burada, çevrimdışı). Kopmaların çoğu kısa bir tünelde ya da uzun uykudan
    sonra başlıyor; asıl sorun **sonrası**: telefon uyduyu 1,5-14 dk geri bulamıyor (30 Aralık 03.52-04.06: en üst güçte 12 km uydusuz).
    Uygulama o sırada ayakta ve yalnızca bekliyordu. 5 uzun kopma, GPS isteği başka nedenle yenilendiği an bitti (05.18, 08.37, 18.33, 14.48...).
  - **Çözüm:** `SignalGuard` isteği kendisi yeniler (ios/README, "Uydu bekçisi"). Gerçek günlüklerde günde 8-62 kez çalışırdı; Avrasya Tüneli'nde susar.
  - **Kanıtlanmadı:** yenilemenin uyduyu geri getirdiği ancak telefonda görülür. Sonraki günlükte "gps yenilendi" ve "uydu döndü" satırlarına bak:
    süreler kısalmadıysa sıradaki şüpheli arka plan oturumunun kapalı olması (`hidesMark`, 0.10.6'dan beri) ve `automotiveNavigation`.
- iPhone **0.21.10** (derleme 69) TestFlight'ta. Kullanıcı 31 Aralık günlüğünü atıp "iyi kaydediyor mu" dedi. Sonuç:
  - **Kayıt iyi:** 2477 kesin araç ölçümünün çizgiye uzaklığı ortanca 2,4 m, %95'i 7 m altında; kesik çizgi yok; ısı en çok 1.
  - 09.48-12.24 kayıt yok: pil %1'di, telefon kapandı. Bizden değil.
  - **İki yanlış etiket düzeldi:** yavaş yürüyüş "araç" yazılıyordu (kısa duruşun yanındaki 1 sn'lik sıçrama, `DayFlow.smooth(under: 10)`; 2,1 m/sn'den hızlı "yürüyüş" araca katılır);
    telefon kapalıyken geçen 2,5 saat yürüyüş sayılıyordu (`Engine.leaving`). `engineVersion` 12. Eski günlüklerde de iyileştirdi (30 Aralık'ta 19 dk'lık bekleme).
  - Araçta uydu iki kez koptu, en üst güçte: 15.58.27-16.00.17 ve 16.26-16.27 (yoldan tamamlandı). İlki 600 m'lik tünel.
  - 31 Aralık gece denemesinde (52939824172) Dynamic Island ve açık tema ekranları benzetici donduğu için kaldı; uygulama hatası değil, yeniden çalıştırılınca Dynamic Island geçti, açık tema aynı benzetici arızasıyla yine kaldı; bu geceki denemeye bakılacak.
- **0.21.10'da:** aynı ekranda "Burada durdunuz" kesiliyordu, saat varsa yalnızca saat yazar. Benzeticideki
  uydurma arşivin dosyaları yok, bilgisayar kayıtlarında saat orada görünmez (dosyadan okuma birim testinde).
- iPhone **0.21.9** (derleme 68) TestFlight'ta ("Kayıt ve veri" geçti, iş 52821161392): aynı ekranda İlk/Son Geliş kartına da saat (kart yarı boydayken satırlar görünmüyordu).
- iPhone **0.21.8** (derleme 67) TestFlight'ta: "Buraya Ne Zaman Geldim?" satırlarında saat (kullanıcı istedi). Geçilen günün saati
  izden, bilgisayar kaydınınki dosyasından, satır ekrana gelince ve teker teker okunarak bulunur (`Spot.times`).
- iPhone **0.21.7** (derleme 66) TestFlight'ta ("Kayıt ve veri" geçti); **0.21.6** (derleme 65) TestFlight'a yüklendi ("Kayıt ve veri" geçti).
  Kullanıcı: "Uydunun kopmasını nasıl engelleyemezsin, başka GPS kaydedicilerde olmadı." Günlükte bulunan:
  - **Bizim hatamız:** araçtayken uydu 5 dk'dır yoksa GPS 5 dk'nın 4'ünde uyutuluyordu. 30 Aralık 05.15.22-05.18.20 böyle boşa geçti;
    GPS açılınca uydu aynı saniyede geldi. Artık yolda yarım saat hiç uyunmaz (`lostFullDriving`).
  - 08.22'deki kopma ısınınca düşürülen güçtü (0.21.5'te düzeldi).
  - **Nedeni bilinmiyor:** 03.53-04.05 (GPS en üst güçte, 12 dk uydu yok), 05.08-05.15 ve 08.36 (33 sn, en üst güç), 18.29-18.33.
    Ayarla açıklanamadı. Kullanıcıdan dönüş yolunda eski kaydedicisini **aynı anda** çalıştırması istendi: ikisi de koparsa telefon ya
    da yer, yalnızca GPXer koparsa bizim ayar.
- iPhone **0.21.6**: kullanıcı 30 Aralık'ın tam günlüğünü atıp "hâlâ kesik kesik, kökten çözelim" dedi.
  - **Neden:** `RoadBridge` iki ucun da araç hızında olmasını istiyordu. Kapalı otoparktan çıkışta ve terminalde inişte telefon uçta
    yürüyordur, boşluk açık kalıyordu. Artık boşluğun kendi hızına bakılır; yürürken kopan ara da tamamlanır.
  - En kısa yol havalimanı girişinde **yanlıştı** (kaba konumlardan 1,5 km uzakta). Motor 65-350 m'lik konumları artık atmıyor,
    `Segment.hints`'te saklıyor, yol onlara göre seçiliyor. Sonra o boşluktaki 43 kaba konumun hepsi hata payında kaldı.
  - Eldeki beş gerçek günlükte kesik çizgi kalmadı. Yol verisi olmayan yerde (yurt dışı), 20 dk'yı ya da 10 km'yi aşan kopuşta kalır.
    `engineVersion` 11. Telefonda süre ölçülmedi (bilgisayarda bütün gün 0,3 sn, yenileme 1 ms).
  - **Uçuş rotası (FlightAware):** site otomatik indirmeyi reddediyor, kullanıcının indirdiği KML de "robot musun" sayfası çıktı. Kullanıcı
    tabloyu yapıştırırsa yapılabilir; yoksa tahmini yay kalsın diye önerildi. Başlanmadı.
- iPhone **0.21.5** (derleme 64) TestFlight'ta (ekranlar düzgün, "Kayıt ve veri" geçti, iş 52702976917). Sıradaki:
  kullanıcı 30 Aralık gününe ve dönüş uçuşunda "Uçuyor" yazısına bakacak; yazmazsa o günün ham günlüğü istenecek. Kullanıcı iki sorun bildirdi, ham günlükte nedenleri bulundu:
  - **Uçuş algılanmadı:** uçakta hiç konum gelmedi. Uygulama uçuşu ancak inişten 16 dk sonraki ilk kesin konumla yazıyordu; kullanıcı
    uçakta ve iner inmez baktığında "Duruyor" görüyordu. Bitmiş günlükte uçuş eski kodla da çıkıyor. Artık kabin basıncı (`FlightSense`,
    45 hPa/10 dk; gerçek araç günlüklerinde 20 dk'daki en büyük düşüş 21) ve iniş sonrası üç kaba konum yeter.
  - **Kesik çizgi:** ısı 2'de GPS gücü düşürüldü, 21 sn sonra ölçümler bozuldu ve uydu 48 + 134 sn koptu (zamanlama uyuyor, **kesin
    kanıt değil**). Araçta güç artık yalnızca `critical`'da düşer. **Isıyı artırabilir, izlenmeli.** Kısa kopma ayrıca yoldan
    tamamlanır (`RoadBridge`): o günkü beş araç boşluğunun dördü kapandı, havalimanına girişteki 9 dk'lık kaldı.
  - Yolda bulunanlar: `RoadMatch` son ölçümle aynı an ve yerdeki varışı siliyordu, 40 dk'lık bekleme yürüyüş yazılıyordu; birkaç yüz
    metrelik sıçrama "uçuş" yazılıyordu. Eski dört günlükte başka fark yok. `engineVersion` 10.
  - Denenmedi: uykuda dakikada bir basınç ölçümü gerçek telefonda (bu uçuşta ölçümler algılayıcı "araçta" dediği için vardı).
- iPhone **0.21.4** (derleme 63) TestFlight'ta ("Kayıt ve veri" geçti, iş 52413414526). Sıradaki: kullanıcı
  Gezdiğim Yerler'e bakıp yanlış ya da eksik yer bildirecek. Kullanıcı: "Almanya'ya gitmediysem gittim diye işaretlenmesin; ayarlarda hata
  olmasın." "Gidildi" kuralı tek yerde toplandı (`Visited.swift`: 400 m arayla iki ölçüm ya da 5 dk duruş). Bulunan açıklar:
  - `ulkeler.geojson` kaba: sınırdaki ilçelerin (Edirne, Kars, Artvin, Van, Hatay) içi komşu ülke çıkıyordu. Artık ilçe sınırı geçerli.
  - Telefonla kaydedilen uçuşta üstünden geçilen iller, ülkeler ve kareler sayılıyordu (`History.ground` uçuşsuz çizgilerdir).
  - Uydu yanıltılınca başka ülkede görünen parça ve sahte uçuş kalıyordu (`[Segment].sane()`; gerçek dört günlükte hiçbir şey değişmedi).
  - Saati olmayan dosya (çizilmiş rota olabilir) sayılıyordu: artık Pasaport ve gezilen yerlerde sayılmaz, Geçmiş'te durur. **Karar
    bizim**, kullanıcıya söylendi; eski gerçek kayıtları saatsizse toplamı düşer, isterse geri alınır.
  - `ilceler.json` hiç eksilmiyordu: ekranlar artık yalnızca eldeki kayıtlara bakar. Tek fotoğraf yer eklemez (10 dk arayla iki tane gerekir).
  - Pasaport ayarı kapalıyken klasördeki `GPXer-tarih` dosyaları sayılıyordu; artık yalnızca bu telefon.
  - Güncellemeden sonra bütün günler bir kez yeniden hesaplanır (`engineVersion` 9). Masaüstünün aynı hesapları **denetlenmedi**.
- iPhone **0.21.3** (derleme 62) TestFlight'ta; uzun denemesi yarım kaldı, yerine 0.21.4 denendi. Kullanıcı: "Bilgisayardaki Kayıtları Göster kapalıyken telefonda
  kaydetmediğim kayıtlar görünüyor." Koddan iki açık bulundu (hangisi olduğu **kanıtlanmadı**):
  - Klasöre ulaşılamayınca (`folderName` nil) anahtar kapalı çiziliyordu, kayıtlar açıktı. Artık `Archive.showing`.
  - Gizliyken klasördeki `GPXer-tarih` adlı dosyalar "eski telefonun günü" diye gösteriliyordu. Artık gizliyken klasörden hiçbir
    şey gelmez; yalnızca bu telefonun günlüğü kalır (eski telefonun günleri de gizlenir, anahtar açılınca döner).
  - Pasaport'un benzer adlı ayarı "Bilgisayardakileri de Say" oldu; karışıyordu.
  - 0.21.3'te anahtar kapalıyken hâlâ görünen kayıt varsa kaynağı telefonun ham günlüğü ya da fotoğraflardır.
- iPhone **0.21.2** (derleme 61) TestFlight'ta ("Kayıt ve veri" geçti, iş 52377649337): "Buraya Ne Zaman Geldim?" haritasında izin yalnızca oradan
  geçen kısmı çizilir (`Spot.near`). Kullanıcı şehri kaplayan yıldız gibi düz çizgiler gösterdi: ekran, çemberden bir kez
  geçen bilgisayar kaydının tamamını çiziyordu.
  - Düz çizgilerin kendisi arşivden geliyor: ölçümü çok seyrek eski kayıtlar (koddan ve görüntüden çıkarıldı, **dosya
    görülmedi**). `Clean` yalnızca 2 km'den uzun ve 10 dk'dan uzun boşluğu keser, altı düz çizilir; `Roads.fit` arşive uygulanmaz.
    Geçmiş ve Pasaport haritasında bu çizgiler duruyor. Kullanıcıdan böyle bir kayıt istendi; gelince karar verilecek.
- iPhone **0.21.1** (derleme 60) TestFlight'ta ("Kayıt ve veri" ikinci turda geçti, iş 52353294701; ilkinde Mac koptu): yürüyüş ve durak çıkışı da yola oturur. Kullanıcı 0.21.0'da
  bir yürüyüşün başını gösterdi: durakla ilk ölçüm arası ~200 m düz çizgi (GPS uyuyordu, telefon yürüyüşü 2-4 dk geç
  bildirdi), sonrası zikzak (yalnızca araç oturtuluyordu).
  - Durakla ilk ölçümün arası sokaklardan en kısa yoldur: **tahmindir**, başka sokaktan gidilmişse yanlış olur.
    GPS'i daha erken uyandırmak pil yer, evdeki sahte yürüyüşü geri getirebilir; yapılmadı.
  - Yayada ölçü dar (12-20 m), parktaki yollar da veride (`YOL2`: yaya bayrağı; dosya 64 MB). Parkta çizgi yer yer
    patikanın köşesine takılıyor (10 m'lik çıkıntılar). `engineVersion` 8.
  - O akşamın ham günlüğü görülmedi; aynı hata eldeki günlüklerde bulunup düzeltildi.
- iPhone **0.21.0** (derleme 59) TestFlight'ta ("Kayıt ve veri" geçti, iş 52334349137; ilk turlarda Mac takıldı ya da bulunamadı): **araçla gidilen yol, telefonun içindeki yol verisine
  oturtulur.** Kullanıcı 0.20.4'te bir köşeyi gösterip "dönüşler hâlâ sıkıntılı" dedi; çizgi ölçümlere 2 m'den
  yakındı, yoldan 4-6 m kayan ölçümün kendisiydi, yani süzgeçle düzelmezdi.
  - Ham günlük değişmez; ekran, geçmiş, widget ve bilgisayara giden günler oturtulmuş çizgiyi kullanır
    (`Roads.fit`). Tren ve yolu olmayan yer olduğu gibi kalır.
  - Dört gerçek günlükte araç yolunun 2,5 m'den fazla sapan kısmı %32-39'dan %0,2-2'ye indi; 27 Aralık'taki
    uydu kaybı ve sıçramalar da doğru caddeye oturdu. Bütün gün 14-160 ms, yenileme ~1 ms (bilgisayarda).
  - Bilinmeyen: telefonda bellek ve süre ölçülmedi. Yurt dışında yol verisi yok, çizgi eskisi gibi.
  - Yol verisi eskirse `yollar.py` yeniden çalıştırılır (yeni Overture sürümü `KLASOR`'da).
- iPhone **0.20.4** (derleme 58) TestFlight'ta, "Kayıt ve veri" geçti (iş 52316899797): kapalı yerde inip yürüyünce en üst GPS gücü kapanır
  (hız gelmediği için açık kalıyordu). Kullanıcının 28 Aralık günlüğü (0.20.3 ile ilk gün) incelendi:
  - Yaklaşık bir saat, ~19 km araç: yolda uydu **hiç kopmadı**, çizgi ölçümlerin üstünde. Tek kopma 16.23-16.59,
    kapalı bir yerde. Bu **kanıt değil**: 27 Aralık gecesi kopan yolun yarısından 25 Aralık'ta eski ayarla da kopmadan
    geçilmiş, yani kopma yere bağlı değil ve seyrek. En az bir hafta izlenmeli.
  - 2 m kademesi, ısı 2'de güç düşürülmüşken de geldi: kademeyi bizim istediğimiz güç belirlemiyor. CarPlay
    da değil ("konum: araçtan" notu yok). Nedeni bilinmiyor.
  - Isı: en üst güçle 45 dk sürüşte hiç artmadı; ısı 2 hep şarjdayken, uygulama uyurken de. Pil o arada
    %70 → %55 (telefonun bütün kullanımı). Uygulama günde bir kez yeniden açıldı, sessizlik yok.
  - Bellek arkada ~50 MB, önde Bugün'de 544 MB: sıradaki iş bu.
  - Bırakılan kusur: sürünen trafikte (dakikada 5-10 m) duruş sanılıp 50 m'lik bir köşe kesildi. Duruş kuralı
    evdeki sahte yürüyüşü önlüyor, tek köşe için gevşetilmedi.
- iPhone **0.20.3** (derleme 57) TestFlight'ta; "Kayıt ve veri" üçüncü turda **geçti** (iş 52193035948),
  çökme raporu yok. İlk iki tur kalmıştı (iş 52184294359): birinde `simctl launch` yanıtsızdı; öteki UTC
  gece yarısını ortaladı, uygulamanın işlemi yoktu. Neden kanıtlanmadı: gece yarısı çökmesi **elenmedi**
  (çekirdek aynı veriyle Linux'ta sorunsuz). Yinelerse artık "Çökme raporu" adımına bakılır. Kullanıcı: "uydu kopması niye oluyor, kökten çöz,
  kayda güvenip yola çıkamıyorum." Üç günlük (25-27 Aralık) incelendi:
  - Kesin: kopma anında GPS'i kısan uygulama değildi (basınç kaydı sürüyor, yani tam güç istenmişti; uyku,
    yeniden açılma, ısı yok). `CLBackgroundActivitySession`'ın olup olmaması fark etmiyor.
  - Doğruluk üç sabit kademede: 2 m, 8 m, 14 m. 2 m, hız sabitken bizden bağımsız açılıp kapanıyor:
    başka bir şey (açık navigasyon ya da CarPlay) daha güçlü konum istiyor. **Tahmin, kanıtlanmadı.**
  - Biz yalnızca `Best` ve `otherNavigation` istiyorduk. Artık araçta `BestForNavigation` ve
    `automotiveNavigation` (`Engine.isDriving`: algılayıcı 2 dk geç kaldığı için hızdan da anlaşılır).
    Kopmayı bitirdiği **doğrulanmadı**; pil ve ısı bedeli de ölçülmedi.
  - Günlüğe yeni notlar: "gps: en üst güç", "uydu koptu: … sn", "konum: araçtan (CarPlay)".
    2 m kademesi görülen 26 Aralık'ta da iki kısa kopma var: güç tek neden olmayabilir.
- iPhone **0.20.2** (derleme 56) TestFlight'ta.
  Kullanıcı ham günlük atıp "araç sürüşü çok kötü
  çizilmiş" dedi. Neden: yolun başında uydu 2,5 dk kaybolmuş; telefon birkaç saniyede bir ±30-100 m'lik ağ
  konumu vermiş, kaybolurken ve dönerken konum bir saniyede 20-45 m sıçramış, hepsi olduğu gibi birleştirilmiş.
  Artık araçta sıçramanın çevresindeki kaba ölçümler komşularının gidişine oturtulur (`Engine.drifted`,
  `DriftTests`; eski kod bu denemede kalıyor). `engineVersion` 6: geçmiş günler de yeniden çizilir. Eski üç
  günlükte iz en çok 8 m oynadı. Denenip bırakılan: pencereyi "hızsız ölçüm var mı"ya göre seçmek
  (`coarseMost` denemesi kaldı); şimdi ölçüm sıklığına göre. Uydunun olmadığı yerde hangi sokaktan
  geçildiği bilinemez, çizgi yalnızca düzgün geçer.
- **Aynı günlükten:** sürüş arkada, ısı 0, saatte 25 sn işlemci. GPS günün %8'inde açık. Arkada bellek
  çoğunlukla 50-250 MB; önde Bugün'de en çok 658 MB (yüksek, bakılacak). Isı 2 yalnızca telefon şarjda ve
  uygulama uyurken görüldü. Uygulama gün içinde 8 kez yeniden açıldı (nedeni günlükten belli değil),
  en uzun sessizlik 35 dk (şarjdayken).
- iPhone **0.20.1** (derleme 55) TestFlight'ta; "Kayıt ve veri" geçti (iş 52165632334;
  ilk turda Mac'in bağlantısı kopmuştu, günlüğü yok): 0.20.0'ın ekranlarında görülen iki kusur
  (Yerler kartı, kayıtlar okunurken açtığı ekrandan az il sayıyordu; açıklama yarım kartta listeyi
  aşağı itiyordu).
- iPhone **0.20.0** (derleme 54), sadeleştirme: TestFlight'ta. Ekranlar benzeticide düzgün.
  Kullanıcı HTML örneğini görüp onayladı, **"Pasaport'a dokunmadan"** dedi: oradaki kartlar seçilen
  döneme göre değişiyor, Yerler'de karşılığı yok. Hiçbir özellik silinmedi:
  - Gezilen Bölgeler + Keşif Haritası + Şehirlerim + İlkler → `VisitedView` (Gezdiğim Yerler).
    Sıra ve sisli harita menüde, seçim hatırlanır; Pasaport'un Damgalar kartı ilk gidiş sırasıyla açar.
  - Uçuşlarım + Yollarım → `TravelsView` (Yolculuklar). İki liste ekran açık kaldıkça saklanır.
  - Yerler: Durduğum Yerler'in dönemi (hafta/ay/yıl/tümü) bölümün menüsünde; ilk satır "Şu An
    Bulunduğunuz Yer". Geçmiş: Kaynak ve Fotoğraflardan, Süz menüsünde.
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
  ortalanır (`Coordinator.leaving`). Benzeticide üç dönüş denemesinde de doğru yere geldi.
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
  Noktalar soluk kaldığı için irileştirildi (0.19.1'de). 0.18.5'ten sonra eklenen küçük yedek önlemi (`ham` klasörü) de bunun içinde.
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
  açılmaz olduğu söylendi; aylık kendiliğinden yükleme için "şimdilik kalsın" dedi (27 Aralık), yeniden sorulmaz.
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

- **Sıradaki adım:** bir hafta kullanım: yolda kopma olursa o günün ham günlüğü ("uydu koptu" notu). Yanlış
  sokağa oturan yer olursa o günün ham günlüğü istenir. Bu arada Bugün'ün öndeki belleği.
- 0.20.0'da sadeleşen Yerler rahat mı, aradığını bulamadığı bir şey var mı?
- 0.19.3'te yolculuğa dokununca kartın yarıya inmesi, geri dönünce büyümesi rahat mı?
- 0.19.1'de kayıt adları (nereden nereye) anlaşılır mı? Harita açılışta yanlış yerde kalıyor mu?
- 0.19.0'da çizgi kalınlığı iyi mi, kesikli/noktalı stilde harita akıcı mı?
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
