// İlk açılış anlatıcısı ve sürüm güncelleme paneli.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:myvibel/app_theme.dart';
import 'package:myvibel/legal_pages.dart';
import 'package:myvibel/maskot_servis.dart';
import 'package:myvibel/rety_renk.dart';
import 'package:myvibel/widgets/mascot_lottie_cache.dart';
import 'package:myvibel/widgets/maskot_lottie_view.dart';
import 'package:myvibel/widgets/seviye_animasyon_katmani.dart';
import 'package:myvibel/widgets/web_shell.dart';
import 'package:myvibel/yasal_icerik.dart';
import 'package:shared_preferences/shared_preferences.dart';

class VibelAnlaticiPaneli {
  VibelAnlaticiPaneli._();

  static const anlaticiAnahtar = 'vibel_anlatici_v1';
  static const surumAnahtar = 'last_seen_changelog_version';

  /// Yeni kullanıcıya anlatıcı; ardından (veya eski kullanıcıya) bir kez güncelleme.
  static Future<void> gerekirseGoster(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    if (!context.mounted) return;

    final anlaticiGordu = prefs.getBool(anlaticiAnahtar) == true;
    if (!anlaticiGordu) {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const _AnlaticiDiyalog(),
      );
      await prefs.setBool(anlaticiAnahtar, true);
      await prefs.setString(surumAnahtar, VibeLegal.appVersionLabel);
      return;
    }

    final gorulen = prefs.getString(surumAnahtar);
    if (gorulen == VibeLegal.appVersionLabel) return;
    if (!context.mounted) return;

    await showDialog<void>(
      context: context,
      builder: (_) => const _GuncellemeDiyalog(),
    );
    await prefs.setString(surumAnahtar, VibeLegal.appVersionLabel);
  }

  static Future<void> seviyeKutlamasiGoster(
    BuildContext context,
    int seviye, {
    required int vil,
    RetyRenk renk = RetyRenk.varsayilan,
  }) async {
    final aciklama = MascotServis.seviyeOdulAciklamasi(seviye);
    final metin = aciklama ?? MascotServis.yumurtaSeviyeMetni(seviye) ?? '';
    final evrim = SeviyeFazi.evrim(seviye);
    if (vil > 0) {
      // Kutlama (+ varsa evrim geçişi) tek tam ekran katmanda, bulanık arka planla.
      await SeviyeAnimasyonKatmani.goster(
        context,
        seviye: seviye,
        fazlar: [SeviyeFazi.kutlama(vil: vil), if (evrim != null) evrim],
        renk: renk,
      );
      return;
    }
    final gecis = MascotLottieView.seviyeGecisAsset(seviye);
    if (gecis != null) unawaited(MascotLottieCache.yukle(gecis));
    await showDialog<void>(
      context: context,
      builder: (_) =>
          _SeviyeKutlamaDiyalog(seviye: seviye, metin: metin, renk: renk),
    );
    if (evrim == null || !context.mounted) return;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!context.mounted) return;
    await SeviyeAnimasyonKatmani.goster(
      context,
      seviye: seviye,
      fazlar: [evrim],
      renk: renk,
    );
  }

  /// Yalnız `--dart-define=VIBEL_KATMAN_DEMO=...` ile derlenen demo
  /// sürümlerde çalışır; normal sürümde (sabit boş) hiç kod üretilmez.
  /// Değer virgüllü liste olabilir: `6,11,21,k`. Sayı = o seviyenin evrim
  /// geçişi (geçişi yoksa kutlama), `k` = yalnız kutlama. Sırayla oynar:
  /// önceki katman kapanınca ~1,5 sn bekleyip sıradaki başlar.
  /// Renk, kullanıcının kendi Vibel rengidir.
  static const katmanDemo = String.fromEnvironment('VIBEL_KATMAN_DEMO');

  /// Virgülle ayrılmış demo adımları (boşluklar ve boş parçalar atılır).
  static List<String> katmanDemoAdimlari(String ham) => ham
      .split(',')
      .map((e) => e.trim().toLowerCase())
      .where((e) => e.isNotEmpty)
      .toList();

  /// Kullanıcının Vibel rengi (users/{uid}.robot.renk). Okunamazsa varsayılan.
  static Future<RetyRenk> _vibelRengi() async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return RetyRenk.varsayilan;
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .get()
          .timeout(const Duration(seconds: 6));
      return MascotServis.tryParse(snap.data()?['robot'])?.renk ??
          RetyRenk.varsayilan;
    } catch (e) {
      debugPrint('Demo Vibel rengi okunamadı: $e');
      return RetyRenk.varsayilan;
    }
  }

  static Future<void> _demoAdimOynat(
    BuildContext context,
    String adim,
    RetyRenk renk,
  ) async {
    if (adim == 'k') {
      await SeviyeAnimasyonKatmani.goster(
        context,
        seviye: 6,
        fazlar: [const SeviyeFazi.kutlama(vil: 7)],
        renk: renk,
      );
      return;
    }
    final seviye = int.tryParse(adim);
    if (seviye == null) return;
    final evrim = SeviyeFazi.evrim(seviye);
    await SeviyeAnimasyonKatmani.goster(
      context,
      seviye: seviye,
      fazlar: [evrim ?? const SeviyeFazi.kutlama(vil: 7)],
      renk: renk,
    );
  }

  static Future<void> katmanDemoTetikle(BuildContext context) async {
    final adimlar = katmanDemoAdimlari(katmanDemo);
    if (adimlar.isEmpty) return;
    await Future<void>.delayed(const Duration(seconds: 4));
    if (!context.mounted) return;
    final renk = await _vibelRengi();
    for (var i = 0; i < adimlar.length; i++) {
      if (!context.mounted) return;
      await _demoAdimOynat(context, adimlar[i], renk);
      if (i < adimlar.length - 1) {
        await Future<void>.delayed(const Duration(milliseconds: 1500));
      }
    }
  }
}

