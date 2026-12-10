// Gönderi paylaşım alt sayfasının Firebase'siz içeriği.
import 'package:flutter/material.dart';
import 'package:myvibel/app_theme.dart';
import 'package:myvibel/widgets/vibe_avatar.dart';
import 'package:myvibel/widgets/vibe_yukleniyor.dart';

/// DM ile iletilebilecek bir kişi.
class GonderiAlici {
  const GonderiAlici({
    required this.uid,
    required this.adSoyad,
    required this.kullaniciAdi,
    this.photoUrl = '',
    this.avatarKey = '',
  });

  final String uid;
  final String adSoyad;
  final String kullaniciAdi;
  final String photoUrl;
  final String avatarKey;

  factory GonderiAlici.haritadan(Map<String, dynamic> ham) {
    return GonderiAlici(
      uid: (ham['uid'] ?? '').toString(),
      adSoyad: (ham['adSoyad'] ?? '').toString(),
      kullaniciAdi: (ham['kullaniciAdi'] ?? '').toString(),
      photoUrl: (ham['photoUrl'] ?? '').toString(),
      avatarKey: (ham['avatarKey'] ?? '').toString(),
    );
  }

  String get gorunenAd => adSoyad.trim().isEmpty ? kullaniciAdi : adSoyad;
}

/// Arama ve yakın sohbet sıralaması. Arayüzden bağımsız.
class GonderiPaylasimSirasi {
  GonderiPaylasimSirasi._();

  static String sade(String metin) {
    return metin
        .trim()
        .toLowerCase()
        .replaceAll('İ', 'i')
        .replaceAll('ı', 'i')
        .replaceAll('\u0307', '')
        .replaceAll('ş', 's')
        .replaceAll('ğ', 'g')
        .replaceAll('ü', 'u')
        .replaceAll('ö', 'o')
        .replaceAll('ç', 'c');
  }

  static bool eslesir(GonderiAlici kisi, String sorgu) {
    final q = sade(sorgu);
    if (q.isEmpty) return true;
    return sade(kisi.adSoyad).contains(q) ||
        sade(kisi.kullaniciAdi).contains(q);
  }

  static List<GonderiAlici> filtrele(List<GonderiAlici> kisiler, String sorgu) {
    return kisiler.where((k) => eslesir(k, sorgu)).toList();
  }

  /// [sonUidler] en yeniden eskiye. Listede olmayanlar ada göre kalır.
  static List<GonderiAlici> yakinlariOneAl(
    List<GonderiAlici> kisiler,
    List<String> sonUidler,
  ) {
    if (sonUidler.isEmpty) return List<GonderiAlici>.from(kisiler);
    final sira = <String, int>{};
    for (var i = 0; i < sonUidler.length; i++) {
      sira.putIfAbsent(sonUidler[i], () => i);
    }
    final kopya = List<GonderiAlici>.from(kisiler);
    kopya.sort((a, b) {
      final ia = sira[a.uid];
      final ib = sira[b.uid];
      if (ia != null && ib != null) return ia.compareTo(ib);
      if (ia != null) return -1;
      if (ib != null) return 1;
      return sade(a.adSoyad).compareTo(sade(b.adSoyad));
    });
    return kopya;
  }
}

/// Instagram tarzı paylaşım sayfası. Seçim ve dış ikon satırı burada.
class GonderiPaylasimSayfasi extends StatefulWidget {
  const GonderiPaylasimSayfasi({
    super.key,
    required this.kisiler,
    required this.disPaylasim,
    this.yukleniyor = false,
    this.hata = false,
    this.onGonder,
    this.onLinkKopyala,
    this.onDiger,
    this.scrollController,
  });

  final List<GonderiAlici> kisiler;
  final bool disPaylasim;
  final bool yukleniyor;
  final bool hata;
  final ValueChanged<List<String>>? onGonder;
  final VoidCallback? onLinkKopyala;
  final VoidCallback? onDiger;
  final ScrollController? scrollController;

  @override
  State<GonderiPaylasimSayfasi> createState() => _GonderiPaylasimSayfasiState();
}

class _GonderiPaylasimSayfasiState extends State<GonderiPaylasimSayfasi> {
  final _arama = TextEditingController();
  final _secili = <String>{};

  @override
  void dispose() {
    _arama.dispose();
    super.dispose();
  }

