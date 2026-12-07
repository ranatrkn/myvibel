import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:myvibel/google_giris_servis.dart';
import 'package:myvibel/legal_pages.dart';
import 'package:myvibel/vibe_snackbar.dart';
import 'package:myvibel/widgets/vibe_gradient_scaffold.dart';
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

  static Future<bool> pinVarMi(String uid) async {
    final veri = await _ayarOku(uid);
    return veri?['pinVar'] == true;
  }

  static Stream<DocumentSnapshot<Map<String, dynamic>>> ayarAkisi(String uid) {
    return _ayarRef(uid).snapshots();
  }

  static Future<int> kilitBitisMs(String uid) async {
    final veri = await _ayarOku(uid);
    return _int(veri?['kilitBitisMs'], 0);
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
    final veri = await _ayarOku(uid);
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
    final veri = await _ayarOku(uid);
    if (veri == null || veri['pinVar'] != true) {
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
    final kilit = _int(veri['kilitBitisMs'], 0);
    final sema = _int(veri['sema'], 2);
    final adayYeni = yeniPin?.trim() ?? '';
    if (adayYeni.isNotEmpty && adayYeni.length < yeniPinMinHane) {
      return 'PIN en az 6 hane olmalı.';
    }
    final ozet = pinOzeti(uid, pin, eski: sema == 1);
    final yeniOzet = adayYeni.isNotEmpty ? pinOzeti(uid, adayYeni) : null;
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
      batch.update(_pinRef(uid), pinYaz);
      batch.update(_ayarRef(uid), {
        'sonOnayMs': simdi,
        'pinDeneme': 0,
        'kilitBitisMs': 0,
        'pinVar': true,
        'limitDk': limitDk.clamp(minDk, maxDk),
        'kullanilanDk': kullanilanDk.clamp(0, 24 * 60),
        'sema': yeniOzet != null ? 2 : sema,
      });
      await batch.commit();
      return null;
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') {
        debugPrint('Ebeveyn PIN yazısı: $e');
        return 'Kaydedilemedi. Tekrar dene.';
      }
    }
    if (kilit > simdi) {
      return 'Çok fazla deneme. Bir süre sonra tekrar dene.';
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
      return 'Çok fazla deneme. 15 dakika sonra tekrar dene.';
    }
    return 'PIN hatalı.';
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
    _ayarAkisi = EbeveynKontrol.ayarAkisi(uid).listen((snap) {
      final veri = snap.data();
      if (veri == null || !mounted) return;
      final limit = EbeveynKontrol._int(veri['limitDk'], EbeveynKontrol.varsayilanDk);
      final gun = EbeveynKontrol._int(veri['gun'], 0);
      final kullanilan = gun == EbeveynKontrol.utcGun()
          ? EbeveynKontrol._int(veri['kullanilanDk'], 0)
          : 0;
      setState(() => _limitDoldu = kullanilan >= limit);
    });
  }

  Future<void> _tik() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    await EbeveynKontrol.dakikaEkle(uid, 1);
  }

  @override
  Widget build(BuildContext context) {
    if (!_limitDoldu) return widget.child;
    return _SureDolduEkrani(onPinIleAc: () async {});
  }
}

class _SureDolduEkrani extends StatelessWidget {
  const _SureDolduEkrani({required this.onPinIleAc});

  final Future<void> Function() onPinIleAc;

  @override
  Widget build(BuildContext context) {
    return VibeGradientScaffold(
      body: SafeArea(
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
                'Ebeveyn PIN’i ile süre artırılabilir. Süre yarın sıfırlanır.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () async {
                  final oldu = await ebeveynPinIleSureAc(context);
                  if (oldu) await onPinIleAc();
                },
                child: const Text('Ebeveyn PIN ile aç'),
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
  final pinVar = await EbeveynKontrol.pinVarMi(uid);
  if (!context.mounted) return false;
  if (!pinVar) {
    return ebeveynAyarPaneliniAc(context);
  }
  final pin = await _pinSor(context, 'Ebeveyn PIN');
  if (pin == null) return false;
  final hata = await EbeveynKontrol.pinIleKullanimDusur(uid, pin);
  if (hata != null && context.mounted) {
    vibeSnackbarGoster(context, hata, tip: VibeMesajTipi.hata);
  }
  return hata == null;
}

Future<bool> ebeveynAyarPaneliniAc(BuildContext context) async {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return false;
  final pinVar = await EbeveynKontrol.pinVarMi(uid);
  final mevcutSure = await EbeveynKontrol.gunlukLimitDk(uid);
  if (!context.mounted) return false;

  final pinCtrl = TextEditingController();
  final yeniPinCtrl = TextEditingController();
  var dakika = mevcutSure.toDouble();
  var kaydedildi = false;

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
                if (pinVar)
                  TextField(
                    controller: pinCtrl,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    maxLength: 8,
                    decoration: const InputDecoration(
                      labelText: 'Mevcut PIN',
                    ),
                  ),
                TextField(
                  controller: yeniPinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 8,
                  decoration: InputDecoration(
                    labelText: pinVar
                        ? 'Yeni PIN (isteğe bağlı, en az 6 hane)'
                        : 'PIN belirle (6–8 hane)',
                  ),
                ),
                Text('Günlük süre: ${dakika.round()} dk'),
                Slider(
                  min: EbeveynKontrol.minDk.toDouble(),
                  max: EbeveynKontrol.maxDk.toDouble(),
                  divisions: (EbeveynKontrol.maxDk - EbeveynKontrol.minDk) ~/ 5,
                  value: dakika,
                  onChanged: (v) => setLocal(() => dakika = v),
                ),
                FilledButton(
                  onPressed: () async {
                    final yeniPin = yeniPinCtrl.text.trim();
                    final pin = pinVar ? pinCtrl.text : yeniPin;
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
                    final hata = await EbeveynKontrol.pinVeSureKaydet(
                      uid: uid,
                      pin: pin,
                      dakika: dakika.round(),
                      yeniPin: pinVar && yeniPin.isNotEmpty ? yeniPin : null,
                    );
                    if (hata != null) {
                      if (ctx.mounted) {
                        vibeSnackbarGoster(
                          ctx,
                          hata,
                          tip: VibeMesajTipi.hata,
                        );
                      }
                      return;
                    }
                    kaydedildi = true;
                    if (ctx.mounted) Navigator.pop(ctx);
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

Future<String?> _pinSor(BuildContext context, String baslik) async {
  final ctrl = TextEditingController();
  final sonuc = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(baslik),
      content: TextField(
        controller: ctrl,
        obscureText: true,
        keyboardType: TextInputType.number,
        maxLength: 8,
        decoration: const InputDecoration(hintText: 'PIN'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('İptal'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
          child: const Text('Tamam'),
        ),
      ],
    ),
  );
  ctrl.dispose();
  return (sonuc == null || sonuc.isEmpty) ? null : sonuc;
}
