// İlk açılış anlatıcısı ve sürüm güncelleme paneli.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:myvibel/app_theme.dart';
import 'package:myvibel/legal_pages.dart';
import 'package:myvibel/maskot_servis.dart';
import 'package:myvibel/widgets/mascot_lottie_cache.dart';
import 'package:myvibel/widgets/maskot_lottie_view.dart';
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
  }) async {
    final aciklama = MascotServis.seviyeOdulAciklamasi(seviye);
    final metin = aciklama ??
        (seviye < MascotServis.toklukAcilisSeviyesi
            ? 'Kabuğun güçleniyor.'
            : '');
    final gecis = MascotLottieView.seviyeGecisAsset(seviye);
    if (gecis != null) unawaited(MascotLottieCache.yukle(gecis));
    await showDialog<void>(
      context: context,
      builder: (_) => _SeviyeKutlamaDiyalog(
        seviye: seviye,
        metin: metin,
        vil: vil,
      ),
    );
    if (gecis == null || !context.mounted) return;
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (!context.mounted) return;
    await Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.transparent,
        transitionDuration: const Duration(milliseconds: 280),
        pageBuilder: (_, __, ___) => _GecisPerdesi(asset: gecis, seviye: seviye),
        transitionsBuilder: (_, animasyon, __, child) =>
            FadeTransition(opacity: animasyon, child: child),
      ),
    );
  }
}

class _SeviyeKutlamaDiyalog extends StatefulWidget {
  const _SeviyeKutlamaDiyalog({
    required this.seviye,
    required this.metin,
    required this.vil,
  });

  final int seviye;
  final String metin;
  final int vil;

  @override
  State<_SeviyeKutlamaDiyalog> createState() => _SeviyeKutlamaDiyalogState();
}

class _SeviyeKutlamaDiyalogState extends State<_SeviyeKutlamaDiyalog> {
  var _kapandi = false;

