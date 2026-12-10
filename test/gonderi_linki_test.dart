import 'package:flutter_test/flutter_test.dart';
import 'package:myvibel/gonderi_linki.dart';
import 'package:myvibel/maskot_servis.dart';

void main() {
  test('gönderi linki hash rotasından okunur ve metne yazılır', () {
    const id = 'abc_123';
    final uri = Uri.parse('https://myvibel.com/app/#/post/$id');
    expect(GonderiLinki.idCoz(uri), id);
    expect(
      GonderiLinki.webLinki(id),
      'https://myvibel.com/app/#/post/$id',
    );
    expect(
      GonderiLinki.paylasMetni(id),
      "MyVibel'da bu gönderiye bak: https://myvibel.com/app/#/post/$id",
    );
    expect(
      GonderiLinki.idCoz(Uri.parse('https://myvibel.com/app/post/$id')),
      id,
    );
    expect(GonderiLinki.idCoz(Uri.parse('https://myvibel.com/app/')), isNull);
  });

  test('gizli hesap ve çocuk hesabında dış paylaşım kapalı', () {
    expect(
      GonderiLinki.disPaylasimGoster(
        ownerHesapGizli: false,
        cocukHesabi: false,
      ),
      isTrue,
    );
    expect(
      GonderiLinki.disPaylasimGoster(
        ownerHesapGizli: true,
        cocukHesabi: false,
      ),
      isFalse,
    );
    expect(
      GonderiLinki.disPaylasimGoster(
        ownerHesapGizli: false,
        cocukHesabi: true,
      ),
      isFalse,
    );
  });

  test('yumurta seviye metinleri 2-5, çıkış metni ayrı', () {
    expect(MascotServis.yumurtaSeviyeMetni(2), 'Yumurtam çatlamaya başladı!');
    expect(MascotServis.yumurtaSeviyeMetni(3), 'Yumurtam biraz daha çatladı!');
    expect(
      MascotServis.yumurtaSeviyeMetni(4),
      'Çatlaklar büyüyor, içeriden sesler geliyor!',
    );
    expect(MascotServis.yumurtaSeviyeMetni(5), 'Kabuğum neredeyse kırıldı!');
    expect(MascotServis.yumurtaSeviyeMetni(6), isNull);
    expect(
      MascotServis.seviyeOdulAciklamasi(6),
      contains('Kabuğumdan çıktım'),
    );
  });
}
