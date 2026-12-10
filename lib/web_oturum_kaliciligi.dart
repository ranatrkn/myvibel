// Web: "Beni hatırla" kutusu ve oturumun kalıcılığı (LOCAL / SESSION).
//
// Neden varsayılan SESSION: ortak bilgisayarda (özellikle 15–17 yaş
// hesaplarında) tarayıcı kapanınca oturum da kapanmalı. "Beni hatırla"
// seçiliyse oturum LOCAL tutulur (WhatsApp Web gibi); bu durumda açık
// sekmede tarayıcı bildirimi de çıkar.
//
// Yaş giriş ekranında bilinmez. Bu yüzden:
//  * kullanıcı kutuyu KENDİSİ değiştirdiyse seçimi aynen uygulanır;
//  * kutuya dokunmadıysa (varsayılan işaretli) giriş anında SESSION kalır,
//    hesabın yaşı sunucudan okununca 18+ ise LOCAL'e yükseltilir, 18 yaş
//    altıysa SESSION olarak kalır.
// Firebase JS setPersistence'ı oturum açıkken çağırınca mevcut kullanıcıyı
// yeni depoya taşır (PersistenceUserManager.setPersistence), yani geçiş o
// anki oturum için de geçerli olur.
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Giriş ekranındaki kutunun durumu.
@immutable
class BeniHatirlaTercihi {
  const BeniHatirlaTercihi({this.hatirla = true, this.dokunuldu = false});

  /// Kutu işaretli mi (varsayılan: işaretli).
  final bool hatirla;

  /// Kullanıcı kutuyu kendisi değiştirdi mi.
  final bool dokunuldu;

  BeniHatirlaTercihi kutuDegisti(bool yeni) =>
      BeniHatirlaTercihi(hatirla: yeni, dokunuldu: true);

  /// Yaş bilinmeden, giriş anında uygulanacak kalıcılık.
  /// Varsayılan işaret (dokunulmamış) yaş doğrulanana kadar SESSION sayılır.
  bool get girisAnindaKalici => hatirla && dokunuldu;

  /// Yaş bilindikten sonraki nihai kalıcılık.
  bool kaliciMi({required bool yasAltiMi}) {
    if (!hatirla) return false;
    if (yasAltiMi && !dokunuldu) return false;
    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is BeniHatirlaTercihi &&
      other.hatirla == hatirla &&
      other.dokunuldu == dokunuldu;

  @override
  int get hashCode => Object.hash(hatirla, dokunuldu);
}

class WebOturumKaliciligi {
  WebOturumKaliciligi._();

  static const prefsHatirla = 'web_beni_hatirla';
  static const prefsDokunuldu = 'web_beni_hatirla_dokunuldu';
  static const prefsKalici = 'web_oturum_kalici';
  static const prefsYasBekliyor = 'web_oturum_yas_bekliyor_ms';

  /// Giriş yapıldıktan sonra yaş kontrolünün geçerli kalacağı süre.
  static const yasBeklemeSuresi = Duration(minutes: 10);

  /// Şu an uygulanan kalıcılık LOCAL mı. Tarayıcı bildirimleri buna bağlı.
  static final ValueNotifier<bool> kalici = ValueNotifier<bool>(false);

  /// Testlerde kIsWeb yerine.
  @visibleForTesting
  static bool? webZorla;

  /// Testlerde gerçek Firebase yerine.
  @visibleForTesting
  static Future<void> Function(bool kalici)? uygulayiciZorla;

  /// Testlerde zaman.
  @visibleForTesting
  static DateTime Function() simdi = DateTime.now;

  static bool get _web => webZorla ?? kIsWeb;

  static bool _girisGorulduMu = false;
  static StreamSubscription<User?>? _authAbonelik;

  static Future<BeniHatirlaTercihi> tercihOku() async {
    final prefs = await SharedPreferences.getInstance();
    return BeniHatirlaTercihi(
      hatirla: prefs.getBool(prefsHatirla) ?? true,
      dokunuldu: prefs.getBool(prefsDokunuldu) ?? false,
    );
  }

  static Future<void> tercihYaz(BeniHatirlaTercihi t) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefsHatirla, t.hatirla);
    await prefs.setBool(prefsDokunuldu, t.dokunuldu);
  }

  /// Açılışta: son nihai kalıcılığı uygula. Kayıt yoksa SESSION.
  static Future<void> baslangic() async {
    if (!_web) return;
    final prefs = await SharedPreferences.getInstance();
    final kayitli = prefs.getBool(prefsKalici) ?? false;
    await _uygula(kayitli);
    _authiDinle();
  }

  /// Giriş denemesinden hemen önce (e-posta, Google, Apple).
  static Future<void> girisOncesi(BeniHatirlaTercihi t) async {
    if (!_web) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      prefsYasBekliyor,
      simdi().millisecondsSinceEpoch,
    );
    await tercihYaz(t);
    await _uygula(t.girisAnindaKalici);
  }

  /// Giriş başarısız/iptal: yaş kontrolü beklemesin.
  static Future<void> girisIptal() async {
    if (!_web) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(prefsYasBekliyor);
    if (_oturumYok()) {
      await _uygula(false);
    }
  }

  /// Hesabın yaşı sunucudan okununca (her oturum açışta bir kez işler).
  static Future<void> yasBelirlendi({required bool yasAltiMi}) async {
    if (!_web) return;
    final prefs = await SharedPreferences.getInstance();
    final ms = prefs.getInt(prefsYasBekliyor);
    if (ms == null) return;
    await prefs.remove(prefsYasBekliyor);
    final gecen = simdi().millisecondsSinceEpoch - ms;
    if (gecen < 0 || gecen > yasBeklemeSuresi.inMilliseconds) return;
    final t = await tercihOku();
    await _uygula(t.kaliciMi(yasAltiMi: yasAltiMi));
  }

  /// Oturum kapandı: her şeyi temizle, sonraki giriş/kayıt SESSION başlasın.
  static Future<void> oturumKapandi() async {
    if (!_web) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(prefsYasBekliyor);
    await _uygula(false);
  }

  static void _authiDinle() {
    if (_authAbonelik != null) return;
    try {
      _authAbonelik = FirebaseAuth.instance.authStateChanges().listen((user) {
        if (user != null) {
          _girisGorulduMu = true;
        } else if (_girisGorulduMu) {
          // Yalnızca gerçek çıkışta (açılışta null gelmesi LOCAL'i bozmasın).
          _girisGorulduMu = false;
          unawaited(oturumKapandi());
        }
      });
    } catch (e) {
      debugPrint('Oturum kalıcılığı auth dinleyicisi: $e');
    }
  }

  static Future<void> _uygula(bool lokal) async {
    var uygulandi = lokal;
    try {
      final zorla = uygulayiciZorla;
      if (zorla != null) {
        await zorla(lokal);
      } else {
        await FirebaseAuth.instance.setPersistence(
          lokal ? Persistence.LOCAL : Persistence.SESSION,
        );
      }
    } catch (e) {
      debugPrint('Auth persistence: $e');
      uygulandi = false;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefsKalici, uygulandi);
    kalici.value = uygulandi;
  }

  @visibleForTesting
  static void testIcinSifirla() {
    _authAbonelik?.cancel();
    _authAbonelik = null;
    _girisGorulduMu = false;
    kalici.value = false;
    webZorla = null;
    uygulayiciZorla = null;
    simdi = DateTime.now;
  }
}

/// Oturum açık mı; testte Firebase yoksa "yok" sayılır.
bool _oturumYok() {
  try {
    return FirebaseAuth.instance.currentUser == null;
  } catch (_) {
    return true;
  }
}