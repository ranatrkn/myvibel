# MyVibel v2: animasyon + ses senkronu

## Dosyalar
| Olay | Lottie (720x720, şeffaf, 60 fps) | Süre | Ses (OGG / MP3) | Ses süresi |
|---|---|---|---|---|
| Seviye atlama kutlaması | `vibel-kutlama.json` | 2,25 sn | `sfx/vibel-kutlama.ogg` | 2,4 sn |
| 5→6 yumurtadan çıkış | `vibel-evrim-5-6.json` | 5,6 sn | `sfx/vibel-evrim-5-6.ogg` | 6,2 sn |
| 10→11 evrim | `vibel-evrim-10-11.json` | 4,8 sn | `sfx/vibel-evrim-10-11.ogg` | 5,4 sn |
| 20→21 evrim | `vibel-evrim-20-21.json` | 4,8 sn | `sfx/vibel-evrim-20-21.ogg` | 5,4 sn |

`drop-in/assets/animations/` klasöründeki dosyalar uygulamanın bugün kullandığı adları taşır
(`vibel-kutlama.json`, `vibel-levelup-5-6-text-parlak.json`, `...10-11-text-parlak.json`, `...20-21-text-parlak.json`).
Kopyalanınca `maskot_lottie_view.dart` değişmeden yeni animasyonları oynatır. Sesler `drop-in/assets/sounds/` içinde.

## Senkron kuralı (tek kural)
Her ses dosyası kendi animasyonunun **0. karesinden** başlayacak şekilde hazırlandı. Önemli anlar
(çatlaklar, siluet değişimleri, flaş, başlık) sese karesine kadar işlendi. Sesi, Lottie `forward()` çağrıldığı
anda başlatmak yeterli; ek gecikme vermeyin.

- Kutlama: ses = `_KutlamaSahnesi` içindeki `_SeviyeGecisAnimasyonu` `_kontrol.forward()` anı.
- Evrim: ses = `_GecisPerdesi` içindeki `_SeviyeGecisAnimasyonu` `_kontrol.forward()` anı.
- Ses animasyondan ~0,6 sn uzun (parıltı kuyruğu). Animasyon bitip perde kapanınca sesi kesmeyin,
  kendi bitsin. Kullanıcı X ile kapatırsa sesi 150 ms'de kısarak durdurun.
- Lottie'yi kompozisyonun kendi 60 fps hızıyla oynatın (`frameRate: FrameRate.composition` veya
  `FrameRate.max`). 30 fps'e sabitlenirse hareketler takılır.

## Önemli zaman noktaları (saniye)
- 10→11 ve 20→21: 0,23 beyaza dönüş başlar · 1,07 siluet değişimleri başlar (hızlanarak 1,47 / 1,80 / 2,07 / 2,30 / 2,50 / 2,65 / 2,78 / 2,88) · **3,10 flaş** · 3,53 başlık
- 5→6: 0,4 / 1,4 / 2,4 sallanma turları · 0,57–3,03 çatlaklar · 2,4–3,57 yükselen enerji · **3,57 patlama** · 4,07 başlık
- Kutlama: 0,0 patlama + çan (melodi 0,04–0,25), parıltı kuyruğu ~2,2 sn'ye kadar

## Flutter kodu (öneri; repo henüz değiştirilmedi)
`pubspec.yaml` içinde ses paketi yok. Örneğin `audioplayers: ^6.1.0` ekleyip `assets/sounds/` klasörünü
assets listesine ekleyin. `_SeviyeGecisAnimasyonuState` içinde:

```dart
final _ses = AudioPlayer();

String? _sesYolu(String asset) {
  if (asset.endsWith('vibel-kutlama.json')) return 'sounds/vibel-kutlama.ogg';
  if (asset.contains('5-6')) return 'sounds/vibel-evrim-5-6.ogg';
  if (asset.contains('10-11')) return 'sounds/vibel-evrim-10-11.ogg';
  if (asset.contains('20-21')) return 'sounds/vibel-evrim-20-21.ogg';
  return null;
}

// _yukle() içinde, composition hazır olunca:
final yol = _sesYolu(widget.asset);
await _ses.setReleaseMode(ReleaseMode.release);
if (yol != null) await _ses.setSource(AssetSource(yol));   // önceden yükle
_kontrol.forward();
if (yol != null) unawaited(_ses.resume());                  // aynı karede başlat

// dispose(): _ses.dispose();  (perde kapanınca sesin kuyruğu kesilmesin istiyorsanız
// AudioPlayer'ı State dışında tutun ve kuyruğu bitince serbest bırakın)
```
iOS'ta sessiz mod düğmesine uyması için `AudioContext` ile `AVAudioSessionCategory.ambient` kullanın.
Böylece kullanıcının müziğini kesmez.

## Ses lisansı
Tüm sesler `sfx.py` ile numpy kullanılarak sıfırdan sentezlendi: sinüs/çan parçalı sesleri, filtrelenmiş
gürültü ve sentetik yankı. Hiçbir örnek, kayıt ya da üçüncü taraf ses kullanılmadı. Melodi, genel bir
yükselen majör üçlü arpejidir (La-Do#-Mi-La); herhangi bir oyun müziğini taklit etmez. Sesler MyVibel'e
aittir, istenirse CC0 olarak da yayımlanabilir.

Telefon hoparlörü için miks: 140 Hz altı kesildi, 3,2 kHz civarı hafif öne çıkarıldı, hafif kompresör
uygulandı, ses yüksekliği -14 LUFS / -1 dBTP'ye ayarlandı.
