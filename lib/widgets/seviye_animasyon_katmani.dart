// Seviye kutlaması ve evrim geçişleri için ortak tam ekran animasyon katmanı.
//
// Arka plan (uygulama) hafifçe bulanıklaştırılır ve koyulaştırılır; Lottie
// animasyonu ekran genişliğinde, ortada ve önde oynar. Ses efekti animasyonun
// `forward()` çağrısıyla aynı karede başlar (bkz. docs/SES-SENKRON.md).
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:myvibel/rety_renk.dart';
import 'package:myvibel/widgets/mascot_lottie_cache.dart';
import 'package:myvibel/widgets/maskot_lottie_view.dart';

/// Katmanın tek bir animasyon aşaması (kutlama ya da evrim geçişi).
@immutable
class SeviyeFazi {
  const SeviyeFazi({
    required this.asset,
    required this.sesYolu,
    this.vil,
    this.kurdele = false,
    this.renkli = false,
  });

  /// Seviye atlama kutlaması: ortada vil simgesi + sayı, üstte kurdele.
  const SeviyeFazi.kutlama({required int vil})
      : this(
          asset: MascotLottieView.kutlamaAsset,
          sesYolu: 'sounds/vibel-kutlama.ogg',
          vil: vil,
          kurdele: true,
        );

  /// Evrim geçişi (5→6, 10→11, 20→21). Seviye için geçiş yoksa `null`.
  static SeviyeFazi? evrim(int seviye) {
    final asset = MascotLottieView.seviyeGecisAsset(seviye);
    final ses = evrimSesi(seviye);
    if (asset == null || ses == null) return null;
    return SeviyeFazi(asset: asset, sesYolu: ses, renkli: true);
  }

  static String? evrimSesi(int seviye) {
    switch (seviye) {
      case 6:
        return 'sounds/vibel-evrim-5-6.ogg';
      case 11:
        return 'sounds/vibel-evrim-10-11.ogg';
      case 21:
        return 'sounds/vibel-evrim-20-21.ogg';
      default:
        return null;
    }
  }

  final String asset;

  /// `assets/` köküne göre ses yolu (audioplayers `AssetSource`).
  final String sesYolu;
  final int? vil;
  final bool kurdele;

  /// Çizim Vibel'in kendi (mavi) görselini içeriyorsa kullanıcının Vibel
  /// rengiyle boyanır (uygulamadaki ValueDelegate.colorFilter ile aynı yöntem).
  /// Kutlama konfeti/vil animasyonudur; renklenmez.
  final bool renkli;
}

/// Ses çalar soyutlaması (testlerde sahtesi kullanılır).
abstract class SeviyeSesi {
  Future<void> hazirla();
  Future<void> cal();
  Future<void> duraklat();
  Future<void> devamEt();

  /// [kuyrukBekle] doğruysa doğal sona (≈0,6 sn kuyruk dahil) kadar çalar,
  /// sonra kapanır; değilse hızlıca kısıp durdurur.
  Future<void> birak({required bool kuyrukBekle});
}

class SeviyeSesiFabrikasi {
  SeviyeSesiFabrikasi._();

  /// Testler bunu sahte bir ses çalarla değiştirir.
  @visibleForTesting
  static SeviyeSesi Function(String yol) olustur = _AudioplayersSesi.new;
}

class _AudioplayersSesi implements SeviyeSesi {
  _AudioplayersSesi(this._yol);

  final String _yol;
  AudioPlayer? _oynatici = AudioPlayer();
  var _hazir = false;
  var _birakildi = false;

  @override
  Future<void> hazirla() async {
    final p = _oynatici;
    if (p == null) return;
    try {
      await p.setReleaseMode(ReleaseMode.stop);
      if (!kIsWeb) {
        // Başka uygulamaların sesini kesme; sessiz moda saygı göster.
        await p.setAudioContext(
          const AudioContext(
            android: AudioContextAndroid(
              contentType: AndroidContentType.sonification,
              usageType: AndroidUsageType.game,
              audioFocus: AndroidAudioFocus.none,
            ),
            iOS: AudioContextIOS(
              category: AVAudioSessionCategory.ambient,
              options: [],
            ),
          ),
        );
      }
      await p.setSource(AssetSource(_yol));
      _hazir = true;
    } catch (e) {
      debugPrint('Seviye sesi hazırlanamadı ($_yol): $e');
    }
  }

