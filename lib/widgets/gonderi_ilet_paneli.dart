// Gönderiyi DM ve diğer uygulamalarla paylaşan alt sayfa.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:myvibel/app_theme.dart';
import 'package:myvibel/error_messages.dart';
import 'package:myvibel/gonderi_linki.dart';
import 'package:myvibel/sosyal/mesaj_servis.dart';
import 'package:myvibel/sosyal_servis.dart';
import 'package:myvibel/vibe_snackbar.dart';
import 'package:myvibel/widgets/gonderi_paylasim_sayfasi.dart';
import 'package:share_plus/share_plus.dart';

// Alt sayfa olarak gönderi paylaşım panelini açar.
Future<void> gonderiIletPaneliniGoster({
  required BuildContext context,
  required String postId,
  required String postMetin,
  required String postKullaniciAdi,
  bool ownerHesapGizli = false,
  bool cocukHesabi = false,
}) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return;
  final sayfaContext = context;

  final disPaylasim = GonderiLinki.disPaylasimGoster(
    ownerHesapGizli: ownerHesapGizli,
    cocukHesabi: cocukHesabi,
  );

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final bosluk = MediaQuery.viewInsetsOf(ctx).bottom;
      return Padding(
        padding: EdgeInsets.only(bottom: bosluk),
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.58,
          minChildSize: 0.38,
          maxChildSize: 0.85,
          builder: (sheetContext, scroll) {
            final vibe = sheetContext.vibe;
            return Material(
              color: vibe.sheetBackground,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              clipBehavior: Clip.antiAlias,
              child: ScaffoldMessenger(
                child: Scaffold(
                  backgroundColor: vibe.sheetBackground,
                  body: _GonderiIletPaneli(
                    ustContext: sayfaContext,
                    postId: postId,
                    postMetin: postMetin,
                    postKullaniciAdi: postKullaniciAdi,
                    disPaylasim: disPaylasim,
                    scrollController: scroll,
                  ),
                ),
              ),
            );
          },
        ),
      );
    },
  );
}

class _GonderiIletPaneli extends StatefulWidget {
  const _GonderiIletPaneli({
    required this.ustContext,
    required this.postId,
    required this.postMetin,
    required this.postKullaniciAdi,
    required this.disPaylasim,
    required this.scrollController,
  });

  final BuildContext ustContext;
  final String postId;
  final String postMetin;
  final String postKullaniciAdi;
  final bool disPaylasim;
  final ScrollController scrollController;

  @override
  State<_GonderiIletPaneli> createState() => _GonderiIletPaneliState();
}

class _GonderiIletPaneliState extends State<_GonderiIletPaneli> {
  List<GonderiAlici> _kisiler = const [];
  var _yukleniyor = true;
  var _hata = false;

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  Future<void> _yukle() async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) {
      if (mounted) setState(() => _yukleniyor = false);
      return;
    }
    try {
      final profiller = await SosyalServis.takipEdilenProfilleriGetir(uid);
      var siralar = const <String>[];
      try {
        final snap = await MesajServis.sonSohbetleriGetir(uid);
        siralar = _digerUidler(snap, uid);
      } catch (e) {
        debugPrint('Son sohbetler okunamadı: $e');
      }
      if (!mounted) return;
      setState(() {
        _kisiler = GonderiPaylasimSirasi.yakinlariOneAl(
          profiller.map(GonderiAlici.haritadan).toList(),
          siralar,
        );
        _yukleniyor = false;
      });
    } catch (e) {
      debugPrint('Takip edilenler yüklenemedi: $e');
      if (!mounted) return;
      setState(() {
        _yukleniyor = false;
        _hata = true;
      });
    }
  }

  List<String> _digerUidler(
    QuerySnapshot<Map<String, dynamic>> snap,
    String benim,
  ) {
    final sonuc = <String>[];
    for (final doc in snap.docs) {
      final ham = doc.data()['participants'];
      if (ham is! List) continue;
      for (final parca in ham) {
        final id = parca.toString();
        if (id.isEmpty || id == benim || sonuc.contains(id)) continue;
        sonuc.add(id);
      }
    }
    return sonuc;
  }

  Future<void> _ilet(List<String> hedefler) async {
    if (hedefler.isEmpty) return;
    final ust = widget.ustContext;
    Navigator.pop(context);
    vibeSnackbarGoster(ust, 'Gönderi iletildi.', tip: VibeMesajTipi.basari);
    try {
      await Future.wait(
        hedefler.map(
          (uid) => SosyalServis.gonderiIlet(
            postId: widget.postId,
            hedefUid: uid,
            postMetin: widget.postMetin,
            postKullaniciAdi: widget.postKullaniciAdi,
          ),
        ),
      );
    } catch (e) {
      if (!ust.mounted) return;
      ScaffoldMessenger.of(ust).hideCurrentSnackBar();
      vibeSnackbarGoster(
        ust,
        internetAwareErrorMessage(
          error: e,
          fallback: 'Gönderi iletilemedi.',
        ),
      );
    }
  }

  Future<void> _yerelPaylas() async {
    final metin = GonderiLinki.paylasMetni(widget.postId);
    try {
      await Share.share(metin, subject: 'MyVibel');
    } catch (e) {
      debugPrint('Yerel paylaşım açılamadı: $e');
      await _linkiPanoya();
    }
  }

  Future<void> _linkiPanoya() async {
    final link = GonderiLinki.webLinki(widget.postId);
    try {
      await Clipboard.setData(ClipboardData(text: link));
    } catch (e) {
      debugPrint('Link kopyalanamadı: $e');
      return;
    }
    if (!mounted) return;
    vibeSnackbarGoster(
      context,
      'Link kopyalandı.',
      tip: VibeMesajTipi.bilgi,
    );
  }

  @override
  Widget build(BuildContext context) {
    return GonderiPaylasimSayfasi(
      kisiler: _kisiler,
      disPaylasim: widget.disPaylasim,
      yukleniyor: _yukleniyor,
      hata: _hata,
      scrollController: widget.scrollController,
      onGonder: _ilet,
      onLinkKopyala: _linkiPanoya,
      onDiger: _yerelPaylas,
    );
  }
}