  void _secimiCevir(String uid) {
    setState(() {
      if (!_secili.add(uid)) _secili.remove(uid);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final vibe = context.vibe;
    final gorunen = GonderiPaylasimSirasi.filtrele(widget.kisiler, _arama.text);
    final seciliSirasi =
        widget.kisiler.map((k) => k.uid).where(_secili.contains).toList();

    return SafeArea(
      top: false,
      child: ListView(
        controller: widget.scrollController,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: vibe.cardBorder,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Gönder',
            style: TextStyle(
              color: theme.colorScheme.onSurface,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('gonderi-paylas-ara'),
            controller: _arama,
            onChanged: (_) => setState(() {}),
            style: TextStyle(color: theme.colorScheme.onSurface),
            decoration:
                vibe.alanDekoru(hint: 'Ara', ikon: Icons.search_rounded),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 112,
            child: _kisiAlani(context, gorunen),
          ),
          if (seciliSirasi.isNotEmpty) ...[
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('gonderi-paylas-gonder'),
              onPressed: widget.onGonder == null
                  ? null
                  : () => widget.onGonder!(seciliSirasi),
              child: Text('Gönder (${seciliSirasi.length})'),
            ),
          ],
          if (widget.disPaylasim) ...[
            const SizedBox(height: 18),
            _DisSatir(
              onLinkKopyala: widget.onLinkKopyala,
              onDiger: widget.onDiger,
            ),
          ],
        ],
      ),
    );
  }

  Widget _kisiAlani(BuildContext context, List<GonderiAlici> gorunen) {
    final vibe = context.vibe;
    final theme = Theme.of(context);
    if (widget.yukleniyor) {
      return Center(child: VibeYukleniyor(renk: theme.colorScheme.primary));
    }
    if (widget.hata) {
      return Center(
        child: Text(
          'Takip edilenler yüklenemedi.',
          textAlign: TextAlign.center,
          style: TextStyle(color: vibe.mutedText),
        ),
      );
    }
    if (widget.kisiler.isEmpty) {
      return Center(
        child: Text(
          'İletmek için önce birini takip et.',
          textAlign: TextAlign.center,
          style: TextStyle(color: vibe.mutedText),
        ),
      );
    }
    if (gorunen.isEmpty) {
      return Center(
        child: Text(
          'Eşleşen kişi yok.',
          textAlign: TextAlign.center,
          style: TextStyle(color: vibe.mutedText),
        ),
      );
    }
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: gorunen.length,
      separatorBuilder: (_, __) => const SizedBox(width: 12),
      itemBuilder: (context, index) {
        final kisi = gorunen[index];
        return _AliciHucre(
          kisi: kisi,
          secili: _secili.contains(kisi.uid),
          onTap: () => _secimiCevir(kisi.uid),
        );
      },
    );
  }
}

class _AliciHucre extends StatelessWidget {
  const _AliciHucre({
    required this.kisi,
    required this.secili,
    required this.onTap,
  });

  final GonderiAlici kisi;
  final bool secili;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final vibe = context.vibe;
    final halka = secili ? VibeAppTheme.accent : Colors.transparent;
    return SizedBox(
      width: 76,
      child: InkWell(
        key: Key('gonderi-paylas-alici-${kisi.uid}'),
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Column(
          children: [
            SizedBox(
              width: 64,
              height: 64,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: halka, width: 2),
                    ),
                    child: vibeAvatar(
                      radius: 28,
                      userId: kisi.uid,
                      photoUrl: kisi.photoUrl,
                      avatarKey: kisi.avatarKey,
                      fallbackText: kisi.kullaniciAdi,
                      emojiSize: 22,
                    ),
                  ),
                  if (secili)
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: VibeAppTheme.accent,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: vibe.sheetBackground,
                            width: 2,
                          ),
                        ),
                        child: const Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: Colors.white,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              kisi.gorunenAd,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: secili
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurface,
                fontSize: 12,
                fontWeight: secili ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DisSatir extends StatelessWidget {
  const _DisSatir({
    this.onLinkKopyala,
    this.onDiger,
  });

  final VoidCallback? onLinkKopyala;
  final VoidCallback? onDiger;

  @override
  Widget build(BuildContext context) {
    return Row(
      key: const Key('gonderi-paylas-dis-satir'),
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _DisIkon(
          etiket: 'Linki kopyala',
          ikon: Icons.link_rounded,
          zemin: const Color(0xFF8E6CFF),
          onTap: onLinkKopyala,
        ),
        const SizedBox(width: 28),
        _DisIkon(
          etiket: 'Diğer',
          ikon: Icons.ios_share_rounded,
          zemin: const Color(0xFF6A4C93),
          onTap: onDiger,
        ),
      ],
    );
  }
}

class _DisIkon extends StatelessWidget {
  const _DisIkon({
    required this.etiket,
    required this.ikon,
    required this.zemin,
    this.onTap,
  });

  final String etiket;
  final IconData ikon;
  final Color zemin;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final yazi = Theme.of(context).colorScheme.onSurface;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: SizedBox(
        width: 96,
        child: Column(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(color: zemin, shape: BoxShape.circle),
              child: Icon(ikon, color: Colors.white, size: 26),
            ),
            const SizedBox(height: 6),
            Text(
              etiket,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: yazi,
                fontSize: 11,
                height: 1.2,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
