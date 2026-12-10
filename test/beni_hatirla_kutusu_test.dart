import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myvibel/app_theme.dart';
import 'package:myvibel/login_page.dart';
import 'package:myvibel/web_oturum_kaliciligi.dart';
import 'package:myvibel/widgets/beni_hatirla_kutusu.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pomp(WidgetTester tester, Widget w) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(theme: VibeAppTheme.dark, home: w));
    await tester.pump();
  }

  Checkbox kutu(WidgetTester tester) =>
      tester.widget<Checkbox>(find.byKey(const ValueKey('beni_hatirla_kutusu')));

  testWidgets('web girişinde kutu görünür ve varsayılan işaretli', (tester) async {
    await pomp(tester, const VibeHomePage(beniHatirlaGoster: true));
    expect(find.text('Beni hatırla'), findsOneWidget);
    expect(kutu(tester).value, isTrue);
  });

  testWidgets('web dışında (Android/iOS) kutu hiç görünmez', (tester) async {
    await pomp(tester, const VibeHomePage(beniHatirlaGoster: false));
    expect(find.text('Beni hatırla'), findsNothing);
    // Testler web değil: varsayılan da gizli olmalı.
    await pomp(tester, const VibeHomePage());
    expect(find.text('Beni hatırla'), findsNothing);
  });

  testWidgets('dokununca kaldırılır, "dokunuldu" ile birlikte kaydedilir',
      (tester) async {
    await pomp(tester, const VibeHomePage(beniHatirlaGoster: true));
    await tester.tap(find.byKey(const ValueKey('beni_hatirla_kutusu')));
    await tester.pump();
    expect(kutu(tester).value, isFalse);
    final kayit = await WebOturumKaliciligi.tercihOku();
    expect(kayit.hatirla, isFalse);
    expect(kayit.dokunuldu, isTrue);
  });

  testWidgets('yazıya dokunmak da kutuyu değiştirir', (tester) async {
    await pomp(tester, const VibeHomePage(beniHatirlaGoster: true));
    await tester.tap(find.text('Beni hatırla'));
    await tester.pump();
    expect(kutu(tester).value, isFalse);
    await tester.tap(find.text('Beni hatırla'));
    await tester.pump();
    expect(kutu(tester).value, isTrue);
    expect((await WebOturumKaliciligi.tercihOku()).dokunuldu, isTrue);
  });

  testWidgets('önceki seçim hatırlanır', (tester) async {
    SharedPreferences.setMockInitialValues({
      WebOturumKaliciligi.prefsHatirla: false,
      WebOturumKaliciligi.prefsDokunuldu: true,
    });
    await pomp(tester, const VibeHomePage(beniHatirlaGoster: true));
    await tester.pump();
    expect(kutu(tester).value, isFalse);
  });

  testWidgets('kutu tek başına: değer ve geri çağrı', (tester) async {
    bool? gelen;
    await pomp(
      tester,
      Scaffold(
        body: BeniHatirlaKutusu(deger: true, onChanged: (v) => gelen = v),
      ),
    );
    await tester.tap(find.text('Beni hatırla'));
    expect(gelen, isFalse);
  });
}