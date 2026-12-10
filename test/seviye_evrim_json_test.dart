// Evrim animasyonlarının Flutter (lottie-flutter) yorumuyla doğrulanması:
// her an yalnız tek biçim görünür, eski biçim arkada kalmaz, son kareler yeni biçimi gösterir.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';
import 'package:myvibel/widgets/mascot_lottie_cache.dart';
import 'package:myvibel/widgets/maskot_lottie_view.dart';

const _izlenen = [
  'old_art', 'old_sil', 'old_halo', 'new_art', 'new_sil', 'new_halo',
  'egg_art', 'egg_sil', 'baby_art', 'baby_sil',
];

Future<LottieComposition> _yukle(WidgetTester tester, int seviye) async {
  final asset = MascotLottieView.seviyeGecisAsset(seviye)!;
  late LottieComposition c;
  await tester.runAsync(() async => c = await MascotLottieCache.yukle(asset));
  return c;
}

Future<Map<double, Map<String, double>>> _olc(
  WidgetTester tester,
  LottieComposition c,
  List<double> kareler,
) async {
  final toplam = c.endFrame - c.startFrame;
  final ctl = AnimationController(vsync: tester, duration: c.duration);
  addTearDown(ctl.dispose);
  final yakalanan = <String, double>{};
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Lottie(
        composition: c,
        controller: ctl,
        width: 200,
        height: 200,
        frameRate: FrameRate.max,
        delegates: LottieDelegates(
          values: [
            for (final ad in _izlenen)
              ValueDelegate.transformOpacity(
                [ad, '**'],
                callback: (i) {
                  final s = (i.startValue ?? 0).toDouble();
                  final e = (i.endValue ?? 0).toDouble();
                  final v = s + (e - s) * i.interpolatedKeyframeProgress;
                  yakalanan[ad] = v;
                  return v.round();
                },
              ),
          ],
        ),
      ),
    ),
  );
  final sonuc = <double, Map<String, double>>{};
  for (final f in kareler) {
    yakalanan.clear();
    ctl.value = f / toplam;
    await tester.pump();
    sonuc[f] = {for (final ad in _izlenen) ad: yakalanan[ad] ?? 0};
  }
  return sonuc;
}

List<double> _aralik(double bas, double bit, double adim) => [
      for (var f = bas; f <= bit; f += adim) double.parse(f.toStringAsFixed(3)),
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final seviye in [11, 21]) {
    testWidgets('$seviye: değişimde tek biçim görünür, hayalet yok',
        (tester) async {
      final c = await _yukle(tester, seviye);
      // Tam sayı kareler (geçiş anları dahil) ve kesirli kareler.
      final kareler = {..._aralik(56, 185, 1), ..._aralik(56.13, 185, 0.37)}
          .toList()
        ..sort();
      final o = await _olc(tester, c, kareler);
      for (final e in o.entries) {
        final f = e.key;
        final v = e.value;
        final eski = v['old_sil']!;
        final yeni = v['new_sil']!;
        // Hiçbir karede iki biçim birden (ne tam ne yarı saydam).
        final goruluyor = (eski > 1 ? 1 : 0) + (yeni > 1 ? 1 : 0);
        expect(goruluyor, 1, reason: 'kare $f: eski=$eski yeni=$yeni');
        expect(eski == 0 || eski >= 99, isTrue, reason: 'kare $f eski=$eski');
        expect(yeni == 0 || yeni >= 99, isTrue, reason: 'kare $f yeni=$yeni');
        if (f >= 65) {
          expect(v['old_art'], 0, reason: 'kare $f eski resim kaldı');
          expect(v['new_art'], 0, reason: 'kare $f yeni resim erken göründü');
        }
        if (eski == 0) expect(v['old_halo'], 0, reason: 'kare $f eski halo');
        if (yeni == 0) expect(v['new_halo'], 0, reason: 'kare $f yeni halo');
      }
    });

    testWidgets('$seviye: sondaki kareler yeni biçimi tam opak gösterir',
        (tester) async {
      final c = await _yukle(tester, seviye);
      final toplam = c.endFrame - c.startFrame;
      expect(toplam, greaterThanOrEqualTo(330),
          reason: 'yeni biçim en az ~2 sn görünmeli');
      final o = await _olc(tester, c, _aralik(206, toplam - 0.5, 1.5));
      for (final e in o.entries) {
        final v = e.value;
        expect(v['new_art'], greaterThanOrEqualTo(99), reason: 'kare ${e.key}');
        expect(v['old_art'], 0, reason: 'kare ${e.key}');
        expect(v['old_sil'], 0, reason: 'kare ${e.key}');
        expect(v['old_halo'], 0, reason: 'kare ${e.key}');
        expect(v['new_sil'], 0, reason: 'kare ${e.key} silüet kalmamalı');
      }
    });
  }

  testWidgets('6: yumurta sonrası yalnız bebek görünür', (tester) async {
    final c = await _yukle(tester, 6);
    final toplam = c.endFrame - c.startFrame;
    expect(toplam, greaterThanOrEqualTo(360));
    final o = await _olc(tester, c, _aralik(240, toplam - 0.5, 1.5));
    for (final e in o.entries) {
      expect(e.value['baby_art'], greaterThanOrEqualTo(99),
          reason: 'kare ${e.key}');
      expect(e.value['egg_art'], 0, reason: 'kare ${e.key}');
      expect(e.value['egg_sil'], 0, reason: 'kare ${e.key}');
    }
  });
}
