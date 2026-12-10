// "Beni hatırla" onay kutusu (yalnızca web giriş ekranı).
import 'package:flutter/material.dart';
import 'package:myvibel/app_theme.dart';

class BeniHatirlaKutusu extends StatelessWidget {
  const BeniHatirlaKutusu({
    super.key,
    required this.deger,
    required this.onChanged,
  });

  final bool deger;

  /// Kullanıcı kutuyu kendisi değiştirdiğinde çağrılır.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final vibe = context.vibe;
    return Semantics(
      label: 'Beni hatırla',
      checked: deger,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onChanged == null ? null : () => onChanged!(!deger),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: Checkbox(
                  key: const ValueKey('beni_hatirla_kutusu'),
                  value: deger,
                  onChanged:
                      onChanged == null ? null : (v) => onChanged!(v ?? false),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Beni hatırla',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: vibe.mutedText, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}