# Ebeveyn kontrolü

15–17 yaş kapısı hesap sahibinin kendisindedir. Spark planında Cloud Functions yoktur. Doğrulama, istemcinin yazdığı batch'in kurallarda tutmasıyla olur.

## Belgeler

Hepsi `users/{uid}/private/` altında, yalnız sahip yazar.

- `ebeveyn` okunur. Limit, UTC günü, kullanılan dakika, deneme sayısı, kilit bitişi, son onay, varsa `sifirlaMs`. PIN özeti burada yoktur.
- `ebeveynPin` okunmaz. Özet (`sha256`), deneme, kilit, onay zamanı, varsa `sifirlaMs`.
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

## Kilit süresi

Beşinci yanlış denemede kilit yaklaşık 15 dakikadır. Ekranda "Çok fazla yanlış deneme. X dakika sonra tekrar dene." yazar. X, `kilitBitisMs` değerine kalan süredir; yukarı yuvarlanır, en az 1. Kilitliyken yeni yanlış deneme sayacı artmaz. Doğru PIN kilit sırasında da geçerlidir.

## PIN'i unuttum (48 saat)

Çocuk da hesap sahibi olduğu için sıfırlama isteğini açabilir. Ebeveyn, 48 saat dolmadan doğru PIN ile isteği iptal eder.

İstek `sifirlaMs` alanına yazılır. Değer ya `request.time.toMillis()` ya da `FieldValue.serverTimestamp()` (kurallarda `request.time`) olabilir. Başka bir zaman reddedilir; geriye tarih atılamaz. İstemci milisaniyeyi önceden bilemediği için sunucu damgası yazar. Özet belgesi okunamadığı için kalan süre, okunabilen `ebeveyn` belgesindeki aynı alandan gösterilir.

- İstek yalnız `sifirlaMs` yokken veya 0 iken açılır. Beklerken yeniden yazılamaz, kısaltılamaz.
- Yanlış PIN, dakika sayacı ve istek yazısı `sifirlaMs` değerini değiştiremez.
- Doğru PIN `sifirlaMs` değerini 0 yapar. Stok uygulama bunu yalnız bekleyen istek varken yazar. Eski kurallar bilinmeyen alanı reddettiği için normal PIN, limit ve dakika yazıları alanı göndermez.
- 48 saat (`172800000` ms) dolunca eski PIN sorulmadan yeni özet yazılabilir. `pinDeneme` ve `kilitBitisMs` 0 olur. `limitDk`, `kullanilanDk`, `gun` ve `pinVar` değişmez. Limit bu sürenin tamamında geçerlidir. Kilit aktif olsa da 48 saat dolunca sıfırlama çalışır.
- 48 saatten önce eski PIN olmadan `pinOzet` değişimi reddedilir.

Eski kurallar yayındayken "PIN'i unuttum" veya erken sıfırlama `permission-denied` alır. Bu, yanlış PIN denemesi sayılmaz. Kullanıcıya "Sıfırlama isteği şu an kaydedilemedi. Daha sonra tekrar dene." gösterilir.

## Yayın sırası

Önce bu istemci, hemen ardından kurallar. İstemci, bekleyen istek yokken `sifirlaMs` yazmaz; eski kurallar normal PIN akışını kesmez. Kurallar önden giderse "PIN'i unuttum" kaydı reddedilir, mevcut PIN akışı durur. Sıfırlama ancak kurallar yayındıktan sonra işler.

## Başka sınırlar

- Süre ancak istemci `dakikaEkle` yazarsa artar. Yamalı istemci dakikayı hiç yazmayabilir. Kurallar, PIN'siz düşürmeyi ve limit değiştirmeyi keser.
- Gün sınırı UTC gece yarısıdır (Türkiye'de 03:00).
- Üç ebeveyn belgesi, kullanıcı belgesi dururken silinemez.
- İlk oluşturma PIN'sizse limit 90'dır. Telefonu ilk eline alan PIN'i koyar.
- Çevrimdışı ekran son okumanın önbelleğini gösterebilir. Önbellek kaynak değildir.
