// Web: sekme açıkken (arka planda ya da odakta değilken) tarayıcı bildirimi.
//
// Sunucu/push yoktur (Spark planı, Cloud Functions yok). Uygulamanın zaten
// yazdığı users/{uid}/notifications belgeleri dinlenir; DM'ler de bu
// koleksiyona "message" tipiyle yazıldığı için ayrı bir sohbet dinleyicisi
// gerekmez (sessize alınmış sohbetler için belge zaten yazılmaz).
// Yalnızca oturum LOCAL ("Beni hatırla") iken çalışır.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ana_kabuk.dart';
import 'gonderi_detay_sayfasi.dart';
import 'sosyal/bildirim_servis.dart';
import 'sosyal/sosyal_core.dart';
import 'web_bildirim_platform.dart';
import 'web_oturum_kaliciligi.dart';

/// Bildirim belgesinin tarayıcı bildirimine çevrilmiş metni.
@immutable
class WebBildirimMetni {
  const WebBildirimMetni(this.baslik, this.govde);

  final String baslik;
  final String govde;

  static const _enFazla = 140;

  /// Gösterilecek bir şey yoksa null (ör. boş, bilinmeyen tip).
  static WebBildirimMetni? olustur(Map<String, dynamic> data) {
    final tip = (data['tip'] ?? '').toString();
    final kullanici = (data['gonderenKullaniciAdi'] ?? '').toString().trim();
    final kim = kullanici.isEmpty ? 'Biri' : '@$kullanici';
    final metin = (data['metin'] ?? '').toString().trim();
    final yorum = (data['yorumMetin'] ?? '').toString().trim();

    String kisalt(String s) =>
        s.length > _enFazla ? '${s.substring(0, _enFazla)}…' : s;

    switch (tip) {
      case 'message':
        return WebBildirimMetni(
          kim,
          kisalt(metin.isEmpty ? 'Sana mesaj gönderdi' : metin),
        );
      case 'like':
        return WebBildirimMetni('MyVibel', '$kim gönderini beğendi');
      case 'comment':
        return WebBildirimMetni(
          'MyVibel',
          yorum.isEmpty
              ? '$kim gönderine yorum yaptı'
              : kisalt('$kim gönderine yorum yaptı: $yorum'),
        );
      case 'comment_reply':
        return WebBildirimMetni(
          'MyVibel',
          yorum.isEmpty
              ? '$kim yorumuna yanıt verdi'
              : kisalt('$kim yorumuna yanıt verdi: $yorum'),
        );
      case 'follow':
        return WebBildirimMetni('MyVibel', '$kim seni takip etmeye başladı');
      case 'follow_request':
        return WebBildirimMetni('MyVibel', '$kim sana takip isteği gönderdi');
      case 'follow_accepted':
        return WebBildirimMetni('MyVibel', '$kim takip isteğini kabul etti');
      case 'mention':
        return WebBildirimMetni('MyVibel', '$kim senden bahsetti');
      case 'maskot_yemek':
        return WebBildirimMetni('MyVibel', "$kim Vibel'ine yemek verdi");
      case 'destek':
        return const WebBildirimMetni('MyVibel', 'Destek talebin güncellendi');
    }
    if (metin.isEmpty) return null;
    return WebBildirimMetni('MyVibel', kisalt('$kim $metin'));
  }
}

/// Snapshot değişikliklerinden yalnızca GERÇEKTEN yeni gelenleri ayıklar.
/// Sunucu saatine göre çalışır (istemci saati sapması etkilemez):
/// ilk yükleme sadece "bilinenler" listesini ve en son zamanı belirler.
class WebBildirimOge {
  const WebBildirimOge({
    required this.id,
    required this.zamanMs,
    required this.data,
  });

  final String id;

  /// createdAt (ms). Sunucu zamanı henüz yazılmadıysa null.
  final int? zamanMs;
  final Map<String, dynamic> data;
}

class WebBildirimTespit {
  bool _ilkYuklemeBitti = false;
  int? _enUstMs;
  final Set<String> _gorulen = <String>{};

  /// [degisen]: snapshot'ta eklenen/değişen belgeler (silinenler hariç).
  List<WebBildirimOge> isle(List<WebBildirimOge> degisen) {
    if (!_ilkYuklemeBitti) {
      _ilkYuklemeBitti = true;
      for (final o in degisen) {
        _gorulen.add(o.id);
        final z = o.zamanMs;
        if (z != null && (_enUstMs == null || z > _enUstMs!)) _enUstMs = z;
      }
      return const [];
    }
    final esik = _enUstMs;
    final siralanmis = [...degisen]
      ..sort((a, b) => (a.zamanMs ?? 0).compareTo(b.zamanMs ?? 0));
    final yeni = <WebBildirimOge>[];
    for (final o in siralanmis) {
      if (_gorulen.contains(o.id)) continue;
      final z = o.zamanMs;
      if (z == null) continue; // sunucu zamanı bekleniyor; sonra "değişti" gelir
      _gorulen.add(o.id);
      // Pencereye sonradan giren eski belgeleri (silinen yerine) yok say.
      if (esik == null || z > esik) yeni.add(o);
      if (_enUstMs == null || z > _enUstMs!) _enUstMs = z;
    }
    return yeni;
  }
}

