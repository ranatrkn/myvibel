import 'package:flutter_test/flutter_test.dart';
import 'package:myvibel/web_bildirim_servis.dart';

WebBildirimOge oge(String id, int? ms, {Map<String, dynamic>? data}) =>
    WebBildirimOge(id: id, zamanMs: ms, data: data ?? {'tip': 'like'});

void main() {
  group('WebBildirimTespit', () {
    test('ilk yükleme (eski bildirimler) hiçbir şey göstermez', () {
      final t = WebBildirimTespit();
      expect(t.isle([oge('a', 100), oge('b', 200)]), isEmpty);
    });

    test('ilk yüklemeden sonra gelen yeni belge gösterilir, bir kez', () {
      final t = WebBildirimTespit()..isle([oge('a', 100), oge('b', 200)]);
      final yeni = t.isle([oge('c', 300)]);
      expect(yeni.map((o) => o.id), ['c']);
      expect(t.isle([oge('c', 300)]), isEmpty);
    });

    test('okundu gibi sonradan değişen eski belge tekrar bildirim üretmez', () {
      final t = WebBildirimTespit()..isle([oge('a', 100)]);
      expect(t.isle([oge('a', 100)]), isEmpty);
    });

    test('sunucu zamanı henüz yoksa bekler, zaman gelince gösterir', () {
      final t = WebBildirimTespit()..isle([oge('a', 100)]);
      expect(t.isle([oge('b', null)]), isEmpty);
      expect(t.isle([oge('b', 500)]).map((o) => o.id), ['b']);
    });

    test('silinen yerine pencereye giren ESKİ belge gösterilmez', () {
      final t = WebBildirimTespit()..isle([oge('a', 300), oge('b', 200)]);
      expect(t.isle([oge('eski', 50)]), isEmpty);
    });

    test('boş koleksiyonla başlayınca ilk gelen gösterilir', () {
      final t = WebBildirimTespit()..isle(const []);
      expect(t.isle([oge('a', 10)]).map((o) => o.id), ['a']);
    });

    test('aynı anda gelenler zaman sırasıyla döner', () {
      final t = WebBildirimTespit()..isle([oge('a', 100)]);
      final yeni = t.isle([oge('c', 400), oge('b', 300)]);
      expect(yeni.map((o) => o.id), ['b', 'c']);
    });
  });

  group('WebBildirimMetni', () {
    test('mesaj: başlık gönderen, gövde mesaj metni', () {
      final m = WebBildirimMetni.olustur({
        'tip': 'message',
        'gonderenKullaniciAdi': 'ayse',
        'metin': 'Selam!',
      })!;
      expect(m.baslik, '@ayse');
      expect(m.govde, 'Selam!');
    });

    test('beğeni, yorum, takip metinleri', () {
      expect(
        WebBildirimMetni.olustur(
          {'tip': 'like', 'gonderenKullaniciAdi': 'ali'},
        )!.govde,
        '@ali gönderini beğendi',
      );
      expect(
        WebBildirimMetni.olustur({
          'tip': 'comment',
          'gonderenKullaniciAdi': 'ali',
          'yorumMetin': 'harika',
        })!.govde,
        '@ali gönderine yorum yaptı: harika',
      );
      expect(
        WebBildirimMetni.olustur(
          {'tip': 'follow', 'gonderenKullaniciAdi': 'ali'},
        )!.govde,
        '@ali seni takip etmeye başladı',
      );
    });

    test('uzun mesaj kısaltılır', () {
      final m = WebBildirimMetni.olustur({
        'tip': 'message',
        'gonderenKullaniciAdi': 'ali',
        'metin': 'a' * 500,
      })!;
      expect(m.govde.length, lessThan(200));
      expect(m.govde.endsWith('…'), isTrue);
    });

    test('bilinmeyen tip ve boş metin: gösterilmez', () {
      expect(WebBildirimMetni.olustur({'tip': 'bilinmeyen'}), isNull);
      expect(
        WebBildirimMetni.olustur({'tip': 'bilinmeyen', 'metin': 'x'}),
        isNotNull,
      );
    });
  });
}