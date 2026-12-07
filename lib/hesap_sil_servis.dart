// Hesap silme: Firestore ve Auth verilerini temizler.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'apple_giris_servis.dart';
import 'auth_eposta.dart';
import 'google_giris_servis.dart';
import 'kayit_servis.dart';
import 'sosyal_oauth.dart';

// Kullanıcı hesabını ve tüm ilişkili verileri siler
class HesapSilServis {
  static const _kalanOnEk = 'hesap_sil_kalan_';
  static const _adimSirasi = [
    'profil',
    'begeni',
    'yorum',
    'gonderi',
    'sohbet',
    'takip',
    'engel',
    'takipOdul',
    'takipIstegi',
    'bildirim',
    'rapor',
    'destek',
    'rety',
    'alt',
  ];

  static List<String>? _hatalar;
  static final Set<String> _temizlikSuruyor = {};
  static bool _profilBelgesiDuruyor = false;

  static void _hataEkle(String ad) {
    final liste = _hatalar;
    if (liste != null && !liste.contains(ad)) liste.add(ad);
  }

  static void _hataYaz(String ad, Object hata, StackTrace st) {
    debugPrint('hesap silme ($ad) başarısız: $hata\n$st');
    if (kIsWeb) return;
    try {
      FirebaseCrashlytics.instance.recordError(
        hata,
        st,
        reason: 'hesap silme: $ad',
        fatal: false,
      );
    } catch (rapor) {
      debugPrint('Hesap silme raporu yazılamadı: $rapor');
    }
  }

  // İlişkili kayıt hatası tüm silmeyi durdurmasın; profil/Auth silinmeli.
  // Başarısız adın adı [_hatalar] listesine yazılır; sonraki açılışta tekrar denenir.
  static Future<void> _guvenliCalistir(
    String ad,
    Future<void> Function() islem,
  ) async {
    try {
      await islem();
    } catch (e, st) {
      _hataEkle(ad);
      _hataYaz(ad, e, st);
    }
  }

  static Future<void> _varsaSil(DocumentReference<Map<String, dynamic>> ref) async {
    final snap = await ref.get();
    if (snap.exists) {
      await ref.delete();
    }
  }

  // Alt koleksiyonu batch ile siler (400'lük gruplar)
  static Future<void> _altKoleksiyonuSil(
    CollectionReference<Map<String, dynamic>> koleksiyon,
  ) async {
    final snap = await koleksiyon.limit(400).get();
    if (snap.docs.isEmpty) return;

    var batch = FirebaseFirestore.instance.batch();
    var sayac = 0;

    for (final doc in snap.docs) {
      batch.delete(doc.reference);
      sayac++;
      if (sayac >= 400) {
        await batch.commit();
        batch = FirebaseFirestore.instance.batch();
        sayac = 0;
      }
    }
    if (sayac > 0) await batch.commit();

    if (snap.docs.length >= 400) {
      await _altKoleksiyonuSil(koleksiyon);
    }
  }

  // Beğeni kayıtlarını ve sayaçları günceller
  static Future<void> _begeniVerileriniSil(
    FirebaseFirestore firestore,
    DocumentReference<Map<String, dynamic>> userRef,
    String uid,
  ) async {
    final likedPosts = await userRef.collection("likedPosts").get();
    for (final liked in likedPosts.docs) {
      await _guvenliCalistir('begeni', () async {
        final postId = liked.id;
        final postRef = firestore.collection("posts").doc(postId);
        final likeRef = postRef.collection("likes").doc(uid);

        await firestore.runTransaction((tx) async {
          final likeSnap = await tx.get(likeRef);
          if (!likeSnap.exists) {
            tx.delete(liked.reference);
            return;
          }
          tx.delete(likeRef);
          tx.delete(liked.reference);
          tx.update(postRef, {
            "begeniSayisi": FieldValue.increment(-1),
            "skor": FieldValue.increment(-3),
          });
        });
      });
    }

    await _altKoleksiyonuSil(userRef.collection("likedPosts"));
  }

  static Future<void> _tekYorumuSil(
    FirebaseFirestore firestore,
    DocumentReference<Map<String, dynamic>> yorumRef,
  ) async {
    final postRef = yorumRef.parent.parent;
    if (postRef == null) return;

    await firestore.runTransaction((tx) async {
      final yorumSnap = await tx.get(yorumRef);
      if (!yorumSnap.exists) return;

      tx.delete(yorumRef);
      tx.update(postRef, {
        "yorumSayisi": FieldValue.increment(-1),
        "skor": FieldValue.increment(-5),
        "sonYorumId": yorumRef.id,
      });
    });
  }

