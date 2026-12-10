import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myvibel/yas_hesap_kontrol.dart';

/// Ayarlar panelindeki yaşa bağlı iki satırla aynı koşul:
/// çocuk hesabı → "Ebeveyn kontrolleri", yetişkin → "Gizli Hesap".
/// Modal sheet route'u YasHesapKapsayici'nin altında değildir; bu yüzden
/// sheet içindeki context ağaçtaki kapsamı göremez.
class _AyarlarSatirlari extends StatelessWidget {
  const _AyarlarSatirlari({required this.cocukHesabi});
  final bool cocukHesabi;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!cocukHesabi) const ListTile(title: Text('Gizli Hesap')),
        if (cocukHesabi) const ListTile(title: Text('Ebeveyn kontrolleri')),
      ],
    );
  }
}

class _Sayfa extends StatelessWidget {
  const _Sayfa({required this.acilmadanOku});

  /// true: profile_page düzeltmesi gibi, sheet açılmadan sayfa context'inden
  /// okunur. false: eski davranış, sheet builder'ının context'i kullanılır.
  final bool acilmadanOku;

  void _ac(BuildContext sayfaContext) {
    final oncekiCocuk =
        YasHesapKontrol.maybeOf(sayfaContext)?.cocukHesabi == true;
    showModalBottomSheet<void>(
      context: sayfaContext,
      builder: (sheetContext) {
        final cocuk = acilmadanOku
            ? oncekiCocuk
            : YasHesapKontrol.maybeOf(sheetContext)?.cocukHesabi == true;
        return _AyarlarSatirlari(cocukHesabi: cocuk);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () => _ac(context),
          child: const Text('Ayarlar'),
        ),
      ),
    );
  }
}

Future<void> _ac(WidgetTester tester, YasHesapKontrol kontrol,
    {required bool acilmadanOku}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: YasHesapTestKapsayici(
        kontrol: kontrol,
        child: _Sayfa(acilmadanOku: acilmadanOku),
      ),
    ),
  );
  await tester.tap(find.text('Ayarlar'));
  await tester.pumpAndSettle();
}

void main() {
  final cocukDogum = DateTime(DateTime.now().year - 16, 1, 1);
  final yetiskinDogum = DateTime(DateTime.now().year - 30, 1, 1);

  tearDown(() => YasHesapKontrol.aktifTestIcin = null);

  testWidgets('kapsayıcı altındaki sayfa çocuğu doğru görür', (tester) async {
    final k = YasHesapKontrol.testIcin(cocukDogum);
    late bool cocuk;
    await tester.pumpWidget(MaterialApp(
      home: YasHesapTestKapsayici(
        kontrol: k,
        child: Builder(builder: (context) {
          cocuk = YasHesapKontrol.maybeOf(context)?.cocukHesabi == true;
          return const SizedBox();
        }),
      ),
    ));
    expect(cocuk, isTrue);
  });

  testWidgets('eski davranış: sheet içinde kapsam görünmez (hata kanıtı)',
      (tester) async {
    await _ac(tester, YasHesapKontrol.testIcin(cocukDogum),
        acilmadanOku: false);
    expect(find.text('Ebeveyn kontrolleri'), findsNothing);
    expect(find.text('Gizli Hesap'), findsOneWidget);
  });

  testWidgets('çocuk hesabı: sheet açılmadan okununca Ebeveyn kontrolleri var',
      (tester) async {
    await _ac(tester, YasHesapKontrol.testIcin(cocukDogum),
        acilmadanOku: true);
    expect(find.text('Ebeveyn kontrolleri'), findsOneWidget);
    expect(find.text('Gizli Hesap'), findsNothing);
  });

  testWidgets('yetişkin hesabı: Gizli Hesap var, Ebeveyn kontrolleri yok',
      (tester) async {
    await _ac(tester, YasHesapKontrol.testIcin(yetiskinDogum),
        acilmadanOku: true);
    expect(find.text('Gizli Hesap'), findsOneWidget);
    expect(find.text('Ebeveyn kontrolleri'), findsNothing);
  });

  testWidgets('etkin kapsayıcı yedeği: sheet context kapsamı görmese de bulur',
      (tester) async {
    YasHesapKontrol.aktifTestIcin = YasHesapKontrol.testIcin(cocukDogum);
    await _ac(tester, YasHesapKontrol.testIcin(cocukDogum),
        acilmadanOku: false);
    expect(find.text('Ebeveyn kontrolleri'), findsOneWidget);
    expect(find.text('Gizli Hesap'), findsNothing);
  });
}