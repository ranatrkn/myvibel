import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myvibel/app_theme.dart';
import 'package:myvibel/widgets/gonderi_paylasim_sayfasi.dart';

void main() {
  const kisiler = [
    GonderiAlici(
      uid: 'a',
      adSoyad: 'Ayşe Yılmaz',
      kullaniciAdi: 'ayse',
      avatarKey: 'cat_pink',
    ),
    GonderiAlici(
      uid: 'b',
      adSoyad: 'Mehmet Demir',
      kullaniciAdi: 'mehmet',
      avatarKey: 'dog_brown',
    ),
  ];

  Future<void> pomp(
    WidgetTester tester, {
    required bool dis,
    List<GonderiAlici> liste = kisiler,
    ValueChanged<List<String>>? onGonder,
  }) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: VibeAppTheme.dark,
        home: Scaffold(
          body: GonderiPaylasimSayfasi(
            kisiler: liste,
            disPaylasim: dis,
            onGonder: onGonder,
          ),
        ),
      ),
    );
  }

  test('arama Türkçe karakteri katlar, yakın sohbet öne alınır', () {
    expect(
      GonderiPaylasimSirasi.filtrele(kisiler, 'ayse').single.uid,
      'a',
    );
    expect(
      GonderiPaylasimSirasi.filtrele(kisiler, 'mehmet').single.uid,
      'b',
    );
    expect(GonderiPaylasimSirasi.filtrele(kisiler, 'yok'), isEmpty);
    final sirali = GonderiPaylasimSirasi.yakinlariOneAl(kisiler, const ['b']);
    expect(sirali.map((k) => k.uid).toList(), ['b', 'a']);
  });

  testWidgets('avatar seçilir, sayı artar, gönder seçilenleri verir',
      (tester) async {
    List<String>? giden;
    await pomp(tester, dis: true, onGonder: (uidler) => giden = uidler);
    expect(find.text('Gönder (1)'), findsNothing);

    await tester.tap(find.byKey(const Key('gonderi-paylas-alici-a')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('gonderi-paylas-alici-b')));
    await tester.pump();
    expect(find.text('Gönder (2)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('gonderi-paylas-gonder')));
    await tester.pump();
    expect(giden, ['a', 'b']);

    await tester.tap(find.byKey(const Key('gonderi-paylas-alici-a')));
    await tester.pump();
    expect(find.text('Gönder (1)'), findsOneWidget);
  });

  testWidgets('arama kutusu görünen kişileri süzer', (tester) async {
    await pomp(tester, dis: true);
    await tester.enterText(find.byKey(const Key('gonderi-paylas-ara')), 'ayse');
    await tester.pump();
    expect(find.text('Ayşe Yılmaz'), findsOneWidget);
    expect(find.text('Mehmet Demir'), findsNothing);
  });

  testWidgets('gizli veya çocuk hesabında ikon satırı yok', (tester) async {
    await pomp(tester, dis: false, liste: const []);
    expect(find.text('İletmek için önce birini takip et.'), findsOneWidget);
    expect(find.byKey(const Key('gonderi-paylas-dis-satir')), findsNothing);
    expect(find.text('Linki kopyala'), findsNothing);
  });

  testWidgets('boş takip listesinde dış ikonlar durur', (tester) async {
    await pomp(tester, dis: true, liste: const []);
    expect(find.text('İletmek için önce birini takip et.'), findsOneWidget);
    expect(find.text('WhatsApp'), findsNothing);
    expect(find.text('Instagram'), findsNothing);
    expect(find.text('Linki kopyala'), findsOneWidget);
    expect(find.text('Diğer'), findsOneWidget);
  });
}
