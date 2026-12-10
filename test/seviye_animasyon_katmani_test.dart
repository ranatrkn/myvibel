import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';
import 'package:myvibel/rety_renk.dart';
import 'package:myvibel/widgets/seviye_animasyon_katmani.dart';

class _Kapanis {
  _Kapanis(this.f);
  final Future<void> f;
}

class _SahteSes implements SeviyeSesi {
  _SahteSes(this.yol, this.kayit);

  final String yol;
  final List<String> kayit;

  @override
  Future<void> hazirla() async => kayit.add('hazirla:$yol');

  @override
  Future<void> cal() async => kayit.add('cal:$yol');

  @override
  Future<void> duraklat() async => kayit.add('duraklat:$yol');

  @override
  Future<void> devamEt() async => kayit.add('devam:$yol');

  @override
  Future<void> birak({required bool kuyrukBekle}) async =>
      kayit.add('birak:$yol:${kuyrukBekle ? 'kuyruk' : 'kes'}');
}

const _boyutlar = <String, Size>{
  '360x800': Size(360, 800),
  '412x915': Size(412, 915),
  '360x800-20x9': Size(360, 800),
};

Widget _uygulama(Size boyut, {EdgeInsets guvenli = EdgeInsets.zero}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.deepPurple),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        padding: guvenli,
        viewPadding: guvenli,
      ),
      child: child!,
    ),
    home: Scaffold(
      body: Builder(
        builder: (context) => Stack(
          fit: StackFit.expand,
          children: [
            // Arkadaki uygulama: belirgin şeritli, bulanıklığı gösteren zemin.
            Column(
              children: [
                for (var i = 0; i < 16; i++)
                  Expanded(
                    child: ColoredBox(
                      color: i.isEven
                          ? const Color(0xFFFFE0F0)
                          : const Color(0xFFD6E4FF),
                      child: Center(child: Text('Gönderi $i')),
                    ),
                  ),
              ],
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: ElevatedButton(
                key: const Key('ac'),
                onPressed: () {},
                child: const Text('ac'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<_Kapanis> _ac(
  WidgetTester tester,
  int seviye,
  List<SeviyeFazi> fazlar, {
  RetyRenk renk = RetyRenk.varsayilan,
}) async {
  final context = tester.element(find.byKey(const Key('ac')));
  late Future<void> kapanis;
  // Asset okuma gerçek zaman ister: runAsync içinde yükle.
  await tester.runAsync(() async {
    kapanis = SeviyeAnimasyonKatmani.goster(
      context,
      seviye: seviye,
      fazlar: fazlar,
      renk: renk,
    );
    await Future<void>.delayed(const Duration(milliseconds: 600));
  });
  return _Kapanis(kapanis);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<String> kayit;

  setUp(() {
    kayit = [];
    SeviyeSesiFabrikasi.olustur = (yol) => _SahteSes(yol, kayit);
  });

  for (final girdi in _boyutlar.entries) {
    final ad = girdi.key;
    final boyut = girdi.value;
    final guvenli = ad.contains('20x9')
        ? const EdgeInsets.only(top: 40, bottom: 26)
        : EdgeInsets.zero;

    testWidgets('kutlama $ad: ses animasyonla başlar, kırpılmaz, Harika kapatır',
        (tester) async {
      await tester.binding.setSurfaceSize(boyut);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_uygulama(boyut, guvenli: guvenli));

      final kapanis = await _ac(
        tester,
        3,
        const [SeviyeFazi.kutlama(vil: 7)],
      );
      // Rota açılırken henüz ses çalmaz; giriş bitince birlikte başlar.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(kayit.where((e) => e.startsWith('cal:')), isEmpty);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(kayit, contains('hazirla:sounds/vibel-kutlama.ogg'));
      expect(kayit, contains('cal:sounds/vibel-kutlama.ogg'));

      await tester.pump(const Duration(milliseconds: 1000));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/katman_kutlama_$ad.png'),
      );

      // Çerçeve içinde ve kırpılmadan.
      final lottie = tester.getRect(find.byType(Lottie));
      final ekran = Offset.zero & boyut;
      expect(ekran.contains(lottie.topLeft), isTrue);
      expect(ekran.inflate(0.5).contains(lottie.bottomRight), isTrue);
      expect(lottie.width, closeTo(boyut.width, 0.5));
      for (final metin in ['Yeni Seviye', '7']) {
        final r = tester.getRect(find.text(metin));
        expect(lottie.contains(r.topLeft), isTrue, reason: metin);
        expect(lottie.contains(r.bottomRight), isTrue, reason: metin);
      }
      // Güvenli alan: Harika düğmesi alt çentikle çakışmaz.
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pump(const Duration(milliseconds: 400));
      final dugme = tester.getRect(find.text('Harika!'));
      expect(dugme.bottom, lessThanOrEqualTo(boyut.height - guvenli.bottom));

      await tester.tap(find.text('Harika!'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.runAsync(() => kapanis.f);
      expect(find.byType(Lottie), findsNothing);
      // Doğal biten sesin kuyruğu kesilmez.
      expect(kayit, contains('birak:sounds/vibel-kutlama.ogg:kuyruk'));
    });
  }

  for (final girdi in _boyutlar.entries.take(2)) {
    final ad = girdi.key;
    final boyut = girdi.value;
    testWidgets('evrim 5→6 $ad: tam ekran, otomatik kapanır', (tester) async {
      await tester.binding.setSurfaceSize(boyut);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_uygulama(boyut));
      final evrim = SeviyeFazi.evrim(6)!;
      final kapanis = await _ac(tester, 6, [evrim]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(kayit, contains('cal:sounds/vibel-evrim-5-6.ogg'));
      await tester.pump(const Duration(milliseconds: 3000));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/katman_evrim6_orta_$ad.png'),
      );
      final lottie = tester.getRect(find.byType(Lottie));
      expect(lottie.width, closeTo(boyut.width, 0.5));
      expect((Offset.zero & boyut).inflate(0.5).contains(lottie.bottomRight),
          isTrue);
      // Animasyon (6,2 sn) + bekleme sonrası kendiliğinden kapanır.
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.runAsync(() => kapanis.f);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(Lottie), findsNothing);
      expect(kayit, contains('birak:sounds/vibel-evrim-5-6.ogg:kuyruk'));
    });
  }

  testWidgets('dokunuş atlar: ses kısılıp kesilir, taşma yok', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_uygulama(const Size(360, 800)));
    final kapanis = await _ac(tester, 11, [SeviyeFazi.evrim(11)!]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.tapAt(const Offset(180, 400));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.runAsync(() => kapanis.f);
    expect(find.byType(Lottie), findsNothing);
    expect(kayit, contains('birak:sounds/vibel-evrim-10-11.ogg:kes'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('kutlama + evrim tek katmanda ardışık oynar', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_uygulama(const Size(412, 915)));
    final kapanis = await _ac(tester, 21, [
      const SeviyeFazi.kutlama(vil: 12),
      SeviyeFazi.evrim(21)!,
    ]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 2400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(kayit, contains('cal:sounds/vibel-evrim-20-21.ogg'));
    for (var i = 0; i < 40 && find.byType(Lottie).evaluate().isNotEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    await tester.runAsync(() => kapanis.f);
    expect(find.byType(Lottie), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hareketi azalt: sabit kare, çökme yok', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(_uygulama(const Size(360, 800)));
    final kapanis = await _ac(tester, 6, [SeviyeFazi.evrim(6)!]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pump(const Duration(milliseconds: 800));
    await tester.runAsync(() => kapanis.f);
    expect(find.byType(Lottie), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final renk in [RetyRenk.mavi, RetyRenk.mor, RetyRenk.kirmizi, RetyRenk.yesil]) {
    for (final seviye in [6, 11]) {
      testWidgets('evrim $seviye Vibel rengi ${renk.id}: renk uygulanır', (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(_uygulama(const Size(360, 800)));
        final kapanis = await _ac(
          tester,
          seviye,
          [SeviyeFazi.evrim(seviye)!],
          renk: renk,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 2000));
        final lottie = tester.widget<Lottie>(find.byType(Lottie));
        // Varsayılan (mavi): filtre yok, onaylı önizlemeyle birebir aynı.
        expect(lottie.delegates == null, renk == RetyRenk.mavi);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/katman_evrim${seviye}_renk_${renk.id}_a.png'),
        );
        await tester.pump(const Duration(milliseconds: 2000));
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/katman_evrim${seviye}_renk_${renk.id}_b.png'),
        );
        await tester.tapAt(const Offset(180, 400));
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 500));
        }
        await tester.runAsync(() => kapanis.f);
      });
    }
  }

  testWidgets('kutlama renklenmez (konfeti/vil), Vibel rengi ne olursa olsun',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_uygulama(const Size(360, 800)));
    final kapanis = await _ac(
      tester,
      3,
      const [SeviyeFazi.kutlama(vil: 7)],
      renk: RetyRenk.mor,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.widget<Lottie>(find.byType(Lottie)).delegates, isNull);
    await tester.tapAt(const Offset(180, 400));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    await tester.runAsync(() => kapanis.f);
  });
}