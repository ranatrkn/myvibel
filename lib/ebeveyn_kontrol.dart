import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:myvibel/google_giris_servis.dart';
import 'package:myvibel/legal_pages.dart';
import 'package:myvibel/vibe_snackbar.dart';
import 'package:myvibel/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 15–17 yaş günlük süresi ve ebeveyn PIN'i.
///
/// Ayar ve kullanım `users/{uid}/private/ebeveyn` belgesindedir (yalnız sahip
/// okur). PIN özeti ayrı bir belgededir ve istemci onu okuyamaz. Tahmin
/// `ebeveynDeneme` belgesine sunucu zaman damgasıyla yazılır; eski özet
/// yeniden oynatılamaz. Ayrıntı: `docs/ebeveyn-kontrol.md`.
///
/// 5 yanlış denemeden sonra 15 dakika kilit, yalnız bu uygulama yanlış
/// denemeyi kendi yazar ise oluşur. Yamalı istemci sayacı atlayabilir.
/// Yeni PIN en az 6 hanedir; eski 4 haneli PIN doğrulamada durur.
///
/// Garanti etmediği şey: süre ancak uygulama yazarsa artar. Değiştirilmiş bir
/// istemci dakikayı hiç yazmayabilir. Kurallar düşürmeyi ve PIN'siz limit
/// değişimini keser; stok uygulamanın site verisini silmesini veya başka
/// tarayıcıyı keser. Gün sınırı UTC gece yarısıdır (Türkiye'de 03:00).
class EbeveynKontrol {
  EbeveynKontrol._();

  static const varsayilanDk = 90;
  static const minDk = 15;
  static const maxDk = 180;
  static const yeniPinMinHane = 6;
  static const _kilitMs = 15 * 60 * 1000;
  static const _denemeTavan = 5;

  /// Ekranda gösterilen deneme tavanı. Kayıt yolu `_denemeTavan` kullanır.
  static const denemeTavanGoster = _denemeTavan;
  static const sifirlamaSureMs = 48 * 60 * 60 * 1000;
  static const sifirlamaKaydedilemedi =
      'Sıfırlama isteği şu an kaydedilemedi. Daha sonra tekrar dene.';

  /// Kilit bitişine kalan dakika, yukarı yuvarlanır, en az 1.
  static String kilitMesaji(int kilitBitisMs, {int? simdi}) {
    final now = simdi ?? DateTime.now().millisecondsSinceEpoch;
    var dakika = ((kilitBitisMs - now) + 59999) ~/ 60000;
    if (dakika < 1) dakika = 1;
    return 'Çok fazla yanlış deneme. $dakika dakika sonra tekrar dene.';
  }

  static int sifirlaMsOku(dynamic value) {
    if (value is Timestamp) return value.millisecondsSinceEpoch;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return 0;
  }

  static bool sifirlamaHazirMi(int sifirlaMs, {int? simdi}) {
    if (sifirlaMs <= 0) return false;
    final now = simdi ?? DateTime.now().millisecondsSinceEpoch;
    return now >= sifirlaMs + sifirlamaSureMs;
  }

  static String kalanSureYazisi(int hedefMs, {int? simdi}) {
    final now = simdi ?? DateTime.now().millisecondsSinceEpoch;
    final kalan = hedefMs - now;
    if (kalan <= 0) return '0 dakika';
    final toplamDk = (kalan + 59999) ~/ 60000;
    final saat = toplamDk ~/ 60;
    final dk = toplamDk % 60;
    if (saat <= 0) return '$dk dakika';
    if (dk == 0) return '$saat saat';
    return '$saat saat $dk dakika';
  }

  static String sifirlamaBilgiMetni(int sifirlaMs, {int? simdi}) {
    final kalan = kalanSureYazisi(sifirlaMs + sifirlamaSureMs, simdi: simdi);
    return 'PIN 48 saat sonra sıfırlanacak. Bu sürede süre limiti geçerli kalır. '
        'Kalan süre: $kalan.';
  }

  static final FirebaseFirestore _db = FirebaseFirestore.instance;
  static final Map<String, Future<void>> _hazir = {};

  static String _pinAnahtar(String uid) => 'ebeveyn_pin_$uid';
  static String _sureAnahtar(String uid) => 'ebeveyn_sure_dk_$uid';
  static String _kullanimAnahtar(String uid, String gun) =>
      'ebeveyn_kullanim_${uid}_$gun';
  static String _onbellekAnahtar(String uid) => 'ebeveyn_onbellek_$uid';

  static DocumentReference<Map<String, dynamic>> _ayarRef(String uid) =>
      _db.collection('users').doc(uid).collection('private').doc('ebeveyn');

  static DocumentReference<Map<String, dynamic>> _pinRef(String uid) =>
      _db.collection('users').doc(uid).collection('private').doc('ebeveynPin');

  static DocumentReference<Map<String, dynamic>> _denemeRef(String uid) => _db
      .collection('users')
      .doc(uid)
      .collection('private')
      .doc('ebeveynDeneme');

