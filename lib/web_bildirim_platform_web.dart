// Web: tarayıcı Notification API'si (sayfa bağlamında; sunucu/push yok).
// ignore_for_file: avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:js_util' as js_util;

import 'package:flutter/foundation.dart';

import 'web_bildirim_platform.dart';

WebBildirimPlatform olustur() => _WebPlatform();

class _WebPlatform implements WebBildirimPlatform {
  @override
  bool get destekleniyor => html.Notification.supported;

  @override
  String get izin {
    if (!destekleniyor) return 'denied';
    return html.Notification.permission ?? 'default';
  }

  @override
  Future<String> izinIste() async {
    if (!destekleniyor) return 'denied';
    try {
      return await html.Notification.requestPermission();
    } catch (e) {
      debugPrint('Bildirim izni istenemedi: $e');
      return izin;
    }
  }

  @override
  bool get sekmeOdakta {
    final gizli = html.document.hidden ?? false;
    if (gizli) return false;
    try {
      return js_util.callMethod<bool>(html.document, 'hasFocus', const []);
    } catch (_) {
      return true;
    }
  }

  @override
  bool get sekmeGorunur => !(html.document.hidden ?? false);

  @override
  VoidCallback gorunurlukDinle(VoidCallback degisti) {
    final abone = html.document.onVisibilityChange.listen((_) => degisti());
    return () => abone.cancel();
  }

  @override
  bool goster({
    required String baslik,
    required String govde,
    required String etiket,
    required VoidCallback tiklandi,
  }) {
    if (!destekleniyor || izin != 'granted') return false;
    try {
      final taban = html.document.baseUri ?? html.window.location.href;
      final simge = Uri.parse(taban).resolve('icons/Icon-192.png').toString();
      final n = html.Notification(
        baslik,
        body: govde,
        tag: etiket,
        icon: simge,
      );
      n.onClick.first.then((_) {
        try {
          js_util.callMethod<void>(html.window, 'focus', const []);
        } catch (_) {}
        n.close();
        tiklandi();
      });
      return true;
    } catch (e) {
      // Mobil tarayıcılar Notification() kurucusuna izin vermez.
      debugPrint('Tarayıcı bildirimi gösterilemedi: $e');
      return false;
    }
  }
}