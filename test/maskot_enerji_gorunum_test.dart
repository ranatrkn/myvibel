import 'package:flutter_test/flutter_test.dart';
import 'package:myvibel/maskot_servis.dart';

void main() {
  final simdi = DateTime.now().millisecondsSinceEpoch;
  const saat = 60 * 60 * 1000;

  Map<String, dynamic> temel() => {
        'isim': 'Pamuk',
        'seviye': 12,
        'gelisimPuani': 0,
        'etkilesimPuani': 2,
        'tokluk': 0,
        'enerji': 20,
        'mutluluk': 50,
      };

  test('bayat uyku kaydi (uyku bitmis, alan 0 degil): ekran enerjisi uyuYap ile ayni', () {
    final robot = temel()
      ..['uykuBaslangicMs'] = simdi - 30 * saat
      ..['uykuBitisMs'] = simdi - 20 * saat
      ..['uykuBaslangicEnerji'] = 20;
    final ekran = MascotServis.parse(robot);
    // Uyku coktan bitti, ekranda "Uyu" degil; enerji uykuyla dolmus olmali.
    expect(ekran.uykuBitisMs > simdi, isFalse);
    expect(ekran.enerji, 100);
  });

  test('uyku alanlari 0: aclikla dusen enerji ekranda gorunur', () {
    final robot = temel()
      ..['uykuBitisMs'] = 0
      ..['enerji'] = 70
      ..['sonToklukTickMs'] = simdi - 20 * saat
      ..['sonEnerjiDususMs'] = simdi - 20 * saat;
    final ekran = MascotServis.parse(robot);
    expect(ekran.tokluk, 0);
    expect(ekran.enerji, lessThan(70));
  });

  test('uyurken enerji uyku ilerlemesine gore artar', () {
    final robot = temel()
      ..['enerji'] = 20
      ..['uykuBaslangicMs'] = simdi - 1 * saat
      ..['uykuBitisMs'] = simdi + 10 * saat
      ..['uykuBaslangicEnerji'] = 20;
    final ekran = MascotServis.parse(robot);
    expect(ekran.enerji, greaterThanOrEqualTo(20));
  });
}