  static int utcGun([DateTime? now]) =>
      (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch ~/ 86400000;

  static String _gunKodu([DateTime? now]) {
    final d = now ?? DateTime.now();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  /// [eski] true: taşınan yerel özet (`uid` yok). Yeni PIN'ler uid bağlar.
  static String pinOzeti(String uid, String pin, {bool eski = false}) {
    final ham = eski ? 'myvibel-ebeveyn:$pin' : 'myvibel-ebeveyn:$uid:$pin';
    return sha256.convert(utf8.encode(ham)).toString();
  }

  static int _int(dynamic value, int varsayilan) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return varsayilan;
  }

  static Future<void> hazirla(String uid) {
    return _hazir.putIfAbsent(uid, () => _sunucuyuHazirla(uid));
  }

  static Future<void> _sunucuyuHazirla(String uid) async {
    final ref = _ayarRef(uid);
    final snap = await ref.get();
    if (snap.exists) {
      await _yerelAyarlariSil(uid);
      await _onbellegeYaz(uid, snap.data());
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final eskiPin = prefs.getString(_pinAnahtar(uid)) ?? '';
    final eskiLimit = prefs.getInt(_sureAnahtar(uid));
    final eskiKullanim = _yerelKullanim(prefs, uid);
    if (eskiPin.isNotEmpty) {
      await _pinBelgesiKur(
        uid: uid,
        ozet: eskiPin,
        sema: 1,
        limit: (eskiLimit ?? varsayilanDk).clamp(minDk, maxDk),
        kullanim: eskiKullanim,
      );
    } else {
      await _varsayilanKur(uid, kullanim: eskiKullanim);
    }
    await _yerelAyarlariSil(uid);
  }

  static int _yerelKullanim(SharedPreferences prefs, String uid) {
    final bugun = prefs.getInt(_kullanimAnahtar(uid, _gunKodu())) ?? 0;
    final dun = DateTime.now().subtract(const Duration(days: 1));
    final onceki = prefs.getInt(_kullanimAnahtar(uid, _gunKodu(dun))) ?? 0;
    final deger = bugun > onceki ? bugun : onceki;
    return deger.clamp(0, 24 * 60);
  }

  static Future<void> _varsayilanKur(String uid, {required int kullanim}) async {
    await _ayarRef(uid).set({
      'limitDk': varsayilanDk,
      'gun': utcGun(),
      'kullanilanDk': kullanim.clamp(0, 24 * 60),
      'pinVar': false,
      'pinDeneme': 0,
      'kilitBitisMs': 0,
      'sonOnayMs': 0,
      'sema': 2,
    });
    await _onbellegeYaz(uid, {
      'limitDk': varsayilanDk,
      'kullanilanDk': kullanim,
    });
  }

  static Future<void> _pinBelgesiKur({
    required String uid,
    required String ozet,
    required int sema,
    required int limit,
    required int kullanim,
  }) async {
    final batch = _db.batch();
    batch.set(_pinRef(uid), {
      'pinOzet': ozet,
      'pinDeneme': 0,
      'kilitBitisMs': 0,
      'onayMs': 0,
    });
    batch.set(_ayarRef(uid), {
      'limitDk': limit.clamp(minDk, maxDk),
      'gun': utcGun(),
      'kullanilanDk': kullanim.clamp(0, 24 * 60),
      'pinVar': true,
      'pinDeneme': 0,
      'kilitBitisMs': 0,
      'sonOnayMs': 0,
      'sema': sema,
    });
    await batch.commit();
  }

  static Future<void> _yerelAyarlariSil(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final anahtarlar = prefs
        .getKeys()
        .where(
          (k) =>
              k == _pinAnahtar(uid) ||
              k == _sureAnahtar(uid) ||
              k.startsWith('ebeveyn_kullanim_${uid}_'),
        )
        .toList();
    for (final anahtar in anahtarlar) {
      await prefs.remove(anahtar);
    }
  }

  static Future<void> _onbellegeYaz(String uid, Map<String, dynamic>? veri) async {
    if (veri == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _onbellekAnahtar(uid),
      jsonEncode({
        'limitDk': _int(veri['limitDk'], varsayilanDk),
        'kullanilanDk': _int(veri['kullanilanDk'], 0),
        'gun': _int(veri['gun'], utcGun()),
        'pinVar': veri['pinVar'] == true,
        'kilitBitisMs': _int(veri['kilitBitisMs'], 0),
      }),
    );
  }

  static Future<Map<String, dynamic>?> _onbellekOku(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final ham = prefs.getString(_onbellekAnahtar(uid));
    if (ham == null || ham.isEmpty) return null;
    try {
      final cozulen = jsonDecode(ham);
      if (cozulen is Map) return Map<String, dynamic>.from(cozulen);
    } catch (_) {}
    return null;
  }

  /// Yalnız görüntüleme (limit göstergesi vb.). Önbelleğe düşebilir; PIN
  /// kararı için kullanılmaz.
  static Future<Map<String, dynamic>?> _ayarOku(String uid) async {
    try {
      await hazirla(uid);
      final snap = await _ayarRef(uid).get();
      final veri = snap.data();
      if (veri != null) await _onbellegeYaz(uid, veri);
      return veri;
    } catch (_) {
      return _onbellekOku(uid);
    }
  }

  /// PIN kararı için yalnız sunucudaki ayar. Önbellek veya cihaz önbelleği
  /// kullanılmaz: bayat "pinVar: false" ilk kurulum yolunu açıp girilen PIN'i
  /// doğrulamadan kaydettirirdi. Sunucuya ulaşılamazsa hata fırlatır.
  static Future<Map<String, dynamic>?> _ayarOkuSunucudan(String uid) async {
    await hazirla(uid);
    final snap = await _ayarRef(uid).get(const GetOptions(source: Source.server));
    final veri = snap.data();
    if (veri != null) await _onbellegeYaz(uid, veri);
    return veri;
  }

  static Future<int> gunlukLimitDk(String uid) async {
    final veri = await _ayarOku(uid);
    return _int(veri?['limitDk'], varsayilanDk).clamp(minDk, maxDk);
  }

  static Future<int> bugunKullanilanDk(String uid) async {
    final veri = await _ayarOku(uid);
    if (veri == null) return 0;
    if (_int(veri['gun'], 0) != utcGun()) return 0;
    return _int(veri['kullanilanDk'], 0);
  }

  /// Sunucudaki "PIN belirlenmiş mi". Ulaşılamazsa null (bilinmiyor):
  /// önbellekteki bayat "false" ile ilk kurulum ekranı gösterilmez.
  static Future<bool?> pinVarMiSunucudan(String uid) async {
    try {
      final veri = await _ayarOkuSunucudan(uid);
      if (veri == null) return null;
      return veri['pinVar'] == true;
    } catch (e) {
      debugPrint('Ebeveyn PIN durumu okunamadı: $e');
      return null;
    }
  }

  /// Süre doldu mu? Gün UTC günü değilse kullanım 0 sayılır.
  static bool limitDolduMu({
    required int limitDk,
    required int kullanilanDk,
    required int gun,
    required int bugun,
  }) {
    final kullanilan = gun == bugun ? kullanilanDk : 0;
    return kullanilan >= limitDk;
  }

  /// Başarı şeklindeki batch sunucuda kabul edildikten sonra, sunucudaki
  /// ayarın sonOnayMs değeri bu denemede yazılan onay damgasına eşit mi?
  /// Eşit değilse PIN doğru sayılmaz.
  static bool pinOnayiSunucudaMi({
    required int yazilanOnayMs,
    required Map<String, dynamic>? sunucuAyar,
  }) {
    if (sunucuAyar == null) return false;
    final son = sunucuAyar['sonOnayMs'];
    if (son is! num) return false;
    return son.toInt() == yazilanOnayMs;
  }

  static Stream<DocumentSnapshot<Map<String, dynamic>>> ayarAkisi(String uid) {
    return _ayarRef(uid).snapshots(includeMetadataChanges: true);
  }

  static Future<int> kilitBitisMs(String uid) async {
    final veri = await _ayarOku(uid);
    return _int(veri?['kilitBitisMs'], 0);
  }

  /// Yanlış deneme sayacı (0–5). `ebeveynDeneme` yazılınca aynalanan
  /// `pinDeneme`. Yalnız okuma; kayıt yolu değişmez.
  /// Görüntüleme. Ulaşılamazsa null. PIN yazma yolunu çağırmaz.
  static Future<Map<String, dynamic>?> ayarSunucudan(String uid) async {
    try {
      return await _ayarOkuSunucudan(uid);
    } catch (e) {
      debugPrint('Ebeveyn ayarı okunamadı: $e');
      return null;
    }
  }

  static Future<int> pinDenemeSayisi(String uid) async {
    try {
      final veri = await _ayarOkuSunucudan(uid);
      return _int(veri?['pinDeneme'], 0).clamp(0, _denemeTavan);
    } catch (e) {
      debugPrint('Ebeveyn deneme sayısı okunamadı: $e');
      final veri = await _ayarOku(uid);
      return _int(veri?['pinDeneme'], 0).clamp(0, _denemeTavan);
    }
  }

  /// Stok uygulama her dakika bir kez çağırır. Kurallar en fazla +15 ve
  /// gün dönüşünde sıfırlamaya izin verir; düşürmeye izin vermez.
  static Future<void> dakikaEkle(String uid, int dakika) async {
    if (dakika <= 0) return;
    final adim = dakika > 15 ? 15 : dakika;
    try {
      await hazirla(uid);
      await _db.runTransaction((tx) async {
        final snap = await tx.get(_ayarRef(uid));
        final veri = snap.data();
        if (veri == null) return;
        final bugun = utcGun();
        final gun = _int(veri['gun'], bugun);
        if (gun != bugun) {
          tx.update(_ayarRef(uid), {
            'gun': bugun,
            'kullanilanDk': adim,
          });
          return;
        }
        final kullanilan = _int(veri['kullanilanDk'], 0);
        tx.update(_ayarRef(uid), {
          'kullanilanDk': (kullanilan + adim).clamp(0, 24 * 60),
        });
      });
    } catch (e) {
      debugPrint('Ebeveyn dakikası yazılamadı: $e');
    }
  }

  /// null dönerse PIN kabul edildi. Aksi halde kullanıcıya gösterilecek metin.
  static Future<String?> pinVeSureKaydet({
    required String uid,
    required String pin,
    required int dakika,
    String? yeniPin,
  }) async {
    Map<String, dynamic>? veri;
    try {
      veri = await _ayarOkuSunucudan(uid);
    } catch (e) {
      debugPrint('Ebeveyn ayarı sunucudan okunamadı: $e');
      return 'Bağlantı yok. Tekrar dene.';
    }
    if (veri == null) return 'Bağlantı yok. Tekrar dene.';
    final limit = dakika.clamp(minDk, maxDk);
    if (veri['pinVar'] != true) {
      final aday = (yeniPin ?? pin).trim();
      if (aday.length < yeniPinMinHane) {
        return 'PIN en az 6 hane olmalı.';
      }
      if (_int(veri['gun'], 0) != utcGun()) {
        await dakikaEkle(uid, 1);
      }
      try {
        final batch = _db.batch();
        batch.set(_pinRef(uid), {
          'pinOzet': pinOzeti(uid, aday),
          'pinDeneme': 0,
          'kilitBitisMs': 0,
          'onayMs': 0,
        });
        batch.update(_ayarRef(uid), {
          'pinVar': true,
          'sema': 2,
          'limitDk': limit,
          'pinDeneme': 0,
          'kilitBitisMs': 0,
        });
        await batch.commit();
      } on FirebaseException catch (e) {
        debugPrint('Ebeveyn PIN kurulamadı: $e');
        return 'Kaydedilemedi. Tekrar dene.';
      }
      return null;
    }
    return _pinliYaz(
      uid: uid,
      pin: pin,
      veri: veri,
      limitDk: limit,
      kullanilanDk: _int(veri['kullanilanDk'], 0),
      yeniPin: yeniPin,
    );
  }

  static Future<String?> pinIleKullanimDusur(String uid, String pin) async {
    Map<String, dynamic>? veri;
    try {
      veri = await _ayarOkuSunucudan(uid);
    } catch (e) {
      debugPrint('Ebeveyn ayarı sunucudan okunamadı: $e');
      return 'Bağlantı yok. Tekrar dene.';
    }
    if (veri == null) return 'Bağlantı yok. Tekrar dene.';
    if (veri['pinVar'] != true) {
      return 'Önce bir PIN belirlenmeli.';
    }
    final kullanilan = _int(veri['kullanilanDk'], 0);
    final dusen = (kullanilan - 30).clamp(0, 24 * 60);
    return _pinliYaz(
      uid: uid,
      pin: pin,
      veri: veri,
      limitDk: _int(veri['limitDk'], varsayilanDk),
      kullanilanDk: dusen,
    );
  }

  static Future<String?> _pinliYaz({
    required String uid,
    required String pin,
    required Map<String, dynamic> veri,
    required int limitDk,
    required int kullanilanDk,
    String? yeniPin,
  }) async {
    final simdi = DateTime.now().millisecondsSinceEpoch;
    final sema = _int(veri['sema'], 2);
    final adayYeni = yeniPin?.trim() ?? '';
    if (adayYeni.isNotEmpty && adayYeni.length < yeniPinMinHane) {
      return 'PIN en az 6 hane olmalı.';
    }
    final ozet = pinOzeti(uid, pin, eski: sema == 1);
    final yeniOzet = adayYeni.isNotEmpty ? pinOzeti(uid, adayYeni) : null;
    // Eski kurallar bilinmeyen alanı reddeder. sifirlaMs yalnız bekleyen
    // istek varken, doğru PIN iptalinde 0 yazılır.
    final istegiSil = sifirlaMsOku(veri['sifirlaMs']) > 0;
    try {
      final batch = _db.batch();
      batch.set(_denemeRef(uid), {
        'ozet': ozet,
        'zaman': FieldValue.serverTimestamp(),
      });
      final pinYaz = <String, dynamic>{
        'onayMs': simdi,
        'pinDeneme': 0,
        'kilitBitisMs': 0,
      };
      if (yeniOzet != null) pinYaz['pinOzet'] = yeniOzet;
      if (istegiSil) pinYaz['sifirlaMs'] = 0;
      batch.update(_pinRef(uid), pinYaz);
      final ayarYaz = <String, dynamic>{
        'sonOnayMs': simdi,
        'pinDeneme': 0,
        'kilitBitisMs': 0,
        'pinVar': true,
        'limitDk': limitDk.clamp(minDk, maxDk),
        'kullanilanDk': kullanilanDk.clamp(0, 24 * 60),
        'sema': yeniOzet != null ? 2 : sema,
      };
      if (istegiSil) ayarYaz['sifirlaMs'] = 0;
      batch.update(_ayarRef(uid), ayarYaz);
      await batch.commit();
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') {
        debugPrint('Ebeveyn PIN yazısı: $e');
        return 'Kaydedilemedi. Tekrar dene.';
      }
      return _yanlisDenemeyiYaz(uid: uid, ozet: ozet, veri: veri);
    }
    // Kurallar yanlış PIN'in başarı şeklini reddeder (tools/firestore-rules:
    // ebeveyn-yanlis-pin-basari-sekli-red). Yine de sonucu sunucudan doğrula:
    // sonOnayMs bu denemenin damgası değilse doğru sayma.
    Map<String, dynamic>? sunucu;
    try {
      final snap =
          await _ayarRef(uid).get(const GetOptions(source: Source.server));
      sunucu = snap.data();
    } catch (e) {
      debugPrint('Ebeveyn PIN onayı okunamadı: $e');
      return 'PIN doğrulanamadı. Bağlantını kontrol edip tekrar dene.';
    }
    if (pinOnayiSunucudaMi(yazilanOnayMs: simdi, sunucuAyar: sunucu)) {
      return null;
    }
    return _yanlisDenemeyiYaz(uid: uid, ozet: ozet, veri: veri);
  }

  /// Yanlış PIN: taze deneme özeti + sayaç +1 (5'te kilit). Kurallar bu
  /// şekli kabul eder; sayaç yazılamazsa da kullanıcıya hata döner.
  static Future<String?> _yanlisDenemeyiYaz({
    required String uid,
    required String ozet,
    required Map<String, dynamic> veri,
  }) async {
    final simdi = DateTime.now().millisecondsSinceEpoch;
    final kilit = _int(veri['kilitBitisMs'], 0);
    if (kilit > simdi) {
      return kilitMesaji(kilit, simdi: simdi);
    }
    final kilitGecti = kilit > 0 && kilit <= simdi;
    final taban = kilitGecti ? 0 : _int(veri['pinDeneme'], 0);
    final deneme = taban + 1;
    final yeniKilit =
        deneme >= _denemeTavan ? simdi + _kilitMs : (kilitGecti ? 0 : kilit);
    try {
      final batch = _db.batch();
      batch.set(_denemeRef(uid), {
        'ozet': ozet,
        'zaman': FieldValue.serverTimestamp(),
      });
      batch.update(_pinRef(uid), {
        'pinDeneme': deneme,
        'kilitBitisMs': yeniKilit,
      });
      batch.update(_ayarRef(uid), {
        'pinDeneme': deneme,
        'kilitBitisMs': yeniKilit,
      });
      await batch.commit();
    } on FirebaseException catch (e) {
      debugPrint('Ebeveyn deneme sayacı: $e');
    }
    if (deneme >= _denemeTavan) {
      return kilitMesaji(yeniKilit, simdi: simdi);
    }
    return 'PIN hatalı.';
  }

  /// Bekleyen sıfırlama isteği. Yanlış PIN sayacı bu yola girmez.
  /// null: istek yazıldı veya zaten vardı. Aksi halde alan altı metin.
  static Future<String?> sifirlamaIstegiOlustur(String uid) async {
    Map<String, dynamic>? veri;
    try {
      veri = await _ayarOkuSunucudan(uid);
    } catch (e) {
      debugPrint('Ebeveyn sıfırlama okunamadı: $e');
      return sifirlamaKaydedilemedi;
    }
    if (veri == null || veri['pinVar'] != true) {
      return sifirlamaKaydedilemedi;
    }
    if (sifirlaMsOku(veri['sifirlaMs']) > 0) return null;
    try {
      final batch = _db.batch();
      final damga = FieldValue.serverTimestamp();
      batch.update(_pinRef(uid), {'sifirlaMs': damga});
      batch.update(_ayarRef(uid), {'sifirlaMs': damga});
      await batch.commit();
    } on FirebaseException catch (e) {
      debugPrint('Ebeveyn sıfırlama isteği: $e');
      return sifirlamaKaydedilemedi;
    }
    return null;
  }

  /// 48 saat dolmuş istekle yeni PIN. Limit ve kullanım yazılmaz.
  /// Red, yanlış deneme sayılmaz.
  static Future<String?> pinSifirlaYeniPin({
    required String uid,
    required String yeniPin,
  }) async {
    final aday = yeniPin.trim();
    if (aday.length < yeniPinMinHane) {
      return 'PIN en az 6 hane olmalı.';
    }
    Map<String, dynamic>? veri;
    try {
      veri = await _ayarOkuSunucudan(uid);
    } catch (e) {
      debugPrint('Ebeveyn sıfırlama okunamadı: $e');
      return sifirlamaKaydedilemedi;
    }
    final sifirla = sifirlaMsOku(veri?['sifirlaMs']);
    if (!sifirlamaHazirMi(sifirla)) return sifirlamaKaydedilemedi;
    try {
      final batch = _db.batch();
      batch.update(_pinRef(uid), {
        'pinOzet': pinOzeti(uid, aday),
        'pinDeneme': 0,
        'kilitBitisMs': 0,
        'sifirlaMs': 0,
      });
      batch.update(_ayarRef(uid), {
        'pinDeneme': 0,
        'kilitBitisMs': 0,
        'sifirlaMs': 0,
        'sema': 2,
      });
      await batch.commit();
    } on FirebaseException catch (e) {
      debugPrint('Ebeveyn PIN sıfırlama: $e');
      return sifirlamaKaydedilemedi;
    }
    return null;
  }
}

class EbeveynSureKapisi extends StatefulWidget {
  const EbeveynSureKapisi({super.key, required this.child});