  // Kullanıcının tüm yorumlarını siler
  static Future<void> _yorumlariSil(
    FirebaseFirestore firestore,
    String uid,
  ) async {
    try {
      final yorumlar = await firestore
          .collectionGroup("comments")
          .where("userId", isEqualTo: uid)
          .get();

      for (final yorum in yorumlar.docs) {
        await _guvenliCalistir(
          'yorum',
          () => _tekYorumuSil(firestore, yorum.reference),
        );
      }
    } catch (e, st) {
      // Index yoksa başkalarının gönderilerindeki yorumlar orphan kalabilir;
      // kendi gönderilerindeki yorumlar _gonderilerimiSil ile silinir.
      _hataEkle('yorum');
      _hataYaz('yorum', e, st);
    }
  }

  // Kullanıcının gönderilerini ve alt verilerini siler
  static Future<void> _gonderilerimiSil(
    FirebaseFirestore firestore,
    String uid,
  ) async {
    final posts = await firestore
        .collection("posts")
        .where("userId", isEqualTo: uid)
        .get();

    for (final doc in posts.docs) {
      await _altKoleksiyonuSil(doc.reference.collection("likes"));
      await _altKoleksiyonuSil(doc.reference.collection("comments"));
      await doc.reference.delete();
    }
  }

  // Sohbet karşı tarafta kalır. Yalnız kendi mesajları silinir; sohbet
  // bu kullanıcı için gizlenir (hiddenBy). Karşı tarafın mesajı silinmez.
  static Future<void> _sohbetleriSil(
    FirebaseFirestore firestore,
    String uid,
  ) async {
    final sohbetler = await firestore
        .collection("chats")
        .where("participants", arrayContains: uid)
        .get();

    for (final sohbet in sohbetler.docs) {
      await _kendiMesajlariniSil(sohbet.reference.collection("messages"), uid);
      await _guvenliCalistir('sohbet', () async {
        final veri = sohbet.data();
        final raw = veri["hiddenBy"];
        final hidden = raw is Map
            ? Map<String, dynamic>.from(raw)
            : <String, dynamic>{};
        hidden[uid] = FieldValue.serverTimestamp();
        await sohbet.reference.update({"hiddenBy": hidden});
      });
    }
  }

  static Future<void> _kendiMesajlariniSil(
    CollectionReference<Map<String, dynamic>> mesajlar,
    String uid,
  ) async {
    Query<Map<String, dynamic>> sorgu =
        mesajlar.orderBy(FieldPath.documentId).limit(400);
    while (true) {
      final snap = await sorgu.get();
      if (snap.docs.isEmpty) return;

      var batch = FirebaseFirestore.instance.batch();
      var sayac = 0;
      for (final doc in snap.docs) {
        if ((doc.data()["senderUid"] ?? "") != uid) continue;
        batch.delete(doc.reference);
        sayac++;
      }
      if (sayac > 0) await batch.commit();
      if (snap.docs.length < 400) return;
      sorgu = mesajlar
          .orderBy(FieldPath.documentId)
          .limit(400)
          .startAfterDocument(snap.docs.last);
    }
  }

  // Takipçi/takip edilen bağlantılarını kaldırır
  static Future<void> _takipBaglantilariniSil(
    FirebaseFirestore firestore,
    DocumentReference<Map<String, dynamic>> userRef,
    String uid,
  ) async {
    final followers = await userRef.collection("followers").get();
    for (final doc in followers.docs) {
      await _guvenliCalistir('takip', () async {
        await firestore
            .collection("users")
            .doc(doc.id)
            .collection("following")
            .doc(uid)
            .delete();
        await doc.reference.delete();
      });
    }

    final following = await userRef.collection("following").get();
    for (final doc in following.docs) {
      await _guvenliCalistir('takip', () async {
        await firestore
            .collection("users")
            .doc(doc.id)
            .collection("followers")
            .doc(uid)
            .delete();
        await doc.reference.delete();
      });
    }
  }

  // Engel kayıtlarını iki taraflı temizler
  static Future<void> _engellemeleriTemizle(
    FirebaseFirestore firestore,
    DocumentReference<Map<String, dynamic>> userRef,
    String uid,
  ) async {
    final blocked = await userRef.collection("blocked").get();
    for (final doc in blocked.docs) {
      await _guvenliCalistir('engel', () async {
        await firestore
            .collection("users")
            .doc(doc.id)
            .collection("blockedBy")
            .doc(uid)
            .delete();
        await doc.reference.delete();
      });
    }

    final blockedBy = await userRef.collection("blockedBy").get();
    for (final doc in blockedBy.docs) {
      await _guvenliCalistir('engel', () async {
        await firestore
            .collection("users")
            .doc(doc.id)
            .collection("blocked")
            .doc(uid)
            .delete();
        await doc.reference.delete();
      });
    }

    await _altKoleksiyonuSil(userRef.collection("blocked"));
    await _altKoleksiyonuSil(userRef.collection("blockedBy"));
  }