  @override
  Future<void> cal() async {
    final p = _oynatici;
    if (p == null || !_hazir || _birakildi) return;
    try {
      await p.resume();
    } catch (e) {
      // Web otomatik oynatma engeli vb.: sessiz geç, uygulama çökmesin.
      debugPrint('Seviye sesi çalınamadı: $e');
    }
  }

  @override
  Future<void> duraklat() async {
    try {
      if (_hazir && !_birakildi) await _oynatici?.pause();
    } catch (_) {}
  }

  @override
  Future<void> devamEt() async {
    try {
      if (_hazir && !_birakildi && _oynatici?.state == PlayerState.paused) {
        await _oynatici?.resume();
      }
    } catch (_) {}
  }

  @override
  Future<void> birak({required bool kuyrukBekle}) async {
    if (_birakildi) return;
    _birakildi = true;
    final p = _oynatici;
    _oynatici = null;
    if (p == null) return;
    try {
      if (kuyrukBekle && _hazir && p.state == PlayerState.playing) {
        await p.onPlayerComplete.first.timeout(const Duration(seconds: 9));
      } else if (_hazir && p.state == PlayerState.playing) {
        for (var i = 9; i >= 0; i--) {
          await p.setVolume(i / 10);
          await Future<void>.delayed(const Duration(milliseconds: 18));
        }
        await p.stop();
      }
    } catch (_) {
      // zaman aşımı / platform hatası: yine de serbest bırak
    } finally {
      try {
        await p.dispose();
      } catch (_) {}
    }
  }
}

class _HazirFaz {
  _HazirFaz(this.faz, this.composition, this.ses);

  final SeviyeFazi faz;
  final LottieComposition composition;
  final SeviyeSesi ses;
}

/// Ortak tam ekran katman. Tek rota içinde fazları sırayla oynatır.
class SeviyeAnimasyonKatmani {
  SeviyeAnimasyonKatmani._();

  static const blurSigma = 9.0;
  static const karartma = Color(0x6610001E); // ≈ %40 koyu mor
  static const girisSuresi = Duration(milliseconds: 340);
  static const cikisSuresi = Duration(milliseconds: 420);

  /// Önce Lottie + sesi yükler (takılma olmasın), sonra katmanı açar.
  static Future<void> goster(
    BuildContext context, {
    required int seviye,
    required List<SeviyeFazi> fazlar,
    RetyRenk renk = RetyRenk.varsayilan,
  }) async {
    if (fazlar.isEmpty) return;
    final hazirlar = await _onYukle(fazlar);
    if (hazirlar == null) return;
    if (!context.mounted) {
      for (final h in hazirlar) {
        unawaited(h.ses.birak(kuyrukBekle: false));
      }
      return;
    }
    await Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: null,
        barrierDismissible: false,
        transitionDuration: girisSuresi,
        reverseTransitionDuration: cikisSuresi,
        pageBuilder: (_, animation, __) => _KatmanSayfasi(
          animation: animation,
          seviye: seviye,
          fazlar: hazirlar,
          renk: renk,
        ),
        transitionsBuilder: (_, __, ___, child) => child,
      ),
    );
  }

  static Future<List<_HazirFaz>?> _onYukle(List<SeviyeFazi> fazlar) async {
    final sesler = [
      for (final f in fazlar) SeviyeSesiFabrikasi.olustur(f.sesYolu),
    ];
    try {
      final compositions = await Future.wait([
        for (final f in fazlar) MascotLottieCache.yukle(f.asset),
      ]).timeout(const Duration(seconds: 6));
      // Ses hazırlanamazsa sessiz devam et; animasyonu geciktirme.
      await Future.wait([
        for (final s in sesler)
          s.hazirla().timeout(const Duration(seconds: 2), onTimeout: () {}),
      ]);
      return [
        for (var i = 0; i < fazlar.length; i++)
          _HazirFaz(fazlar[i], compositions[i], sesler[i]),
      ];
    } catch (e) {
      debugPrint('Seviye animasyonu yüklenemedi: $e');
      for (final s in sesler) {
        unawaited(s.birak(kuyrukBekle: false));
      }
      return null;
    }
  }
}

class _KatmanSayfasi extends StatefulWidget {
  const _KatmanSayfasi({
    required this.animation,
    required this.seviye,
    required this.fazlar,
    required this.renk,
  });

