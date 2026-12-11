import 'package:flutter_test/flutter_test.dart';
import 'package:myvibel/maskot_bildirim_servis.dart';
import 'package:myvibel/maskot_servis.dart';

void main() {
  group('Yumurta döneminde açlık/uyku hatırlatması yok', () {
    test('1-5. seviye yumurta, 6+ değil', () {
      for (var s = 1; s <= 5; s++) {
        expect(MaskotBildirimServis.yumurtaDonemiMi(s), isTrue, reason: 'sv $s');
      }
      for (var s = 6; s <= 25; s++) {
        expect(MaskotBildirimServis.yumurtaDonemiMi(s), isFalse, reason: 'sv $s');
      }
    });

    test('yumurta Vibel görülünce bekleyen hatırlatmalar iptal edilir', () async {
      var iptal = 0;
      MascotServis.yumurtaTemizlikZorla = () async => iptal++;
      addTearDown(() => MascotServis.yumurtaTemizlikZorla = null);

      MascotServis.yumurtaHatirlatmalariniTemizle({'seviye': 2, 'isim': 'Pamuk'});
      await Future<void>.delayed(Duration.zero);
      expect(iptal, 1);

      // Seviye yoksa varsayılan 1 (yumurta).
      MascotServis.yumurtaHatirlatmalariniTemizle(<String, dynamic>{});
      await Future<void>.delayed(Duration.zero);
      expect(iptal, 2);
    });

    test('yumurtadan çıkmış Vibel için iptal çağrılmaz (normal planlama sürer)',
        () async {
      var iptal = 0;
      MascotServis.yumurtaTemizlikZorla = () async => iptal++;
      addTearDown(() => MascotServis.yumurtaTemizlikZorla = null);

      MascotServis.yumurtaHatirlatmalariniTemizle({'seviye': 6});
      MascotServis.yumurtaHatirlatmalariniTemizle({'seviye': 12});
      await Future<void>.delayed(Duration.zero);
      expect(iptal, 0);
    });
  });
}
