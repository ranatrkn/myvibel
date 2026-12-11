// Tarayıcı bildirimi platform katmanı. Yalnızca web'de gerçek iş yapar.
import 'package:flutter/foundation.dart';

import 'web_bildirim_platform_stub.dart'
    if (dart.library.html) 'web_bildirim_platform_web.dart' as impl;

abstract class WebBildirimPlatform {
  /// Tarayıcı Notification API'sini sunuyor mu.
  bool get destekleniyor;

  /// 'default' (sorulmadı), 'granted' ya da 'denied'.
  String get izin;

  /// Tarayıcının izin penceresini açar; yeni durumu döner.
  Future<String> izinIste();

  /// Sekme görünür VE pencere odakta mı (öyleyse bildirim gösterilmez).
  bool get sekmeOdakta;

  /// Sekme görünür mü (arka plan sekmesi değil). Odak aranmaz.
  bool get sekmeGorunur;

  /// Sekme görünürlüğü değişince [degisti] çağrılır; dönen işlev dinlemeyi bırakır.
  VoidCallback gorunurlukDinle(VoidCallback degisti);

  /// Bildirimi gösterir; tıklanınca sekmeyi öne alır ve [tiklandi] çağrılır.
  /// Gösterilemediyse (ör. mobil tarayıcı kısıtı) false döner.
  bool goster({
    required String baslik,
    required String govde,
    required String etiket,
    required VoidCallback tiklandi,
  });
}

WebBildirimPlatform webBildirimPlatformOlustur() => impl.olustur();