import 'package:flutter/material.dart';

/// Ekran genişliği kırılımları (Modül 3 — Adaptive UI).
class Breakpoints {
  Breakpoints._();
  static const double tablet = 700;
  static const double desktop = 1100;

  static bool isMobile(BuildContext c) =>
      MediaQuery.sizeOf(c).width < tablet;
  static bool isTablet(BuildContext c) {
    final w = MediaQuery.sizeOf(c).width;
    return w >= tablet && w < desktop;
  }

  static bool isDesktop(BuildContext c) =>
      MediaQuery.sizeOf(c).width >= desktop;

  /// Adaptive grid için sütun sayısı.
  static int gridColumns(BuildContext c) {
    final w = MediaQuery.sizeOf(c).width;
    if (w >= desktop) return 3;
    if (w >= tablet) return 2;
    return 1;
  }
}

class AdaptiveDestination {
  const AdaptiveDestination({
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// Platforma/ekrana uyum sağlayan iskelet:
/// - Mobil: alt navigasyon (Material 3 / iOS'ta safe area korunur)
/// - Tablet: NavigationRail
/// - Web/Desktop: genişletilmiş sidebar + çok sütunlu içerik alanı
class AdaptiveScaffold extends StatelessWidget {
  const AdaptiveScaffold({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.body,
    this.appBar,
    this.floatingActionButton,
  });

  final List<AdaptiveDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final Widget body;
  final PreferredSizeWidget? appBar;
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context) {
    if (Breakpoints.isMobile(context)) {
      return Scaffold(
        appBar: appBar,
        body: SafeArea(child: body),
        floatingActionButton: floatingActionButton,
        bottomNavigationBar: NavigationBarTheme(
          data: NavigationBarThemeData(
            height: 70,
            labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
              fontSize: destinations.length >= 6 ? 10.5 : 12,
              fontWeight: states.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w600,
            )),
            iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
              size: destinations.length >= 6 ? 23 : 25,
            )),
          ),
          child: NavigationBar(
            selectedIndex: selectedIndex,
            onDestinationSelected: onDestinationSelected,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            destinations: [
              for (final d in destinations)
                NavigationDestination(
                  icon: Icon(d.icon),
                  selectedIcon: Icon(d.selectedIcon),
                  label: d.label,
                ),
            ],
          ),
        ),
      );
    }

    final extended = Breakpoints.isDesktop(context);
    return Scaffold(
      appBar: appBar,
      floatingActionButton: floatingActionButton,
      body: SafeArea(
        child: Row(
          children: [
            NavigationRail(
              extended: extended,
              leading: Padding(padding: const EdgeInsets.fromLTRB(8,10,8,18), child: Container(width: extended?188:48,height:52,decoration:BoxDecoration(gradient:LinearGradient(colors:[Theme.of(context).colorScheme.primary,Theme.of(context).colorScheme.tertiary]),borderRadius:BorderRadius.circular(16)),child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[const Icon(Icons.sports_baseball_rounded,color:Colors.white),if(extended)...[const SizedBox(width:10),const Text('BASEBALL',style:TextStyle(color:Colors.white,fontWeight:FontWeight.w900,letterSpacing:.8))]]))),
              minExtendedWidth: 220,
              selectedIndex: selectedIndex,
              onDestinationSelected: onDestinationSelected,
              labelType: extended
                  ? NavigationRailLabelType.none
                  : NavigationRailLabelType.all,
              destinations: [
                for (final d in destinations)
                  NavigationRailDestination(
                    icon: Icon(d.icon),
                    selectedIcon: Icon(d.selectedIcon),
                    label: Text(d.label),
                  ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1200),
                  child: DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Theme.of(context).colorScheme.surface,Theme.of(context).colorScheme.surfaceContainerLowest])),child:body),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