  static Future<void> _followRewardedTemizle(
    FirebaseFirestore firestore,
    DocumentReference<Map<String, dynamic>> userRef,
    String uid,
  ) async {
    await _altKoleksiyonuSil(userRef.collection("followRewarded"));

    try {
      final digerKayitlar = await firestore
          .collectionGroup("followRewarded")
          .where("targetUid", isEqualTo: uid)
          .get();

      for (final doc in digerKayitlar.docs) {
        await _guvenliCalistir('takipOdul', () => doc.reference.delete());
      }
    } catch (e, st) {
      // Index yoksa kendi alt koleksiyonu yeterli; diğerleri orphan kalabilir.
      _hataEkle('takipOdul');
      _hataYaz('takipOdul', e, st);
    }
  }

  static Future<void> _gidenTakipIstekleriniSil(
    FirebaseFirestore firestore,
    String uid,
  ) async {
    try {
      final gidenIstekler = await firestore
          .collectionGroup("followRequests")
          .where("userId", isEqualTo: uid)
          .get();

      for (final doc in gidenIstekler.docs) {
        await _guvenliCalistir('takipIstegi', () => doc.reference.delete());
      }
    } catch (e, st) {
      _hataEkle('takipIstegi');
      _hataYaz('takipIstegi', e, st);
    }
  }

  static Future<void> _gonderdigimBildirimleriSil(
    FirebaseFirestore firestore,
    String uid,
  ) async {
    try {
      final bildirimler = await firestore
          .collectionGroup("notifications")
          .where("gonderenUid", isEqualTo: uid)
          .get();

      for (final doc in bildirimler.docs) {
        await _guvenliCalistir('bildirim', () => doc.reference.delete());
      }
    } catch (e, st) {
      _hataEkle('bildirim');
      _hataYaz('bildirim', e, st);
    }
  }

  static Future<void> _raporlariSil(
    FirebaseFirestore firestore,
    String uid,
  ) async {
    try {
      final raporlar = await firestore
          .collection("reports")
          .where("reporterUid", isEqualTo: uid)
          .get();
      for (final doc in raporlar.docs) {
        try {
          await doc.reference.delete();
        } on FirebaseException catch (e, st) {
          // Kapanmış şikayet yalnız moderatör silebilir; tekrar denemek boşuna.
          if (e.code == 'permission-denied') {
            _hataYaz('rapor-kapanmis', e, st);
          } else {
            _hataEkle('rapor');
            _hataYaz('rapor', e, st);
          }
        }
      }
    } catch (e, st) {
      _hataEkle('rapor');
      _hataYaz('rapor', e, st);
    }
  }

  static Future<void> _retyBaglariniSil(
    FirebaseFirestore firestore,
    DocumentReference<Map<String, dynamic>> userRef,
    String uid,
  ) async {
    final baglar = await userRef.collection("retyBaglari").get();
    for (final doc in baglar.docs) {
      await _guvenliCalistir('rety', () async {
        await firestore
            .collection("users")
            .doc(doc.id)
            .collection("retyBaglari")
            .doc(uid)
            .delete();
        await doc.reference.delete();
      });
    }
  }

  static Future<void> _destekTalepleriniSil(
    FirebaseFirestore firestore,
    String uid,
  ) async {
    final talepler = await firestore
        .collection("supportTickets")
        .where("userId", isEqualTo: uid)
        .get();
    for (final doc in talepler.docs) {
      await _guvenliCalistir('destek', () => doc.reference.delete());
    }
  }

  static Future<void> _kullaniciAltKoleksiyonlariniSil(
    DocumentReference<Map<String, dynamic>> userRef,
  ) async {
    const altKoleksiyonlar = [
      "followers",
      "following",
      "followRequests",
      "notifications",
      "likedPosts",
      "blocked",
      "blockedBy",
      "followRewarded",
      "retyBaglari",
      "begeniOdulleri",
    ];

    for (final ad in altKoleksiyonlar) {
      await _altKoleksiyonuSil(userRef.collection(ad));
    }
  }