  final Widget child;

  @override
  State<EbeveynSureKapisi> createState() => _EbeveynSureKapisiState();
}

class _EbeveynSureKapisiState extends State<EbeveynSureKapisi>
    with WidgetsBindingObserver {
  Timer? _timer;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _ayarAkisi;
  bool _limitDoldu = false;
  String? _dinlenenUid;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_dinlemeyiKur());
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      unawaited(_tik());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _ayarAkisi?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_tik());
  }

  Future<void> _dinlemeyiKur() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid == _dinlenenUid) return;
    _dinlenenUid = uid;
    try {
      await EbeveynKontrol.hazirla(uid);
    } catch (e) {
      debugPrint('Ebeveyn ayarı hazırlanamadı: $e');
    }
    if (!mounted || _dinlenenUid != uid) return;
    await _ayarAkisi?.cancel();
    _ayarAkisi = EbeveynKontrol.ayarAkisi(uid).listen(
      (snap) {
        final veri = snap.data();
        if (veri == null || !mounted) return;
        // Sunucunun reddettiği (ör. yanlış PIN) iyimser yerel yazıyı sayma.
        if (snap.metadata.hasPendingWrites) return;
        final limit =
            EbeveynKontrol._int(veri['limitDk'], EbeveynKontrol.varsayilanDk);
        final gun = EbeveynKontrol._int(veri['gun'], 0);
        final kullanilan =
            EbeveynKontrol._int(veri['kullanilanDk'], 0);
        final doldu = EbeveynKontrol.limitDolduMu(
          limitDk: limit,
          kullanilanDk: kullanilan,
          gun: gun,
          bugun: EbeveynKontrol.utcGun(),
        );
        if (doldu == _limitDoldu) return;
        setState(() => _limitDoldu = doldu);
      },
      onError: (Object e) {
        debugPrint('Ebeveyn ayar akışı: $e');
      },
    );
  }

  Future<void> _tik() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    await EbeveynKontrol.dakikaEkle(uid, 1);
  }

  @override
  Widget build(BuildContext context) {
    // Altındaki uygulama sökülmez: üstüne opak bir "süre doldu" katmanı
    // konur. Böylece açık sayfalar/route'lar korunur ve limit değişince
    // (sunucu onayıyla) katman kalkar, uygulama kaldığı yerden sürer.
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (_limitDoldu)
          const Positioned.fill(
            child: EbeveynSureDolduEkrani(),
          ),
      ],
    );
  }
}