class WebBildirimServis {
  WebBildirimServis._();

  static final WebBildirimServis instance = WebBildirimServis._();

  static const prefsSoruldu = 'web_bildirim_izin_soruldu';
  static const _izinSorusuGecikme = Duration(seconds: 6);
  static const _anindaEnFazla = 3;
  static const _pencere = 10;

  /// Testlerde gerçek tarayıcı yerine.
  @visibleForTesting
  WebBildirimPlatform? platformZorla;

  WebBildirimPlatform? _platform;
  WebBildirimPlatform get _p => _platform ??=
      platformZorla ?? webBildirimPlatformOlustur();

  String? _uid;
  bool _yasBilindi = false;
  bool _mesajAcik = true;
  bool _engelli = false;
  bool _dinliyor = false;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _abonelik;
  WebBildirimTespit _tespit = WebBildirimTespit();
  Timer? _izinZamanlayici;

  /// Oturum açıldı (YasHesapKapsayici ağaca girdi).
  void oturumAcildi(String uid) {
    if (!kIsWeb) return;
    if (_uid != uid) _durdurDinleyici();
    _uid = uid;
    WebOturumKaliciligi.kalici.removeListener(_degerlendir);
    WebOturumKaliciligi.kalici.addListener(_degerlendir);
    _degerlendir();
  }

  /// Hesabın yaşı sunucudan okundu.
  void yasDurumu({required bool mesajAcik, required bool engelli}) {
    if (!kIsWeb) return;
    _yasBilindi = true;
    _mesajAcik = mesajAcik;
    _engelli = engelli;
    _degerlendir();
  }

  /// Oturum kapandı / kapsayıcı kaldırıldı.
  void oturumKapandi() {
    WebOturumKaliciligi.kalici.removeListener(_degerlendir);
    _durdurDinleyici();
    _uid = null;
    _yasBilindi = false;
    _mesajAcik = true;
    _engelli = false;
  }

  void _degerlendir() {
    final uid = _uid;
    final calismali = kIsWeb &&
        uid != null &&
        _yasBilindi &&
        !_engelli &&
        WebOturumKaliciligi.kalici.value &&
        _p.destekleniyor;
    if (!calismali) {
      _durdurDinleyici();
      return;
    }
    if (!_dinliyor) _baslatDinleyici(uid);
    _izinSorusunuPlanla();
  }

  void _baslatDinleyici(String uid) {
    _dinliyor = true;
    _tespit = WebBildirimTespit();
    _abonelik = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('notifications')
        .orderBy('createdAt', descending: true)
        .limit(_pencere)
        .snapshots()
        .listen(
      (snap) => unawaited(_snapshotIsle(uid, snap)),
      onError: (Object e) => debugPrint('Web bildirim dinleyicisi: $e'),
    );
  }

  void _durdurDinleyici() {
    _abonelik?.cancel();
    _abonelik = null;
    _dinliyor = false;
    _izinZamanlayici?.cancel();
    _izinZamanlayici = null;
  }

  Future<void> _snapshotIsle(
    String uid,
    QuerySnapshot<Map<String, dynamic>> snap,
  ) async {
    final degisen = <WebBildirimOge>[];
    for (final c in snap.docChanges) {
      if (c.type == DocumentChangeType.removed) continue;
      final d = c.doc;
      final data = d.data();
      if (data == null) continue;
      final ts = data['createdAt'];
      degisen.add(WebBildirimOge(
        id: d.id,
        zamanMs: ts is Timestamp ? ts.millisecondsSinceEpoch : null,
        data: data,
      ));
    }
    final yeni = _tespit.isle(degisen);
    if (yeni.isEmpty) return;
    if (_p.sekmeOdakta) return; // kullanıcı zaten bakıyor
    var gosterilen = 0;
    var atlanan = 0;
    for (final o in yeni) {
      if (!await _gosterilebilirMi(uid, o.data)) continue;
      if (gosterilen >= _anindaEnFazla) {
        atlanan++;
        continue;
      }
      final metin = WebBildirimMetni.olustur(o.data);
      if (metin == null) continue;
      final tip = (o.data['tip'] ?? '').toString();
      final chatId = (o.data['chatId'] ?? '').toString();
      final etiket = tip == 'message' && chatId.isNotEmpty
          ? 'mv-sohbet-$chatId'
          : 'mv-${o.id}';
      final basarili = _p.goster(
        baslik: metin.baslik,
        govde: metin.govde,
        etiket: etiket,
        tiklandi: () => unawaited(bildirimeTiklandi(uid, o.id, o.data)),
      );
      if (basarili) gosterilen++;
    }
    if (atlanan > 0) {
      _p.goster(
        baslik: 'MyVibel',
        govde: '$atlanan bildirim daha var',
        etiket: 'mv-ozet',
        tiklandi: () => unawaited(bildirimeTiklandi(uid, '', const {})),
      );
    }
  }

