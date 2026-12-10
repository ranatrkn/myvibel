import 'package:flutter_test/flutter_test.dart';
import 'package:myvibel/widgets/vibel_anlatici_paneli.dart';

void main() {
  test('demo adımları virgülle ayrılır, boşluk ve boş parça atılır', () {
    expect(
      VibelAnlaticiPaneli.katmanDemoAdimlari('6,11,21,k'),
      ['6', '11', '21', 'k'],
    );
    expect(VibelAnlaticiPaneli.katmanDemoAdimlari(' 6 , K ,,'), ['6', 'k']);
    expect(VibelAnlaticiPaneli.katmanDemoAdimlari(''), isEmpty);
    expect(VibelAnlaticiPaneli.katmanDemoAdimlari('6'), ['6']);
  });
}