class EbeveynSureDolduEkrani extends StatelessWidget {
  const EbeveynSureDolduEkrani({super.key});

  @override
  Widget build(BuildContext context) {
    final vibe = context.vibe;
    // Opak katman: alttaki uygulama görünmez, arkada siyah boşluk kalmaz.
    // Dokunuşları yutar; alttaki uygulamaya geçmez.
    return BlockSemantics(
      child: Material(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: DecoratedBox(
          decoration: vibe.gradientDecoration(),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.hourglass_bottom, size: 48),
                  const SizedBox(height: 16),
                  Text(
                    'Günlük kullanım süresi doldu.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Ebeveyn PIN’i ile ek süre verilebilir veya günlük süre '
                    'değiştirilebilir. Süre yarın sıfırlanır.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: () => ebeveynPinIleSureAc(context),
                    child: const Text('Ebeveyn PIN ile aç'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () => ebeveynAyarPaneliniAc(context),
                    child: const Text('Süreyi değiştir (PIN gerekir)'),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => tekSeferContactYasItiraz(context),
                    child: const Text('İtiraz et'),
                  ),
                  TextButton(
                    onPressed: () => GoogleGirisServis.oturumuKapat(),
                    child: const Text('Çıkış yap'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

void tekSeferContactYasItiraz(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => const ContactPage(ilkKategori: 'yas_itiraz'),
    ),
  );
}

Future<bool> ebeveynPinIleSureAc(BuildContext context) async {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return false;
  final pinVar = await EbeveynKontrol.pinVarMiSunucudan(uid);
  if (!context.mounted) return false;
  if (pinVar == null) {
    vibeSnackbarGoster(context, 'Bağlantı yok. Tekrar dene.',
        tip: VibeMesajTipi.hata);
    return false;
  }
  if (!pinVar) {
    // PIN yokken girilen değer doğrulanmaz, yeni PIN olarak kaydedilir.
    // Bunu "PIN doğru" sayma: panel sonucu kilit açma sonucu değildir.
    vibeSnackbarGoster(
      context,
      'Henüz ebeveyn PIN’i belirlenmemiş. Önce PIN belirle.',
      tip: VibeMesajTipi.uyari,
    );
    await ebeveynAyarPaneliniAc(context);
    return false;
  }
  final acildi = await showDialog<bool>(
    context: context,
    builder: (ctx) => _PinGirisDialog(uid: uid),
  );
  return acildi == true;
}

/// PIN yanlışsa veya kilitte SnackBar yerine alan altı metin. Başka hatalarda null.
Future<String?> _pinAlaniMesaji(String uid, String hata) async {
  if (hata.startsWith('Çok fazla yanlış deneme.')) return hata;
  final kilit = hata.startsWith('Çok fazla deneme');
  final yanlis = hata.startsWith('PIN hatalı');
  if (!kilit && !yanlis) return null;
  if (kilit) {
    final bitis = await EbeveynKontrol.kilitBitisMs(uid);
    return EbeveynKontrol.kilitMesaji(bitis);
  }
  final deneme = await EbeveynKontrol.pinDenemeSayisi(uid);
  final kalan = (EbeveynKontrol.denemeTavanGoster - deneme)
      .clamp(0, EbeveynKontrol.denemeTavanGoster);
  if (kalan <= 0) {
    final bitis = await EbeveynKontrol.kilitBitisMs(uid);
    return EbeveynKontrol.kilitMesaji(bitis);
  }
  return 'PIN hatalı. Kalan deneme: $kalan';
}

Future<bool> ebeveynAyarPaneliniAc(BuildContext context) async {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return false;
  final pinVarSunucu = await EbeveynKontrol.pinVarMiSunucudan(uid);
  final mevcutSure = await EbeveynKontrol.gunlukLimitDk(uid);
  if (!context.mounted) return false;
  if (pinVarSunucu == null) {
    vibeSnackbarGoster(context, 'Bağlantı yok. Tekrar dene.',
        tip: VibeMesajTipi.hata);
    return false;
  }
  final pinVar = pinVarSunucu;
  var sifirlaMs = 0;
  String? baslangicHata;
  if (pinVar) {
    final ayar = await EbeveynKontrol.ayarSunucudan(uid);
    if (!context.mounted) return false;
    sifirlaMs = EbeveynKontrol.sifirlaMsOku(ayar?['sifirlaMs']);
    final kilit = EbeveynKontrol.sifirlaMsOku(ayar?['kilitBitisMs']);
    if (kilit > DateTime.now().millisecondsSinceEpoch) {
      baslangicHata = EbeveynKontrol.kilitMesaji(kilit);
    }
  }

  final pinCtrl = TextEditingController();
  final yeniPinCtrl = TextEditingController();
  var dakika = mevcutSure.toDouble();
  var kaydedildi = false;
  var kaydediliyor = false;
  String? pinHata = baslangicHata;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          16 + MediaQuery.of(ctx).viewInsets.bottom,
        ),
        child: StatefulBuilder(
          builder: (ctx, setLocal) {
            final simdiPanel = DateTime.now().millisecondsSinceEpoch;
            final hazir = pinVar &&
                EbeveynKontrol.sifirlamaHazirMi(sifirlaMs, simdi: simdiPanel);
            final bekliyor = pinVar && sifirlaMs > 0 && !hazir;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Ebeveyn kontrolleri',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Günlük süre varsayılan 90 dakikadır. Değiştirmek için PIN gerekir. '
                  'Gerçek para harcaması yoktur.',
                ),
                const SizedBox(height: 12),
                if (pinVar && !hazir)
                  TextField(
                    controller: pinCtrl,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    maxLength: 8,
                    decoration: InputDecoration(
                      labelText: 'Mevcut PIN',
                      errorText: pinHata,
                      errorStyle: const TextStyle(color: Colors.red),
                      errorMaxLines: 3,
                    ),
                  ),
                if (bekliyor)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      EbeveynKontrol.sifirlamaBilgiMetni(
                        sifirlaMs,
                        simdi: simdiPanel,
                      ),
                    ),
                  ),
                if (pinVar && !hazir && !bekliyor)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: kaydediliyor
                          ? null
                          : () async {
                              setLocal(() => kaydediliyor = true);
                              final hata =
                                  await EbeveynKontrol.sifirlamaIstegiOlustur(
                                uid,
                              );
                              if (!ctx.mounted) return;
                              if (hata != null) {
                                setLocal(() {
                                  pinHata = hata;
                                  kaydediliyor = false;
                                });
                                return;
                              }
                              final ayar =
                                  await EbeveynKontrol.ayarSunucudan(uid);
                              if (!ctx.mounted) return;
                              final okunan =
                                  EbeveynKontrol.sifirlaMsOku(ayar?['sifirlaMs']);
                              setLocal(() {
                                sifirlaMs = okunan > 0
                                    ? okunan
                                    : DateTime.now().millisecondsSinceEpoch;
                                pinHata = null;
                                kaydediliyor = false;
                              });
                            },
                      child: const Text('PIN\'i unuttum'),
                    ),
                  ),
                TextField(
                  controller: yeniPinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 8,
                  decoration: InputDecoration(
                    labelText: hazir
                        ? 'Yeni PIN (en az 6 hane)'
                        : (pinVar
                            ? 'Yeni PIN (isteğe bağlı, en az 6 hane)'
                            : 'PIN belirle (6–8 hane)'),
                    errorText: hazir ? pinHata : null,
                    errorStyle: const TextStyle(color: Colors.red),
                    errorMaxLines: 3,
                  ),
                ),
                if (hazir)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Günlük süre limiti bu sıfırlamada değişmez.',
                    ),
                  ),
                if (!hazir)
                  Text('Günlük süre: ${dakika.round()} dk'),
                if (!hazir)
                  Slider(
                  min: EbeveynKontrol.minDk.toDouble(),
                  max: EbeveynKontrol.maxDk.toDouble(),
                  divisions: (EbeveynKontrol.maxDk - EbeveynKontrol.minDk) ~/ 5,
                  value: dakika,
                  onChanged: (v) => setLocal(() => dakika = v),
                ),
                FilledButton(
                  onPressed: kaydediliyor
                      ? null
                      : () async {
                    final yeniPin = yeniPinCtrl.text.trim();
                    final pin = pinVar ? pinCtrl.text : yeniPin;
                    if (hazir) {
                      if (yeniPin.length < EbeveynKontrol.yeniPinMinHane) {
                        setLocal(() => pinHata = 'PIN en az 6 hane olmalı.');
                        return;
                      }
                      setLocal(() => kaydediliyor = true);
                      final hata = await EbeveynKontrol.pinSifirlaYeniPin(
                        uid: uid,
                        yeniPin: yeniPin,
                      );
                      if (!ctx.mounted) return;
                      if (hata != null) {
                        yeniPinCtrl.clear();
                        setLocal(() {
                          pinHata = hata;
                          kaydediliyor = false;
                        });
                        return;
                      }
                      kaydedildi = true;
                      Navigator.pop(ctx);
                      return;
                    }
                    if (!pinVar && yeniPin.length < EbeveynKontrol.yeniPinMinHane) {
                      if (ctx.mounted) {
                        vibeSnackbarGoster(
                          ctx,
                          'PIN en az 6 hane olmalı.',
                          tip: VibeMesajTipi.uyari,
                        );
                      }
                      return;
                    }
                    if (pinVar && pin.trim().isEmpty) {
                      if (ctx.mounted) {
                        vibeSnackbarGoster(
                          ctx,
                          'Mevcut PIN gerekli.',
                          tip: VibeMesajTipi.uyari,
                        );
                      }
                      return;
                    }
                    if (yeniPin.isNotEmpty &&
                        yeniPin.length < EbeveynKontrol.yeniPinMinHane) {
                      if (ctx.mounted) {
                        vibeSnackbarGoster(
                          ctx,
                          'PIN en az 6 hane olmalı.',
                          tip: VibeMesajTipi.uyari,
                        );
                      }
                      return;
                    }
                    setLocal(() => kaydediliyor = true);
                    final hata = await EbeveynKontrol.pinVeSureKaydet(
                      uid: uid,
                      pin: pin,
                      dakika: dakika.round(),
                      yeniPin: pinVar && yeniPin.isNotEmpty ? yeniPin : null,
                    );
                    if (!ctx.mounted) return;
                    if (hata != null) {
                      final alan = await _pinAlaniMesaji(uid, hata);
                      if (!ctx.mounted) return;
                      if (alan != null) {
                        pinCtrl.clear();
                        HapticFeedback.vibrate();
                        setLocal(() {
                          pinHata = alan;
                          kaydediliyor = false;
                        });
                        return;
                      }
                      setLocal(() => kaydediliyor = false);
                      vibeSnackbarGoster(
                        ctx,
                        hata,
                        tip: VibeMesajTipi.hata,
                      );
                      return;
                    }
                    kaydedildi = true;
                    Navigator.pop(ctx);
                  },
                  child: const Text('Kaydet'),
                ),
              ],
            );
          },
        ),
      );
    },
  );

  pinCtrl.dispose();
  yeniPinCtrl.dispose();
  return kaydedildi;
}