  /// Kendi eylemin, okunmuş, çocuk hesabın göremeyeceği ya da engelli
  /// kullanıcıdan gelenler gösterilmez.
  Future<bool> _gosterilebilirMi(String uid, Map<String, dynamic> data) async {
    if (data['okundu'] == true) return false;
    final tip = (data['tip'] ?? '').toString();
    if (tip == 'message' && !_mesajAcik) return false;
    final gonderen = (data['gonderenUid'] ?? '').toString();
    if (gonderen == uid) return false;
    if (tip == 'destek' || gonderen.isEmpty) return true;
    try {
      return !await SosyalCore.engellendiMi(
        kaynakUid: uid,
        hedefUid: gonderen,
      );
    } catch (_) {
      return false;
    }
  }

  // ---- İzin ----------------------------------------------------------

  /// Ayarlardaki "Bildirimleri aç" için: tarayıcı bildirimi bu cihazda var mı.
  bool get izinIstenebilir => kIsWeb && _p.destekleniyor;

  /// Ayarlardan elle izin ister. 'granted' ya da 'denied' ('default' = kapatıldı)
  /// döner. Tarayıcı engellediyse pencere açılmaz; kullanıcı ayarlardan açmalı.
  Future<String> izniAyarlardanIste() async {
    if (!izinIstenebilir) return 'denied';
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefsSoruldu, true); // otomatik soru tekrar çıkmasın
    if (_p.izin != 'default') return _p.izin;
    return _p.izinIste();
  }

  void _izinSorusunuPlanla() {
    if (_izinZamanlayici != null) return;
    if (_p.izin != 'default') return;
    _izinZamanlayici = Timer(_izinSorusuGecikme, () {
      _izinZamanlayici = null;
      unawaited(_izinSor());
    });
  }

  Future<void> _izinSor() async {
    if (!_dinliyor || _p.izin != 'default') return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(prefsSoruldu) == true) return; // bir kez sor
    final nav = AnaKabuk.aktif?.kokNavigator();
    final ctx = nav?.overlay?.context;
    if (ctx == null || !ctx.mounted) return; // uygun an değil, sonra denenir
    if (!_p.sekmeOdakta) return; // kullanıcı bakmıyorsa sorma
    await prefs.setBool(prefsSoruldu, true);
    if (!ctx.mounted) return;
    final evet = await showDialog<bool>(
      context: ctx,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Bildirimleri aç'),
        content: const Text(
          'MyVibel başka bir sekmedeyken yeni mesaj ve bildirimlerini '
          'tarayıcıdan göstereyim mi? İstediğin zaman tarayıcı ayarlarından '
          'kapatabilirsin.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Şimdi değil'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Aç'),
          ),
        ],
      ),
    );
    if (evet == true) await _p.izinIste();
  }

  // ---- Tıklama -------------------------------------------------------

  /// Bildirime tıklandı: sekme zaten öne alındı; doğru sayfayı aç.
  @visibleForTesting
  Future<void> bildirimeTiklandi(
    String uid,
    String bildirimId,
    Map<String, dynamic> data,
  ) async {
    final kabuk = AnaKabuk.aktif;
    if (kabuk == null) return;
    final guncel = FirebaseAuth.instance.currentUser?.uid;
    if (guncel == null || guncel != uid) return;
    final tip = (data['tip'] ?? '').toString();
    final postId = (data['postId'] ?? '').toString();
    final chatId = (data['chatId'] ?? '').toString();
    final gonderen = (data['gonderenUid'] ?? '').toString();

    final kok = kabuk.kokNavigator();
    // Açık sayfa/sheet kapansın (ayrıntılar kök üstünde olabilir).
    if (kok != null && kok.canPop()) {
      kok.popUntil((r) => r.isFirst);
    }

    if (bildirimId.isNotEmpty) {
      unawaited(BildirimServis.bildirimOkunduYap(uid, bildirimId)
          .catchError((Object e) => debugPrint('Bildirim okundu: $e')));
    }

    if (tip == 'message') {
      if (!_mesajAcik || chatId.isEmpty || gonderen.isEmpty) {
        kabuk.sekmeyeGit(3);
        return;
      }
      final ac = kabuk.sohbetAc;
      if (ac != null) {
        await ac(chatId, gonderen);
        return;
      }
      kabuk.sekmeyeGit(3);
      return;
    }

    final postlu = tip == 'like' ||
        tip == 'comment' ||
        tip == 'comment_reply' ||
        tip == 'mention';
    if (postlu && postId.isNotEmpty) {
      final nav = kabuk.ortaNavigator() ?? kok;
      if (nav != null && nav.mounted) {
        unawaited(nav.push(
          MaterialPageRoute<void>(
            builder: (_) => GonderiDetaySayfasi(
              postId: postId,
              currentUserId: uid,
              onKendiProfilineGit: AnaKabuk.kendiProfilineGit,
              yorumlariAc: false,
            ),
          ),
        ));
        return;
      }
    }
    // Takip, destek, özet ve diğerleri: Bildirimler sekmesi.
    kabuk.sekmeyeGit(3);
  }
}
