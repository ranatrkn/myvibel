import 'package:flutter_test/flutter_test.dart';
import 'package:myvibel/web_bildirim_platform.dart';
import 'package:myvibel/web_bildirim_servis.dart';

void main() {
  test('web dışında ayarlardan izin istenemez, güvenle denied döner', () async {
    expect(WebBildirimServis.instance.izinIstenebilir, isFalse);
    expect(await WebBildirimServis.instance.izniAyarlardanIste(), 'denied');
  });

  test('web dışı platform her zaman görünür sayılır ve dinleme iptal edilir', () {
    final p = webBildirimPlatformOlustur();
    expect(p.sekmeGorunur, isTrue);
    var cagri = 0;
    final iptal = p.gorunurlukDinle(() => cagri++);
    iptal();
    expect(cagri, 0);
  });
}