  final Animation<double> animation;
  final int seviye;
  final List<_HazirFaz> fazlar;
  final RetyRenk renk;

  @override
  State<_KatmanSayfasi> createState() => _KatmanSayfasiState();
}

class _KatmanSayfasiState extends State<_KatmanSayfasi> {
  var _faz = 0;
  var _kapandi = false;
  var _butonGorunur = false;
  final _biten = <int>{};
  var _dokunmaAcik = false;
  Timer? _dokunmaZamanlayici;

  @override
  void initState() {
    super.initState();
    _dokunmaZamanlayici = Timer(const Duration(milliseconds: 600), () {
      _dokunmaAcik = true;
    });
  }

  bool get _sonFaz => _faz == widget.fazlar.length - 1;

  void _fazBitti(int index) {
    if (!mounted || _kapandi || index != _faz) return;
    _biten.add(index);
    if (!_sonFaz) {
      setState(() => _faz = index + 1);
    } else if (widget.fazlar[index].faz.kurdele) {
      setState(() => _butonGorunur = true);
    } else {
      _kapat();
    }
  }

  void _kapat() {
    if (_kapandi || !mounted) return;
    _kapandi = true;
    _sesleriBirak();
    Navigator.of(context).pop();
  }

  var _seslerBirakildi = false;

  void _sesleriBirak() {
    if (_seslerBirakildi) return;
    _seslerBirakildi = true;
    for (var i = 0; i < widget.fazlar.length; i++) {
      // Doğal biten fazın ses kuyruğu kesilmez; atlanan/çalmayan hızlıca susar.
      unawaited(widget.fazlar[i].ses.birak(kuyrukBekle: _biten.contains(i)));
    }
  }

  void _dokun() {
    // Açılışta yanlışlıkla gelen dokunuşları yok say.
    if (!_dokunmaAcik) return;
    _kapat();
  }

