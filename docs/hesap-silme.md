# Hesap silme

Spark planında Cloud Functions yok. Silme, oturum açmış kullanıcının kuralların izin verdiği belgeleri tek tek silmesiyle olur. Bir adım hata verirse silme durmaz; adın adı günlüğe ve (mobilde) Crashlytics'e yazılır. Aynı ad, hesap hâlâ açıksa bir sonraki oturumda yeniden denenir. Kullanıcı belgesi silinemezse Auth hesabı silinmez.

## Kuralların sildirdiği veriler

- `users/{uid}` profili, `private/account`, `private/loginEmail`, `private/ebeveyn`, `private/ebeveynPin`, `private/ebeveynDeneme`
- `usernames/{ad}`, `usernameHolds/{ad}`, `pendingProfiles/{uid}`
- Kendi gönderileri, beğenileri, yorumları ve `begeniOdulleri`
- Kendi takip, engel, rety ve bildirim kayıtları; karşı taraftaki ayna kayıt (takipçi / engellenen)
- Kendi mesajları. Sohbet belgesi kalır, bu kullanıcı için `hiddenBy` yazılır
- Kendi açtığı, durumu `pending` olan şikayetler
- Kendi destek talepleri

## Spark'ta silinemeyen artıklar

Bunlar kasıtlıdır; hesap sahibi silemez.

- Başkasının açtığı şikayet (`reports`, hedef kullanıcı veya kapanmış kayıt). Kanıt moderasyonda kalır.
- Karşı tarafın sohbet mesajı ve sohbet belgesinin kendisi.
- Başka hesaplardaki `likedPosts` anlık görüntüsü (o kişi bu profili beğenmişse).
- `hesapSilmeGeriBildirimleri` (yalnız moderatör siler).
- Auth kullanıcısı silindikten sonra kuralların reddettiği artıklar. Oturum kapandığı için yeniden deneme de biter; temizlik moderatör veya konsol işidir.
- Storage kullanılmıyor; silinecek dosya yok.