class _PinGirisDialog extends StatefulWidget {
  const _PinGirisDialog({required this.uid});

  final String uid;

  @override
  State<_PinGirisDialog> createState() => _PinGirisDialogState();
}

class _PinGirisDialogState extends State<_PinGirisDialog> {
  final TextEditingController _ctrl = TextEditingController();
  String? _hata;
  bool _islem = false;
  int _sifirlaMs = 0;
  bool _yuklendi = false;

  bool get _hazir => EbeveynKontrol.sifirlamaHazirMi(_sifirlaMs);

  @override
  void initState() {
    super.initState();
    unawaited(_yukle());
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _yukle() async {
    final ayar = await EbeveynKontrol.ayarSunucudan(widget.uid);
    if (!mounted) return;
    final sifirla = EbeveynKontrol.sifirlaMsOku(ayar?['sifirlaMs']);
    final kilit = EbeveynKontrol.sifirlaMsOku(ayar?['kilitBitisMs']);
    final simdi = DateTime.now().millisecondsSinceEpoch;
    setState(() {
      _sifirlaMs = sifirla;
      _yuklendi = true;
      if (kilit > simdi) _hata = EbeveynKontrol.kilitMesaji(kilit);
    });
  }

  Future<void> _unuttum() async {
    if (_islem) return;
    setState(() => _islem = true);
    final hata = await EbeveynKontrol.sifirlamaIstegiOlustur(widget.uid);
    if (!mounted) return;
    if (hata != null) {
      setState(() {
        _hata = hata;
        _islem = false;
      });
      return;
    }
    final ayar = await EbeveynKontrol.ayarSunucudan(widget.uid);
    if (!mounted) return;
    final okunan = EbeveynKontrol.sifirlaMsOku(ayar?['sifirlaMs']);
    setState(() {
      _sifirlaMs = okunan > 0 ? okunan : DateTime.now().millisecondsSinceEpoch;
      _hata = null;
      _islem = false;
    });
  }

  Future<void> _sifirla() async {
    final pin = _ctrl.text.trim();
    if (pin.length < EbeveynKontrol.yeniPinMinHane) {
      setState(() => _hata = 'PIN en az 6 hane olmalı.');
      return;
    }
    if (_islem) return;
    setState(() => _islem = true);
    final hata = await EbeveynKontrol.pinSifirlaYeniPin(
      uid: widget.uid,
      yeniPin: pin,
    );
    if (!mounted) return;
    if (hata == null) {
      Navigator.pop(context, false);
      return;
    }
    _ctrl.clear();
    setState(() {
      _hata = hata;
      _islem = false;
    });
  }

  Future<void> _gonder() async {
    final pin = _ctrl.text.trim();
    if (pin.isEmpty || _islem) return;
    setState(() => _islem = true);
    final hata = await EbeveynKontrol.pinIleKullanimDusur(widget.uid, pin);
    if (!mounted) return;
    if (hata == null) {
      Navigator.pop(context, true);
      return;
    }
    final alan = await _pinAlaniMesaji(widget.uid, hata);
    if (!mounted) return;
    if (alan != null) {
      _ctrl.clear();
      HapticFeedback.vibrate();
      setState(() {
        _hata = alan;
        _islem = false;
      });
      return;
    }
    setState(() => _islem = false);
    vibeSnackbarGoster(context, hata, tip: VibeMesajTipi.hata);
  }

  @override
  Widget build(BuildContext context) {
    final bekleyenIstek = _sifirlaMs > 0 && !_hazir;
    return AlertDialog(
      title: Text(_hazir ? 'Yeni PIN' : 'Ebeveyn PIN'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _ctrl,
            obscureText: true,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: 8,
            enabled: !_islem,
            decoration: InputDecoration(
              hintText: _hazir ? 'Yeni PIN (en az 6 hane)' : 'PIN',
              errorText: _hata,
              errorStyle: const TextStyle(color: Colors.red),
              errorMaxLines: 3,
            ),
            onSubmitted: (_) => _hazir ? _sifirla() : _gonder(),
          ),
          if (_hazir)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Günlük süre limiti bu sıfırlamada değişmez.'),
            ),
          if (bekleyenIstek)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(EbeveynKontrol.sifirlamaBilgiMetni(_sifirlaMs)),
            ),
          if (_yuklendi && _sifirlaMs == 0)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _islem ? null : _unuttum,
                child: const Text('PIN\'i unuttum'),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _islem ? null : () => Navigator.pop(context, false),
          child: const Text('İptal'),
        ),
        FilledButton(
          onPressed: _islem ? null : (_hazir ? _sifirla : _gonder),
          child: Text(_hazir ? 'Kaydet' : 'Tamam'),
        ),
      ],
    );
  }
}