  @override
  void dispose() {
    _dokunmaZamanlayici?.cancel();
    _sesleriBirak();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fazlar = widget.fazlar;
    final animation = widget.animation;
    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      namesRoute: true,
      label: 'Seviye ${widget.seviye}',
      child: Material(
        type: MaterialType.transparency,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _dokun,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedBuilder(
                animation: animation,
                builder: (_, __) {
                  final t = Curves.easeOutCubic
                      .transform(animation.value.clamp(0.0, 1.0));
                  final tint = ColoredBox(
                    color: SeviyeAnimasyonKatmani.karartma.withOpacity(
                      SeviyeAnimasyonKatmani.karartma.opacity * t,
                    ),
                  );
                  if (t < 0.02) return tint;
                  return BackdropFilter(
                    filter: ImageFilter.blur(
                      sigmaX: SeviyeAnimasyonKatmani.blurSigma * t,
                      sigmaY: SeviyeAnimasyonKatmani.blurSigma * t,
                      tileMode: TileMode.clamp,
                    ),
                    child: tint,
                  );
                },
              ),
              FadeTransition(
                opacity: animation,
                child: SafeArea(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      LayoutBuilder(
                        builder: (context, c) {
                          final kenar = math.min(
                            math.min(c.maxWidth, c.maxHeight),
                            900.0,
                          );
                          return Center(
                            child: SizedBox(
                              width: kenar,
                              height: kenar,
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 260),
                                child: _FazOynatici(
                                  key: ValueKey<int>(_faz),
                                  hazir: fazlar[_faz],
                                  renk: widget.renk,
                                  kenar: kenar,
                                  ilk: _faz == 0,
                                  routeAnimation: animation,
                                  onBitti: () => _fazBitti(_faz),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      Positioned(
                        top: 8,
                        right: 8,
                        child: IconButton(
                          tooltip: 'Kapat',
                          onPressed: _kapat,
                          icon: const Icon(
                            Icons.close_rounded,
                            color: Colors.white70,
                            size: 30,
                          ),
                        ),
                      ),
                      Positioned(
                        left: 24,
                        right: 24,
                        bottom: 28,
                        child: IgnorePointer(
                          ignoring: !_butonGorunur,
                          child: AnimatedOpacity(
                            opacity: _butonGorunur ? 1 : 0,
                            duration: const Duration(milliseconds: 300),
                            child: Center(
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(160, 50),
                                ),
                                onPressed: _kapat,
                                child: const Text(
                                  'Harika!',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FazOynatici extends StatefulWidget {
  const _FazOynatici({
    super.key,
    required this.hazir,
    required this.renk,
    required this.kenar,
    required this.ilk,
    required this.routeAnimation,
    required this.onBitti,
  });

  final _HazirFaz hazir;
  final RetyRenk renk;
  final double kenar;
  final bool ilk;
  final Animation<double> routeAnimation;
  final VoidCallback onBitti;

  @override
  State<_FazOynatici> createState() => _FazOynaticiState();
}

class _FazOynaticiState extends State<_FazOynatici>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _kontrol = AnimationController(
    vsync: this,
    duration: widget.hazir.composition.duration,
  );
  Timer? _zamanlayici;
  var _basladi = false;
  var _bitti = false;
  var _duraklatildi = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _kontrol.addStatusListener((durum) {
      if (durum != AnimationStatus.completed || _bitti) return;
      _bitir(
        // Evrimde son kare ("Seviye N" başlığı) kısa süre okunabilsin.
        widget.hazir.faz.kurdele
            ? Duration.zero
            : const Duration(milliseconds: 700),
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _planla());
  }

  void _planla() {
    if (!mounted) return;
    final rota = widget.routeAnimation;
    if (!widget.ilk || rota.status == AnimationStatus.completed) {
      _baslat();
      return;
    }
    void dinle(AnimationStatus durum) {
      if (durum == AnimationStatus.completed) {
        rota.removeStatusListener(dinle);
        if (mounted) _baslat();
      }
    }

    rota.addStatusListener(dinle);
  }

  void _baslat() {
    if (_basladi || !mounted) return;
    _basladi = true;
    // Ses ve animasyon aynı karede başlar.
    unawaited(widget.hazir.ses.cal());
    if (MediaQuery.disableAnimationsOf(context)) {
      // Hareketi azalt: son kareye yakın sabit kare göster.
      _kontrol.value = 0.9;
      _bitir(const Duration(milliseconds: 1400));
      return;
    }
    _kontrol.forward();
  }

  void _bitir(Duration bekle) {
    if (_bitti) return;
    _bitti = true;
    if (bekle == Duration.zero) {
      widget.onBitti();
    } else {
      _zamanlayici = Timer(bekle, () {
        if (mounted) widget.onBitti();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_basladi) return;
    final arkada = state != AppLifecycleState.resumed;
    if (arkada && !_duraklatildi) {
      _duraklatildi = true;
      _kontrol.stop(canceled: false);
      unawaited(widget.hazir.ses.duraklat());
    } else if (!arkada && _duraklatildi) {
      _duraklatildi = false;
      if (!_bitti) _kontrol.forward();
      unawaited(widget.hazir.ses.devamEt());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _zamanlayici?.cancel();
    _kontrol.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final faz = widget.hazir.faz;
    final kenar = widget.kenar;
    final olcek = (kenar / 280).clamp(0.9, 1.7).toDouble();
    return SizedBox(
      width: kenar,
      height: kenar,
      child: Stack(
        alignment: Alignment.center,
        children: [
          RepaintBoundary(
            child: Lottie(
              composition: widget.hazir.composition,
              controller: _kontrol,
              fit: BoxFit.contain,
              width: kenar,
              height: kenar,
              frameRate: FrameRate.max,
              delegates: faz.renkli
                  ? MascotLottieView.renkDelegates(widget.renk)
                  : null,
            ),
          ),
          if (faz.vil != null)
            MediaQuery.withNoTextScaling(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset(
                    'assets/icon/vil.png',
                    width: 42 * olcek,
                    height: 42 * olcek,
                    filterQuality: FilterQuality.medium,
                  ),
                  SizedBox(width: 6 * olcek),
                  Text(
                    '${faz.vil}',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 22 * olcek,
                      fontWeight: FontWeight.w800,
                      height: 1,
                      shadows: const [
                        Shadow(color: Color(0xE61A002E), blurRadius: 10),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          if (faz.kurdele)
            Align(
              alignment: const Alignment(0, -0.72),
              child: MediaQuery.withNoTextScaling(
                child: Transform.scale(
                  scale: olcek,
                  child: const _YeniSeviyeKurdele(),
                ),
              ),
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
