import 'package:flutter/material.dart';

import '../design/bb.dart';

/// Geniş ekranda içerik ortalanır; telefon düzeni gerilip bozulmaz.
class Breakpoints {
  Breakpoints._();
  static const double tablet = 700;
  static const double desktop = 1100;
  static bool isMobile(BuildContext c) => MediaQuery.sizeOf(c).width < tablet;
  static bool isTablet(BuildContext c) => !isMobile(c) && !isDesktop(c);
  static bool isDesktop(BuildContext c) => MediaQuery.sizeOf(c).width >= desktop;
  static int gridColumns(BuildContext c) => isDesktop(c) ? 3 : isTablet(c) ? 2 : 1;
}

/// Alt menü: Ana sayfa, Canlı, +, Video, Profil.
class AppBottomBar extends StatelessWidget {
  const AppBottomBar({super.key, required this.index, required this.onTap, required this.onCreate, this.dark = false});
  final int index;
  final ValueChanged<int> onTap;
  final VoidCallback onCreate;

  /// Video sekmesinde koyu.
  final bool dark;

  static const _items = [
    (Icons.home_outlined, Icons.home_rounded, 'Ana sayfa'),
    (Icons.sensors_rounded, Icons.sensors_rounded, 'Canlı'),
    (Icons.smart_display_outlined, Icons.smart_display_rounded, 'Video'),
    (Icons.person_outline_rounded, Icons.person_rounded, 'Profil'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final bg = dark ? Palet.nightDeep : c.surface;
    final on = dark ? Palet.cream : c.primary, off = dark ? Palet.nightMuted : c.onSurfaceVariant;
    Widget item(int i) {
      final (icon, active, label) = _items[i];
      final sel = i == index;
      return Expanded(
        child: Semantics(
          selected: sel,
          button: true,
          label: label,
          excludeSemantics: true,
          child: InkResponse(
            onTap: () => onTap(i),
            radius: 44,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(sel ? active : icon, size: 27, color: sel ? on : off),
              const SizedBox(height: 3),
              FittedBox(child: Text(label, style: TextStyle(fontSize: 13, fontWeight: sel ? FontWeight.w700 : FontWeight.w600, color: sel ? on : off))),
            ]),
          ),
        ),
      );
    }

    return Material(
      color: bg,
      child: Container(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: dark ? Palet.nightDeep : c.outlineVariant))),
        child: SafeArea(
          top: false,
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.2,
            child: SizedBox(
              height: 64,
              child: Row(children: [
                item(0),
                item(1),
                Expanded(
                  child: Center(
                    child: Semantics(
                      button: true,
                      label: 'Paylaş',
                      child: Material(
                        color: dark ? Palet.cream : c.primary,
                        borderRadius: BorderRadius.circular(15),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(onTap: onCreate, child: SizedBox(width: 52, height: 48, child: Icon(Icons.add_rounded, size: 30, color: dark ? Palet.navy : c.onPrimary))),
                      ),
                    ),
                  ),
                ),
                item(2),
                item(3),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