  /// Kullanıcı adı, hold, pending ve profil belgesi. Profil silinemezse hesap
  /// Auth'tan da silinmez — aksi halde sahipsiz hayalet profil kalır.
  static Future<void> _profilKimliginiSil(
    FirebaseFirestore firestore,
    DocumentReference<Map<String, dynamic>> userRef,
    String uid,
  ) async {
    _profilBelgesiDuruyor = false;
    await _guvenliCalistir(
      'profil',
      () => KayitServis.profilOnbelleginiTemizle(uid),
    );
    final userDoc = await userRef.get();
    final kullaniciAdiKucuk =
        userDoc.data()?["kullaniciAdiKucuk"]?.toString() ?? "";
    if (kullaniciAdiKucuk.isNotEmpty) {
      await _guvenliCalistir(
        'profil',
        () => _varsaSil(firestore.collection("usernames").doc(kullaniciAdiKucuk)),
      );
      await _guvenliCalistir(
        'profil',
        () => _varsaSil(
          firestore.collection("usernameHolds").doc(kullaniciAdiKucuk),
        ),
      );
    }
    await _guvenliCalistir(
      'profil',
      () => _varsaSil(firestore.collection("pendingProfiles").doc(uid)),
    );
    // loginEmail okunamaz; silmek için önce get gerekmez.
    await _guvenliCalistir(
      'profil',
      () => userRef.collection("private").doc("loginEmail").delete(),
    );
    await _guvenliCalistir(
      'profil',
      () => _varsaSil(userRef.collection("private").doc("account")),
    );
    if (userDoc.exists) {
      try {
        await userRef.delete();
      } catch (e, st) {
        _profilBelgesiDuruyor = true;
        _hataEkle('profil');
        _hataYaz('profil', e, st);
      }
    }
    // PIN belgesi okunamaz; varlığına bakmadan silinir. Kullanıcı belgesi
    // duruyorsa kural reddeder (çocuk süreyi silemesin).
    await _guvenliCalistir('profil', () async {
      final ozel = userRef.collection('private');
      await ozel.doc('ebeveyn').delete();
      await ozel.doc('ebeveynPin').delete();
      await ozel.doc('ebeveynDeneme').delete();
    });
  }

  static const silmeNedenleri = [
    'Uygulamayı yeterince kullanmıyorum',
    'Vibel bakımı yorucu geldi',
    'Arkadaşlarımı burada bulamadım',
    'Bildirimler veya bakımı unutmak canımı sıktı',
    'Gizlilik endişem var',
    'Başka bir hesap açacağım',
    'Diğer...',
  ];

