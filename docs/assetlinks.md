# Digital Asset Links — TODO

`https://myvibel.com/.well-known/assetlinks.json` henüz yok. Play App Signing sertifikasının SHA-256 parmak izi olmadan dosya yazılmaz; parmak izi uydurulmaz.

Dosya, Play Console → Uygulama bütünlüğü → Uygulama imzalama sertifikası SHA-256 değeri geldikten sonra şöyle olmalı:

```json
[
  {
    "relation": ["delegate_permission/common.handle_all_urls"],
    "target": {
      "namespace": "android_app",
      "package_name": "com.myvibel.app",
      "sha256_cert_fingerprints": ["PLAY_APP_SIGNING_SHA256_BURAYA"]
    }
  }
]
```

Android uygulamasında `https` App Link intent filtresi de yok. Parmak izi konmadan filtre eklenmez.
