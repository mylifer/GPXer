# Tasarım kuralları (iPhone)

Örnek alınan düzen Apple'ın Arkadaş Bul uygulamasıdır: arkada harita, önünde
kart, kartın altında sekmeler. Kural basittir: **sistemde karşılığı olan şey
elle çizilmez.** Ortak parçalar `Ekranlar/Design.swift` içindedir.

## Yazı

Yalnızca sistem yazı biçimleri kullanılır; elle punto, harf aralığı, dar ya da
tamamı büyük harf yazı yoktur. Böylece yazı boyutu ayarı her yerde çalışır.

| Nerede | Biçim |
| --- | --- |
| Sekme başlığı | gezinme çubuğunun büyük başlığı |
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
  yalnızca en üstte **bir** tane olur (günün kartı, Gezilen Bölgeler).
- Gün, yolculuk, yer, not, kayıt: hepsi aynı satırdır (`ItemRow`): simge,
  başlık, tek satır alt yazı, sağda **tek** değer.
- Geçmiş'te satırın simgesi, günün izinin küçük resmidir (`RouteThumb`).
  Bilgisayardan gelen kayıt satırda ve haritada mordur, alt yazısı bilgisayar
  simgesiyle başlar; telefonunki telefon simgesiyle.
- Yan yana en çok dört ölçü durur (`CardFacts`).
- Seçenekler sistemin parçalı düğmesi (`Segments`) ya da menüsüdür.
- Çubukta en çok iki düğme olur; gerisi menüye girer.

## Renk

- Vurgu sistemin mavisidir. İzler haritada mavidir; yalnızca tek günün
  haritasında yolculuklar ulaşım türünün rengindedir.
- Kırmızı yalnızca geri alınması zor işlerde ve hatada, turuncu uyarıda.

## Pasaport

Uygulamanın görsel ekranı: renkli kartlar (`PassportArt.swift`). Kuralı şudur:
**her kartın resmi kullanıcının verisinden çizilir** (izlerin haritası, ilk
gidişlerin damgaları, gezilen iller, yılın günleri, en uzun günün yolu). Süs için görsel ve
renk eklenmez; bir kart bir renk ailesidir. Yazılar yukarıdaki ölçekten gelir.
Arkadaki harita bu sekmede uydu görüntüsüdür.

## Hız

- Çizimler ve toplamlar ana iş parçacığında hazırlanmaz: `Task.detached` hesaplar,
  ekran yalnızca hazır yolu boyar. Canlandırma bir kez, açılışta çalışır
  (`Rolling`, `Drawn`, `arrives`); süren animasyon ve zamanlayıcı yoktur.
- Ekranlar arşivin `edition` sayısı değişmedikçe yeniden hesaplamaz.
- Arkadayken arşiv okunmaz, harita durur.

## Davranış

- Kart yarım ya da tam boyda durur; hangi boydan olursa olsun kısa bir çekiş
  kapatmaya yeter, yalnızca harita ve gezinme çubuğu kalır. Sekmeye dokununca kart o sekmeyle açılır. Seçimler `Nav`'da durduğu için kaldığı yerden açılır.

- Dört sekme: Bugün, Geçmiş, Yerler, Pasaport. Arama Geçmiş'in içindedir.
- Kayıt sürekli açık kalan bir ayardır: düğme değil, Bugün'ün ilk bölümündeki
  "Konum Kaydı" anahtarıdır; kapatırken onay istenir.
- Düğme ve menü adlarında her sözcük büyük harfle başlar ("Tümünü Gör");
  cümlelerde başlamaz.

`ios/deneme/tasarim.sh` elle punto, renk geçişi ve elle çerçeve kullanımını
denetler; GitHub her göndermede çalıştırır.