  void _kapat() {
    if (_kapandi || !mounted) return;
    _kapandi = true;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final seviye = widget.seviye;
    final metin = widget.metin;
    final vil = widget.vil;
    final vibe = context.vibe;
    final theme = Theme.of(context);
    final gecis = MascotLottieView.seviyeGecisAsset(seviye);
    final odulAnimasyonu = vil > 0;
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
              if (odulAnimasyonu)
                _KutlamaSahnesi(
                  seviye: seviye,
                  vil: vil,
                  onBitti: gecis == null ? null : _kapat,
                )
              else ...[
                MascotLottieView(
                  seviye: seviye,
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
              ],
              if (vil == 0 && metin.isNotEmpty) ...[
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
                  onPressed: _kapat,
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

class _KutlamaSahnesi extends StatefulWidget {
  const _KutlamaSahnesi({
    required this.seviye,
    required this.vil,
    this.onBitti,
  });

  final int seviye;
  final int vil;
  final VoidCallback? onBitti;

  @override
  State<_KutlamaSahnesi> createState() => _KutlamaSahnesiState();
}

class _KutlamaSahnesiState extends State<_KutlamaSahnesi> {
  @override
  Widget build(BuildContext context) {
    const boyut = 280.0;
    return SizedBox(
      width: boyut,
      height: boyut,
      child: Stack(
        alignment: Alignment.center,
        children: [
          _SeviyeGecisAnimasyonu(
            asset: MascotLottieView.kutlamaAsset,
            seviye: widget.seviye,
            boyut: boyut,
            onBitti: widget.onBitti,
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset(
                'assets/icon/vil.png',
                width: 42,
                height: 42,
                filterQuality: FilterQuality.medium,
              ),
              const SizedBox(width: 6),
              Text(
                '${widget.vil}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  height: 1,
                  shadows: [
                    Shadow(color: Color(0xE61A002E), blurRadius: 8),
                  ],
                ),
              ),
            ],
          ),
          const Align(
            alignment: Alignment(0, -0.72),
            child: _YeniSeviyeKurdele(),
          ),
        ],
      ),
    );
  }
}

class _YeniSeviyeKurdele extends StatelessWidget {
  const _YeniSeviyeKurdele();

  @override
  Widget build(BuildContext context) {
    return const CustomPaint(
      painter: _KurdelePainter(),
      child: Padding(
        padding: EdgeInsets.fromLTRB(26, 7, 26, 11),
        child: Text(
          'Yeni Seviye',
          style: TextStyle(
            color: Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.3,
            height: 1,
          ),
        ),
      ),
    );
  }
}

class _KurdelePainter extends CustomPainter {
  const _KurdelePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final govde = Path()
      ..moveTo(11, 1)
      ..lineTo(size.width - 11, 1)
      ..lineTo(size.width, size.height * 0.46)
      ..lineTo(size.width - 11, size.height - 7)
      ..lineTo(11, size.height - 7)
      ..lineTo(0, size.height * 0.46)
      ..close();
    canvas.drawShadow(govde, const Color(0xFF3A0008), 5, false);
    canvas.drawPath(
      govde,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFB11E2C), Color(0xFF7A0C18), Color(0xFF4C000C)],
        ).createShader(Offset.zero & size),
    );
    final cizgi = Paint()
      ..color = const Color(0x66FFFFFF)
      ..strokeWidth = 1;
    canvas.drawLine(const Offset(16, 4), Offset(size.width - 16, 4), cizgi);
    final kuyruk = Paint()..color = const Color(0xFF3A0008);
    canvas.drawPath(
      Path()
        ..moveTo(8, size.height - 7)
        ..lineTo(18, size.height - 7)
        ..lineTo(8, size.height)
        ..close(),
      kuyruk,
    );
    canvas.drawPath(
      Path()
        ..moveTo(size.width - 8, size.height - 7)
        ..lineTo(size.width - 18, size.height - 7)
        ..lineTo(size.width - 8, size.height)
        ..close(),
      kuyruk,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _GecisPerdesi extends StatefulWidget {
  const _GecisPerdesi({required this.asset, required this.seviye});

  final String asset;
  final int seviye;

  @override
  State<_GecisPerdesi> createState() => _GecisPerdesiState();
}

class _GecisPerdesiState extends State<_GecisPerdesi> {
  var _kapandi = false;

  void _kapat() {
    if (_kapandi || !mounted) return;
    _kapandi = true;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final kisa = MediaQuery.sizeOf(context).shortestSide;
    return Material(
      color: Colors.black.withOpacity(0.45),
      child: SafeArea(
        child: Stack(
          children: [
            Center(
              child: _SeviyeGecisAnimasyonu(
                asset: widget.asset,
                seviye: widget.seviye,
                boyut: kisa * 0.72,
                onBitti: _kapat,
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                tooltip: 'Kapat',
                onPressed: _kapat,
                icon: const Icon(
                  Icons.close_rounded,
                  color: Colors.white,
                  size: 30,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SeviyeGecisAnimasyonu extends StatefulWidget {
  const _SeviyeGecisAnimasyonu({
    required this.asset,
    required this.seviye,
    this.boyut = 260,
    this.onBitti,
  });

  final String asset;
  final int seviye;
  final double boyut;
  final VoidCallback? onBitti;

  @override
  State<_SeviyeGecisAnimasyonu> createState() => _SeviyeGecisAnimasyonuState();
}

class _SeviyeGecisAnimasyonuState extends State<_SeviyeGecisAnimasyonu>
    with SingleTickerProviderStateMixin {
  LottieComposition? _composition;
  var _hata = false;
  var _bitti = false;
  late final AnimationController _kontrol = AnimationController(vsync: this);

  @override
  void initState() {
    super.initState();
    _kontrol.addStatusListener((durum) {
      if (durum != AnimationStatus.completed || _bitti) return;
      _bitti = true;
      widget.onBitti?.call();
    });
    unawaited(_yukle());
  }

  @override
  void dispose() {
    _kontrol.stop();
    _kontrol.dispose();
    super.dispose();
  }

  Future<void> _yukle() async {
    try {
      final composition = await MascotLottieCache.yukle(widget.asset);
      if (!mounted) return;
      _kontrol.duration = composition.duration;
      setState(() => _composition = composition);
      _kontrol.forward();
    } catch (e) {
      debugPrint('Seviye geçiş animasyonu yüklenemedi: $e');
      if (mounted) setState(() => _hata = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final composition = _composition;
    if (composition != null) {
      return SizedBox(
        width: widget.boyut,
        height: widget.boyut,
        child: Lottie(
          composition: composition,
          controller: _kontrol,
          fit: BoxFit.contain,
        ),
      );
    }
    return SizedBox(
      width: widget.boyut,
      height: widget.boyut,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          MascotLottieView(
            seviye: widget.seviye,
            width: 96,
            height: 96,
            tamEkranAc: false,
          ),
          if (_hata) ...[
            const SizedBox(height: 8),
            Text(
              'Seviye ${widget.seviye}!',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ],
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
