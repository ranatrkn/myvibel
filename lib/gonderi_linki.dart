/// Gönderinin herkese açık web adresi. Uygulamada ayrı bir rota yok;
/// kabuk `https://myvibel.com/app/` altında, bağlantı hash ile taşınır.
class GonderiLinki {
  GonderiLinki._();

  static const webKok = 'https://myvibel.com/app/#/post/';

  static final RegExp _idDeseni = RegExp(r'^[A-Za-z0-9_-]{1,128}$');

  static String webLinki(String postId) => '$webKok$postId';

  static String paylasMetni(String postId) =>
      "MyVibel'da bu gönderiye bak: ${webLinki(postId)}";

  /// Gizli hesap gönderisi veya 15–17 yaş bakan hesapta dış paylaşım yok.
  static bool disPaylasimGoster({
    required bool ownerHesapGizli,
    required bool cocukHesabi,
  }) {
    return !ownerHesapGizli && !cocukHesabi;
  }

  /// `#/post/<id>`, `#post/<id>` veya yolun sonundaki `/post/<id>`.
  static String? idCoz(Uri uri) {
    final id = _parcadan(uri.fragment) ?? _parcadan(uri.path);
    if (id == null || !_idDeseni.hasMatch(id)) return null;
    return id;
  }

  static String? _parcadan(String ham) {
    var temiz = ham.trim();
    if (temiz.startsWith('#')) temiz = temiz.substring(1);
    if (temiz.startsWith('/')) temiz = temiz.substring(1);
    final soru = temiz.indexOf('?');
    if (soru >= 0) temiz = temiz.substring(0, soru);
    final parca = temiz.split('/').where((p) => p.isNotEmpty).toList();
    final yer = parca.lastIndexOf('post');
    if (yer < 0 || yer + 1 >= parca.length) return null;
    return parca[yer + 1];
  }
}

/// Açılışta okunan gönderi kimliği. Girişten sonra bir kez tüketilir.
class GonderiLinkKuyrugu {
  GonderiLinkKuyrugu._();

  static String? _id;
  static bool _yakalandi = false;

  static void yakala(Uri uri) {
    _yakalandi = true;
    _id = GonderiLinki.idCoz(uri);
  }

  static String? al() {
    if (!_yakalandi) yakala(Uri.base);
    final id = _id;
    _id = null;
    return (id == null || id.isEmpty) ? null : id;
  }
}