class _SeviyeKutlamaDiyalog extends StatelessWidget {
  const _SeviyeKutlamaDiyalog({
    required this.seviye,
    required this.metin,
    required this.renk,
  });

  final int seviye;
  final String metin;
  final RetyRenk renk;

  @override
  Widget build(BuildContext context) {
    final vibe = context.vibe;
    final theme = Theme.of(context);
    final yukseklik = MediaQuery.sizeOf(context).height * 0.86;
    return Dialog(
      backgroundColor: theme.dialogBackgroundColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: webMasaustuMu(context) ? 440 : double.infinity,
          maxHeight: yukseklik,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MascotLottieView(
                seviye: seviye,
                renk: renk,
                width: 96,
                height: 96,
                tamEkranAc: false,
              ),
              const SizedBox(height: 8),
              Text(
                'Seviye $seviye!',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.colorScheme.onSurface,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (metin.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  metin,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: vibe.mutedText,
                    height: 1.45,
                    fontSize: 14,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Harika!'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AnlaticiAdim {
  const _AnlaticiAdim({required this.baslik, required this.metin});
  final String baslik;
  final String metin;
}

class _AnlaticiDiyalog extends StatefulWidget {
  const _AnlaticiDiyalog();

  @override
  State<_AnlaticiDiyalog> createState() => _AnlaticiDiyalogState();
}

class _AnlaticiDiyalogState extends State<_AnlaticiDiyalog> {
  static const _adimlar = [
    _AnlaticiAdim(
      baslik: 'Merhaba, ben Vibel',
      metin:
          'Akışta gez, gönderileri beğen, yorum yap; her etkileşiminle birlikte büyürüm.',
    ),
    _AnlaticiAdim(
      baslik: 'Gelişim çubuğum',
      metin:
          'Çerçevemdeki çizgi gelişimim. Paylaş, yorum yap, beğen, takip et; çizgi dolunca seviye atlarım.',
    ),
    _AnlaticiAdim(
      baslik: 'Kabuktan çıkış',
      metin:
          '6. seviyede kabuğumdan çıkarım. Sonra vil kazanır, bana yemek verirsin. İlerleyen seviyelerde uyku ve haftalık görevler açılır.',
    ),
    _AnlaticiAdim(
      baslik: 'Beni aç bırakma',
      metin:
          '6. seviyeden sonra acıkırım. Uygulama kapalıyken de tokluğum azalır; tam tok olsam bile yaklaşık 5 saatte bitebilir. '
          'Tokluğum 3 gün boyunca sıfırda kalırsa yumurtaya dönerim ve seviyem 1’e iner. '
          'Bu olmadan önce her zaman bildirim gelmeyebilir; ara sıra uğrayıp bana yemek ver.',
    ),
    _AnlaticiAdim(
      baslik: 'Paylaş ve bağ kur',
      metin:
          'Gönder sekmesinden paylaş, arkadaşlarını takip et. Karşılıklı takipte birbirinizin Vibel’ini besleyerek bağ kurarsınız.',
    ),
    _AnlaticiAdim(
      baslik: 'Fikrin bizim için önemli',
      metin:
          'Bir sorun mu yaşadın ya da bir fikrin mi var? Profilindeki ayarlar (dişli simgesi) → Destek ve Geri Bildirim’den bize yazabilirsin. Hepsini okuyoruz. Hazırsan başlayalım!',
    ),
  ];

  int _indeks = 0;

  @override
  Widget build(BuildContext context) {
    final vibe = context.vibe;
    final theme = Theme.of(context);
    final adim = _adimlar[_indeks];
    final son = _indeks == _adimlar.length - 1;

    return Dialog(
      backgroundColor: theme.dialogBackgroundColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const MascotLottieView(
              seviye: 1,
              width: 88,
              height: 88,
              tamEkranAc: false,
            ),
            const SizedBox(height: 8),
            Text(
              adim.baslik,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: theme.colorScheme.onSurface,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              adim.metin,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: vibe.mutedText,
                height: 1.45,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Atla'),
                ),
                const Spacer(),
                FilledButton(
                  onPressed: () {
                    if (son) {
                      Navigator.pop(context);
                      return;
                    }
                    setState(() => _indeks += 1);
                  },
                  child: Text(son ? 'Başla' : 'İleri'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _GuncellemeDiyalog extends StatelessWidget {
  const _GuncellemeDiyalog();

  @override
  Widget build(BuildContext context) {
    final vibe = context.vibe;
    final theme = Theme.of(context);
    return Dialog(
      backgroundColor: theme.dialogBackgroundColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Yenilikler v${VibeLegal.appVersionLabel}',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: theme.colorScheme.onSurface,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: SingleChildScrollView(
                child: Text(
                  YasalIcerik.kullaniciGuncellemeNotlari.trim(),
                  style: TextStyle(
                    color: vibe.mutedText,
                    height: 1.5,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Tamam'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
