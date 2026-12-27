import 'package:flutter/material.dart';

/// BASEBALL tasarım sistemi sabitleri (Modül 1).
class AppTokens {
  AppTokens._();

  // Spacing
  static const double s4 = 4, s8 = 8, s12 = 12, s16 = 16, s20 = 20, s24 = 24;

  // Border radius standardı
  static const double radiusSm = 12;
  static const double radiusMd = 18;
  static const double radiusLg = 24;
  static const double radiusXl = 32;

  static BorderRadius get brSm => BorderRadius.circular(radiusSm);
  static BorderRadius get brMd => BorderRadius.circular(radiusMd);
  static BorderRadius get brLg => BorderRadius.circular(radiusLg);
  static BorderRadius get brXl => BorderRadius.circular(radiusXl);

  // Shadow sistemi
  // Feed/list performansı: dark modda yüzlerce blur shadow üretme.
  static List<BoxShadow> shadowSoft(BuildContext context) {
    if (Theme.of(context).brightness == Brightness.dark) return const [];
    return [BoxShadow(color: Colors.black.withValues(alpha: .055), blurRadius: 8, offset: const Offset(0, 3))];
  }

  static List<BoxShadow> shadowGlow(Color color) => [
        BoxShadow(
          color: color.withValues(alpha: 0.35),
          blurRadius: 24,
          spreadRadius: 1,
        ),
      ];

  // Gradient sistemleri
  static LinearGradient primaryGradient(ColorScheme scheme) => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [scheme.primary, scheme.tertiary],
      );

  static LinearGradient surfaceGradient(ColorScheme scheme) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          scheme.surfaceContainerHigh,
          scheme.surfaceContainerLow,
        ],
      );

  // Animasyon süreleri
  static const Duration animFast = Duration(milliseconds: 150);
  static const Duration animNormal = Duration(milliseconds: 280);
  static const Duration animSlow = Duration(milliseconds: 450);
}
