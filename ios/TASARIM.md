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

- Bütün listeler sistemin gruplu listesidir (`screenList()`); elle kart,
  çerçeve, gölge ve renk geçişi yoktur.
- Gün, yolculuk, yer, not, kayıt: hepsi aynı satırdır (`ItemRow`): simge,
  başlık, tek satır alt yazı, sağda **tek** değer.
- Yan yana en çok üç ölçü durur (`MetricRow`).
- Seçenekler sistemin parçalı düğmesi (`Segments`) ya da menüsüdür.
- Çubukta en çok iki düğme olur; gerisi menüye girer.

## Renk

- Vurgu sistemin mavisidir. İzler haritada mavidir; yalnızca tek günün
  haritasında yolculuklar ulaşım türünün rengindedir.
- Kırmızı yalnızca geri alınması zor işlerde ve hatada, turuncu uyarıda.

## Davranış

- Dört sekme: Bugün, Geçmiş, Yerler, Özet. Arama Geçmiş'in içindedir.
- Kayıt sürekli açık kalan bir ayardır: düğme değil, Bugün'ün ilk bölümündeki
  "Konum Kaydı" anahtarıdır; kapatırken onay istenir.
- Düğme ve menü adlarında her sözcük büyük harfle başlar ("Tümünü Gör");
  cümlelerde başlamaz.

`ios/deneme/tasarim.sh` elle punto, renk geçişi ve elle çerçeve kullanımını
denetler; GitHub her göndermede çalıştırır.