  static Future<void> silmeGeriBildirimiKaydet({
    required String neden,
    required String digerMetin,
    required String sorunMetin,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    await FirebaseFirestore.instance
        .collection('hesapSilmeGeriBildirimleri')
        .add({
      'uid': user.uid,
      'neden': neden.trim(),
      'digerMetin': digerMetin.trim(),
      'sorunMetin': sorunMetin.trim(),
      'olusturmaMs': DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// Firestore verilerini ve Auth hesabını siler.
  /// Giriş ekranına yönlendirme [main.dart] içindeki auth dinleyicisiyle olur.
  static Future<void> hesabiSil({
    String? sifre,
    bool googleOnayiYapildi = false,
    bool appleOnayiYapildi = false,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw Exception("Kullanıcı bulunamadı.");
    }

    final epostaHesabi = epostaSifreKullanicisiMi(user);
    final googleHesabi = GoogleGirisServis.googleKullanicisiMi(user);
    final appleHesabi = AppleGirisServis.appleKullanicisiMi(user);

    if (!epostaHesabi && !googleHesabi && !appleHesabi) {
      throw Exception("Bu hesap türü silinemiyor.");
    }

    if (epostaHesabi) {
      final email = FirebaseAuth.instance.currentUser?.email;
      if (email == null || email.isEmpty) {
        throw Exception("E-posta adresi bulunamadı.");
      }
      if (sifre == null || sifre.trim().isEmpty) {
        throw Exception("Şifre boş olamaz.");
      }
      await FirebaseAuth.instance.currentUser!.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: email, password: sifre.trim()),
      );
    } else if (googleHesabi && !googleOnayiYapildi) {
      await GoogleGirisServis.yenidenDogrula();
    } else if (appleHesabi && !appleOnayiYapildi) {
      await AppleGirisServis.yenidenDogrula();
    }

    final guncel = FirebaseAuth.instance.currentUser;
    if (guncel == null) {
      throw Exception("Oturum doğrulanamadı.");
    }

    final uid = guncel.uid;
    final firestore = FirebaseFirestore.instance;
    final userRef = firestore.collection("users").doc(uid);

    final hatalar = <String>[];
    _hatalar = hatalar;
    try {
      await _adimlariCalistir(firestore, userRef, uid, _adimSirasi);
      if (hatalar.isNotEmpty) {
        final kalan = List<String>.from(hatalar);
        final ikinci = <String>[];
        _hatalar = ikinci;
        await _adimlariCalistir(firestore, userRef, uid, kalan);
        await _kalanYaz(uid, ikinci);
      } else {
        await _kalanYaz(uid, const []);
      }
    } finally {
      _hatalar = null;
    }

    if (_profilBelgesiDuruyor) {
      throw Exception('Profil silinemedi. Hesap Auth üzerinde duruyor.');
    }

    try {
      await guncel.delete();
    } on FirebaseAuthException catch (e) {
      if (e.code == 'requires-recent-login') {
        if (epostaHesabi) {
          final email = guncel.email;
          if (email == null || sifre == null || sifre.trim().isEmpty) rethrow;
          await guncel.reauthenticateWithCredential(
            EmailAuthProvider.credential(email: email, password: sifre.trim()),
          );
        } else if (appleHesabi || SosyalOAuth.appleMu(guncel)) {
          await AppleGirisServis.yenidenDogrula();
        } else {
          await GoogleGirisServis.yenidenDogrula(hesabiYenidenSec: false);
        }
        await FirebaseAuth.instance.currentUser?.delete();
      } else {
        rethrow;
      }
    }

    await GoogleGirisServis.googleOturumunuKapat();
  }

  /// Silme yarıda kaldıysa (Auth hâlâ duruyorsa) bir sonraki oturumda sürer.
  static Future<void> kalanTemizligiDene(String uid) async {
    if (uid.isEmpty || !_temizlikSuruyor.add(uid)) return;
    final hatalar = <String>[];
    _hatalar = hatalar;
    try {
      final kalan = await _kalanOku(uid);
      if (kalan.isEmpty) return;
      final firestore = FirebaseFirestore.instance;
      final userRef = firestore.collection('users').doc(uid);
      await _adimlariCalistir(firestore, userRef, uid, kalan);
      await _kalanYaz(uid, hatalar);
    } finally {
      _hatalar = null;
      _temizlikSuruyor.remove(uid);
    }
  }

  static Future<void> _adimlariCalistir(
    FirebaseFirestore firestore,
    DocumentReference<Map<String, dynamic>> userRef,
    String uid,
    List<String> adimlar,
  ) async {
    for (final ad in _adimSirasi) {
      if (!adimlar.contains(ad)) continue;
      await _guvenliCalistir(ad, () async {
        switch (ad) {
          case 'profil':
            await _profilKimliginiSil(firestore, userRef, uid);
            break;
          case 'begeni':
            await _begeniVerileriniSil(firestore, userRef, uid);
            break;
          case 'yorum':
            await _yorumlariSil(firestore, uid);
            break;
          case 'gonderi':
            await _gonderilerimiSil(firestore, uid);
            break;
          case 'sohbet':
            await _sohbetleriSil(firestore, uid);
            break;
          case 'takip':
            await _takipBaglantilariniSil(firestore, userRef, uid);
            break;
          case 'engel':
            await _engellemeleriTemizle(firestore, userRef, uid);
            break;
          case 'takipOdul':
            await _followRewardedTemizle(firestore, userRef, uid);
            break;
          case 'takipIstegi':
            await _gidenTakipIstekleriniSil(firestore, uid);
            break;
          case 'bildirim':
            await _gonderdigimBildirimleriSil(firestore, uid);
            break;
          case 'rapor':
            await _raporlariSil(firestore, uid);
            break;
          case 'destek':
            await _destekTalepleriniSil(firestore, uid);
            break;
          case 'rety':
            await _retyBaglariniSil(firestore, userRef, uid);
            break;
          case 'alt':
            await _kullaniciAltKoleksiyonlariniSil(userRef);
            break;
          default:
            break;
        }
      });
    }
  }

  static Future<List<String>> _kalanOku(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList('$_kalanOnEk$uid') ?? const [];
  }

  static Future<void> _kalanYaz(String uid, List<String> adimlar) async {
    final prefs = await SharedPreferences.getInstance();
    final anahtar = '$_kalanOnEk$uid';
    if (adimlar.isEmpty) {
      await prefs.remove(anahtar);
      return;
    }
    await prefs.setStringList(anahtar, adimlar);
  }
}
