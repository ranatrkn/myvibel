# Web önbellek

`scripts/deploy-web.ps1` çalıştırılmadan, betik ve Flutter 3.19 worker şablonu okunarak bakıldı.

## Deploy sonrası düzen

Betik `flutter build web` çıktısını `build/web/app/` altına taşır. Sonra `assets/` ve `main.dart.js` dosyasını `app/v/<sürüm>/` altına alır ve `index.html` içindeki `assetBase` ile `var entry = 'main.dart.js'` satırını bu adrese çevirir. `flutter_service_worker.js` yerinde, `/app/flutter_service_worker.js` olarak kalır. Betik worker metnini yeniden yazmaz.

Flutter worker'ı derleme anında üretir. `CORE` listesi sabittir: `main.dart.js`, `index.html`, varsa `assets/AssetManifest.bin.json` ve `assets/FontManifest.json` (`flutter_tools` `web.dart`). `RESOURCES` anahtarları da çıktı köküne göredir (`main.dart.js`, `assets/...`), `/app/v/<sürüm>/` değildir.

`firebase.json` içinde `/app/**` dosya yoksa `/app/index.html` döner. `/app/main.dart.js` ve `/app/assets/...` deploy sonrası yoktur.

## Worker zarar vermiyor

Worker'ın `fetch` işleyicisi `respondWith` çağırmaz, istek anahtarı `RESOURCES` içinde değilse tarayıcıya bırakır (`flutter_service_worker.js` şablonu). Kayıt `/app/flutter_service_worker.js` olduğu için kapsam `/app/` dir. Gerçek isteklerin anahtarı `app/v/<sürüm>/main.dart.js` biçimindedir. Bu anahtar `RESOURCES`'ta yoktur. Worker sürüm klasöründeki dosyayı önbellekten vermez ve eski derlemeyi orada tutamaz.

`install` içindeki `cache.addAll(CORE)` göreli adresi `/app/main.dart.js` ve `/app/assets/...` yapar. Rewrite bu adreslere 200 ile `index.html` döndürebilir; HTML, cache'e bu URL ile yazılabilir. `fetch` o URL'nin anahtarını (`app/main.dart.js`) `RESOURCES`'ta bulamadığı için bu kaydı sayfaya döndürmez. Uygulama o URL'yi de istemez; giriş adresi sürüm klasörüdür.

`RESOURCES` anahtarlarını `/app/main.dart.js` ile hizalamak bu HTML kaydını servis etmeye başlar. Yapılmamalı.

## Hızlı açılış ve eski derlemenin kalmaması

İkisini de worker sağlamaz.

- `/app/index.html` ve `/app/` `Cache-Control: no-cache, no-store`. Kabuk her seferinde taze gelir ve o derlemenin `entry` / `assetBase` adresini taşır.
- `/app/v/**` `Cache-Control: public, max-age=31536000, immutable` (bu kural, dosyada daha yukarıdaki `/app/**/*.js` no-cache kuralından sonra gelir; aynı başlıkta son eşleşen uygulanır). Tekrar ziyarette sürüm klasöründeki JS ve asset yeniden inmez.
- Yeni yayın yeni bir `/app/v/<sürüm>/` yolu açar. Eski yol immutable kalır, kabuk ona işaret etmeyi bırakır.

Worker kaydı, sürüm değişince `controllerchange` ile en fazla bir yenileme yapar. Önbelleğin doğrusu hosting başlıklarıdır.

`build/web` içinde 4 Aralık tarihli `app/` ile sonraki kök derleme yan yana durabilir. Klasör gitignore'dadır; yayın betiği derlemeden önce `build/web` siler.
