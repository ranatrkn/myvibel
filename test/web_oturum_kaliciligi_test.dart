import 'package:flutter_test/flutter_test.dart';
import 'package:myvibel/web_oturum_kaliciligi.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('BeniHatirlaTercihi kararı', () {
    test('varsayılan: işaretli, dokunulmamış; giriş anında SESSION', () {
      const t = BeniHatirlaTercihi();
      expect(t.hatirla, isTrue);
      expect(t.dokunuldu, isFalse);
      expect(t.girisAnindaKalici, isFalse);
    });

    test('18+ ve dokunulmamış işaretli: LOCAL', () {
      expect(const BeniHatirlaTercihi().kaliciMi(yasAltiMi: false), isTrue);
    });

    test('18 yaş altı ve dokunulmamış: SESSION', () {
      expect(const BeniHatirlaTercihi().kaliciMi(yasAltiMi: true), isFalse);
    });

    test('18 yaş altı ama kullanıcı kutuyu kendisi işaretlediyse: LOCAL', () {
      final t = const BeniHatirlaTercihi().kutuDegisti(true);
      expect(t.dokunuldu, isTrue);
      expect(t.girisAnindaKalici, isTrue);
      expect(t.kaliciMi(yasAltiMi: true), isTrue);
    });

    test('kutu kaldırıldıysa herkes için SESSION', () {
      final t = const BeniHatirlaTercihi().kutuDegisti(false);
      expect(t.girisAnindaKalici, isFalse);
      expect(t.kaliciMi(yasAltiMi: false), isFalse);
      expect(t.kaliciMi(yasAltiMi: true), isFalse);
    });
  });

  group('WebOturumKaliciligi akışı', () {
    late List<bool> uygulananlar;
    late DateTime saat;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      WebOturumKaliciligi.testIcinSifirla();
      uygulananlar = [];
      saat = DateTime(2026, 12, 10, 12);
      WebOturumKaliciligi.webZorla = true;
      WebOturumKaliciligi.simdi = () => saat;
      WebOturumKaliciligi.uygulayiciZorla = (k) async => uygulananlar.add(k);
    });

    tearDown(WebOturumKaliciligi.testIcinSifirla);

    test('yetişkin, kutuya dokunmadı: önce SESSION, yaş gelince LOCAL', () async {
      await WebOturumKaliciligi.girisOncesi(const BeniHatirlaTercihi());
      expect(uygulananlar, [false]);
      expect(WebOturumKaliciligi.kalici.value, isFalse);

      await WebOturumKaliciligi.yasBelirlendi(yasAltiMi: false);
      expect(uygulananlar, [false, true]);
      expect(WebOturumKaliciligi.kalici.value, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(WebOturumKaliciligi.prefsKalici), isTrue);
    });

    test('çocuk hesap, kutuya dokunmadı: SESSION kalır', () async {
      await WebOturumKaliciligi.girisOncesi(const BeniHatirlaTercihi());
      await WebOturumKaliciligi.yasBelirlendi(yasAltiMi: true);
      expect(uygulananlar, [false, false]);
      expect(WebOturumKaliciligi.kalici.value, isFalse);
    });

    test('çocuk hesap, kutuyu kendisi işaretledi: LOCAL', () async {
      final t = const BeniHatirlaTercihi().kutuDegisti(true);
      await WebOturumKaliciligi.girisOncesi(t);
      expect(uygulananlar, [true]);
      await WebOturumKaliciligi.yasBelirlendi(yasAltiMi: true);
      expect(WebOturumKaliciligi.kalici.value, isTrue);
    });

    test('kutu kaldırıldı: yetişkin bile SESSION', () async {
      final t = const BeniHatirlaTercihi().kutuDegisti(false);
      await WebOturumKaliciligi.girisOncesi(t);
      await WebOturumKaliciligi.yasBelirlendi(yasAltiMi: false);
      expect(uygulananlar, [false, false]);
      expect(WebOturumKaliciligi.kalici.value, isFalse);
    });

    test('yaş kontrolü yalnızca girişten sonra bir kez işlenir', () async {
      await WebOturumKaliciligi.yasBelirlendi(yasAltiMi: false);
      expect(uygulananlar, isEmpty); // giriş yok -> dokunma

      await WebOturumKaliciligi.girisOncesi(const BeniHatirlaTercihi());
      await WebOturumKaliciligi.yasBelirlendi(yasAltiMi: false);
      final adet = uygulananlar.length;
      await WebOturumKaliciligi.yasBelirlendi(yasAltiMi: false);
      expect(uygulananlar.length, adet);
    });

    test('bekleme süresi geçtiyse yaş kontrolü yok sayılır', () async {
      await WebOturumKaliciligi.girisOncesi(const BeniHatirlaTercihi());
      saat = saat.add(const Duration(minutes: 11));
      await WebOturumKaliciligi.yasBelirlendi(yasAltiMi: false);
      expect(uygulananlar, [false]);
      expect(WebOturumKaliciligi.kalici.value, isFalse);
    });

    test('çıkış her şeyi temizler: SESSION, bekleyen kontrol silinir', () async {
      final t = const BeniHatirlaTercihi().kutuDegisti(true);
      await WebOturumKaliciligi.girisOncesi(t);
      expect(WebOturumKaliciligi.kalici.value, isTrue);
      await WebOturumKaliciligi.oturumKapandi();
      expect(WebOturumKaliciligi.kalici.value, isFalse);
      expect(uygulananlar.last, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(WebOturumKaliciligi.prefsKalici), isFalse);
      expect(prefs.containsKey(WebOturumKaliciligi.prefsYasBekliyor), isFalse);
    });

    test('açılışta son nihai kalıcılık geri yüklenir', () async {
      SharedPreferences.setMockInitialValues(
        {WebOturumKaliciligi.prefsKalici: true},
      );
      await WebOturumKaliciligi.baslangic();
      expect(uygulananlar, [true]);
      expect(WebOturumKaliciligi.kalici.value, isTrue);
    });

    test('kayıt yoksa açılışta SESSION', () async {
      await WebOturumKaliciligi.baslangic();
      expect(uygulananlar, [false]);
    });

    test('uygulama hatası verirse kalıcı sayılmaz', () async {
      WebOturumKaliciligi.uygulayiciZorla = (_) async => throw StateError('x');
      final t = const BeniHatirlaTercihi().kutuDegisti(true);
      await WebOturumKaliciligi.girisOncesi(t);
      expect(WebOturumKaliciligi.kalici.value, isFalse);
    });

    test('tercih kaydedilir ve geri okunur', () async {
      final t = const BeniHatirlaTercihi().kutuDegisti(false);
      await WebOturumKaliciligi.tercihYaz(t);
      expect(await WebOturumKaliciligi.tercihOku(), t);
    });

    test('web dışında hiçbir şey yapmaz (Android davranışı değişmez)', () async {
      WebOturumKaliciligi.webZorla = false;
      await WebOturumKaliciligi.baslangic();
      await WebOturumKaliciligi.girisOncesi(const BeniHatirlaTercihi());
      await WebOturumKaliciligi.yasBelirlendi(yasAltiMi: false);
      await WebOturumKaliciligi.oturumKapandi();
      expect(uygulananlar, isEmpty);
    });
  });
}