// Web dışı platformlar: bildirim yok.
import 'package:flutter/foundation.dart';

import 'web_bildirim_platform.dart';

WebBildirimPlatform olustur() => _YokPlatform();

class _YokPlatform implements WebBildirimPlatform {
  @override
  bool get destekleniyor => false;

  @override
  String get izin => 'denied';

  @override
  Future<String> izinIste() async => 'denied';

  @override
  bool get sekmeOdakta => true;

  @override
  bool get sekmeGorunur => true;

  @override
  VoidCallback gorunurlukDinle(VoidCallback degisti) => () {};

  @override
  bool goster({
    required String baslik,
    required String govde,
    required String etiket,
    required VoidCallback tiklandi,
  }) =>
      false;
}