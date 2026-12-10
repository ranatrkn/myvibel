import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myvibel/ebeveyn_kontrol.dart';

/// Süre kapısıyla aynı yapı: altta uygulama, süre dolunca üstte opak
/// "süre doldu" katmanı. Katman kalkınca alttaki uygulama durumu korunur.
class _Kapi extends StatelessWidget {
  const _Kapi({required this.doldu, required this.child});
  final bool doldu;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        if (doldu)
          const Positioned.fill(
            child: EbeveynSureDolduEkrani(),
          ),
      ],
    );
  }
}

class _Sayac extends StatefulWidget {
  const _Sayac();
  @override
  State<_Sayac> createState() => _SayacState();
}

class _SayacState extends State<_Sayac> {
  int sayi = 0;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () => setState(() => sayi++),
          child: Text('sayaç $sayi'),
        ),
      ),
    );
  }
}

void main() {
  final bugun = EbeveynKontrol.utcGun();

  group('PIN onayı', () {
    test('yanlış PIN: başarı şekli reddedildi, sunucudaki sonOnayMs eski', () {
      expect(
        EbeveynKontrol.pinOnayiSunucudaMi(
          yazilanOnayMs: 2000,
          sunucuAyar: {'sonOnayMs': 1000, 'pinVar': true},
        ),
        isFalse,
      );
    });

    test('doğru PIN: sunucudaki sonOnayMs bu denemenin damgası', () {
      expect(
        EbeveynKontrol.pinOnayiSunucudaMi(
          yazilanOnayMs: 2000,
          sunucuAyar: {'sonOnayMs': 2000, 'pinVar': true},
        ),
        isTrue,
      );
    });

    test('PIN yok / ayar yok / alan yok: doğru sayılmaz', () {
      expect(
        EbeveynKontrol.pinOnayiSunucudaMi(
          yazilanOnayMs: 0,
          sunucuAyar: {'pinVar': false},
        ),
        isFalse,
      );
      expect(
        EbeveynKontrol.pinOnayiSunucudaMi(yazilanOnayMs: 0, sunucuAyar: null),
        isFalse,
      );
      expect(
        EbeveynKontrol.pinOnayiSunucudaMi(
          yazilanOnayMs: 5,
          sunucuAyar: {'sonOnayMs': '5'},
        ),
        isFalse,
      );
    });
  });

  group('Süre sınırı', () {
    test('kullanım limite ulaşınca doldu', () {
      expect(
        EbeveynKontrol.limitDolduMu(
            limitDk: 30, kullanilanDk: 30, gun: bugun, bugun: bugun),
        isTrue,
      );
    });

    test('limit bugünkü kullanımın üstüne çıkarılınca açılır', () {
      expect(
        EbeveynKontrol.limitDolduMu(
            limitDk: 60, kullanilanDk: 30, gun: bugun, bugun: bugun),
        isFalse,
      );
    });

    test('önceki UTC gününün kullanımı sayılmaz', () {
      expect(
        EbeveynKontrol.limitDolduMu(
            limitDk: 15, kullanilanDk: 90, gun: bugun - 1, bugun: bugun),
        isFalse,
      );
    });
  });

  testWidgets('süre dolunca opak katman; limit artınca kalkar, durum korunur',
      (tester) async {
    Widget kur(bool doldu) => MaterialApp(
          home: _Kapi(doldu: doldu, child: const _Sayac()),
        );
    await tester.pumpWidget(kur(false));
    await tester.tap(find.text('sayaç 0'));
    await tester.pump();
    expect(find.text('sayaç 1'), findsOneWidget);

    await tester.pumpWidget(kur(true));
    await tester.pump();
    expect(find.text('Günlük kullanım süresi doldu.'), findsOneWidget);
    // Alttaki uygulama ağaçta kalır (sökülmez).
    expect(find.text('sayaç 1', skipOffstage: false), findsOneWidget);
    final material = tester.widget<Material>(
      find.descendant(
        of: find.byType(EbeveynSureDolduEkrani),
        matching: find.byType(Material),
      ).first,
    );
    expect(material.color?.alpha, 255);

    await tester.pumpWidget(kur(false));
    await tester.pump();
    expect(find.text('Günlük kullanım süresi doldu.'), findsNothing);
    expect(find.text('sayaç 1'), findsOneWidget);
  });
}