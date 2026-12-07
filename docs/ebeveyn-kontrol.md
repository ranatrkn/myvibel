# Ebeveyn kontrolü

15–17 yaş kapısı hesap sahibinin kendisindedir. Spark planında Cloud Functions yoktur. Doğrulama, istemcinin yazdığı batch'in kurallarda tutmasıyla olur.

## Belgeler

Hepsi `users/{uid}/private/` altında, yalnız sahip yazar.

- `ebeveyn` okunur. Limit, UTC günü, kullanılan dakika, deneme sayısı, kilit bitişi, son onay. PIN özeti burada yoktur.
- `ebeveynPin` okunmaz. Özet (`sha256`), deneme, kilit, onay zamanı.
- `ebeveynDeneme` okunmaz. Tahminin özeti ve `zaman`.

Yeni PIN özeti `sha256("myvibel-ebeveyn:" + uid + ":" + pin)`. Telefonda kalmış eski özet, düz metin olmadığı için yeniden tuzlanamaz; şema 1 olarak (`sha256("myvibel-ebeveyn:" + pin)`) taşınır. Çocuk özeti okuyup çevrimdışı kıramaz.

## Replay

Doğru bir girişten sonra deneme belgesinde doğru özet kalır. `getAfter` eski belgeyi de gördüğü için, deneme belgesi aynı istekte yazılmadan pin ve ayar güncellenebiliyordu.

`zaman` alanı `request.time` olmak zorundadır. İstemci bunu `FieldValue.serverTimestamp()` ile yazar. Başka bir saati istemci seçemez. Bayat belge, veya deneme belgesine hiç dokunmadan yapılan pin + ayar batch'i reddedilir. Aynı şart hem pin güncellemesinde hem ayar aynasında hem yanlış sayaç yolunda aranır.

Özeti çocuk okuyamadığı için, taze yazmak zorunda kalınca doğru özeti kopyalayamaz. Özeti zaten bilen (PIN'i bilen) kişi meşru kabul edilir.

## Sayaç, kararlı saldırgana karşı değil

Beş yanlıştan sonra yaklaşık 15 dakika kilit, yalnız stok uygulamanın yanlış tahmini bilerek commit etmesiyle artar. "PIN doğru olabilir" şeklindeki batch reddedilirse hiçbir şey yazılmaz. Yamalı istemci yalnız bu başarı şeklini dener, sayaç hiç artmaz, kilit hiç oluşmaz.

Bunu Spark'ta, Cloud Functions olmadan kapatmanın yolu yoktur. Kural, reddedilen isteğin yan etkisini yazamaz. Doğru PIN kilit sırasında da geçerlidir; çocuk ebeveyni süresiz kilitlemesin diye. Bu, saldırganın sonsuz denemesini durdurmaz.

## Altı hane

Stok uygulama yeni PIN ve PIN değişiminde en az 6 hane ister. Eski 4 haneli PIN doğrulamada çalışmaya devam eder; değiştirilirken yenisi 6 hane olur. Kurallar yalnız özeti görür, hane sayısını zorlayamaz. Yamalı istemci kısa PIN koyabilir.

Altı hane, çevrimiçi tahmin uzayını 10 bin'den 1 milyona çıkarır. Kararlı bir saldırganı bitirmez; stok uygulamada ve dürüst kullanıcıda tahmin maliyetini büyütür.

## Başka sınırlar

- Süre ancak istemci `dakikaEkle` yazarsa artar. Yamalı istemci dakikayı hiç yazmayabilir. Kurallar, PIN'siz düşürmeyi ve limit değiştirmeyi keser.
- Gün sınırı UTC gece yarısıdır (Türkiye'de 03:00).
- Üç ebeveyn belgesi, kullanıcı belgesi dururken silinemez.
- İlk oluşturma PIN'sizse limit 90'dır. Telefonu ilk eline alan PIN'i koyar.
- Çevrimdışı ekran son okumanın önbelleğini gösterebilir. Önbellek kaynak değildir.
