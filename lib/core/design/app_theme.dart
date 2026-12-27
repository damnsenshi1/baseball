import 'package:flutter/material.dart';

import '../system_bars.dart';

/// Renkler BASEBALL logosundan gelir: lacivert yazı, krem deri, kırmızı dikiş.
class Palet {
  Palet._();
  static const navy = Color(0xFF00264C);
  static const cream = Color(0xFFFDECCD);
  static const ink = Color(0xFF0A1F38);
  static const muted = Color(0xFF52657A);
  static const line = Color(0xFFE1E7ED);
  static const mist = Color(0xFFF3F6F9);
  static const outline = Color(0xFFAEBBC8);
  static const red = Color(0xFFB3261E);
  static const live = Color(0xFFFF6A55);
  static const night = Color(0xFF071B31);
  static const nightDeep = Color(0xFF04121F);
  static const nightCard = Color(0xFF0E2743);
  static const nightLine = Color(0xFF234160);
  static const nightText = Color(0xFFF6F1E7);
  static const nightMuted = Color(0xFFB4C2D1);
}

/// Başlıklar ve skorlar için dar Barlow.
TextStyle display(double size, {Color? color, double height = 1.12}) => TextStyle(
      fontFamily: 'BarlowCondensed',
      fontSize: size,
      fontWeight: FontWeight.w700,
      height: height,
      color: color,
    );

const _light = ColorScheme(
  brightness: Brightness.light,
  primary: Palet.navy,
  onPrimary: Palet.cream,
  primaryContainer: Color(0xFFDCE6F0),
  onPrimaryContainer: Palet.navy,
  secondary: Palet.navy,
  onSecondary: Palet.cream,
  secondaryContainer: Color(0xFFDCE6F0),
  onSecondaryContainer: Palet.navy,
  tertiary: Palet.red,
  onTertiary: Colors.white,
  tertiaryContainer: Palet.cream,
  onTertiaryContainer: Palet.navy,
  error: Palet.red,
  onError: Colors.white,
  errorContainer: Color(0xFFFBE4E1),
  onErrorContainer: Color(0xFF7A1610),
  surface: Colors.white,
  onSurface: Palet.ink,
  onSurfaceVariant: Palet.muted,
  surfaceContainerLowest: Colors.white,
  surfaceContainerLow: Palet.mist,
  surfaceContainer: Palet.mist,
  surfaceContainerHigh: Color(0xFFECF1F5),
  surfaceContainerHighest: Color(0xFFE4EAF0),
  outline: Palet.outline,
  outlineVariant: Palet.line,
  shadow: Colors.black,
  scrim: Colors.black,
  inverseSurface: Palet.navy,
  onInverseSurface: Colors.white,
  inversePrimary: Palet.cream,
  surfaceTint: Colors.transparent,
);

const _dark = ColorScheme(
  brightness: Brightness.dark,
  primary: Palet.cream,
  onPrimary: Palet.navy,
  primaryContainer: Color(0xFF1C3D61),
  onPrimaryContainer: Palet.nightText,
  secondary: Palet.cream,
  onSecondary: Palet.navy,
  secondaryContainer: Color(0xFF1C3D61),
  onSecondaryContainer: Palet.nightText,
  tertiary: Color(0xFFFF7D6A),
  onTertiary: Palet.nightDeep,
  tertiaryContainer: Color(0xFF1C3D61),
  onTertiaryContainer: Palet.cream,
  error: Color(0xFFFF8A7A),
  onError: Palet.nightDeep,
  errorContainer: Color(0xFF5A1C17),
  onErrorContainer: Color(0xFFFFDAD5),
  surface: Palet.night,
  onSurface: Palet.nightText,
  onSurfaceVariant: Palet.nightMuted,
  surfaceContainerLowest: Palet.nightDeep,
  surfaceContainerLow: Palet.nightCard,
  surfaceContainer: Palet.nightCard,
  surfaceContainerHigh: Color(0xFF163251),
  surfaceContainerHighest: Color(0xFF1C3D61),
  outline: Color(0xFF6E86A0),
  outlineVariant: Palet.nightLine,
  shadow: Colors.black,
  scrim: Colors.black,
  inverseSurface: Palet.cream,
  onInverseSurface: Palet.navy,
  inversePrimary: Palet.navy,
  surfaceTint: Colors.transparent,
);

ThemeData appTheme(Brightness brightness, {bool black = false}) {
  final dark = brightness == Brightness.dark;
  var c = dark ? _dark : _light;
  if (dark && black) c = c.copyWith(surface: Colors.black, surfaceContainerLowest: Colors.black);

  final base = ThemeData(useMaterial3: true, colorScheme: c, fontFamily: 'Barlow');
  final t = base.textTheme.apply(bodyColor: c.onSurface, displayColor: c.onSurface);
  TextStyle b(double size, FontWeight w, [Color? color]) =>
      TextStyle(fontFamily: 'Barlow', fontSize: size, fontWeight: w, color: color ?? c.onSurface, letterSpacing: 0, height: 1.35);
  final button = b(16, FontWeight.w700).copyWith(height: 1.2);
  OutlineInputBorder field(Color color, double w) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: color, width: w));

  return base.copyWith(
    scaffoldBackgroundColor: c.surface,
    canvasColor: c.surface,
    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    splashFactory: InkSparkle.splashFactory,
    textTheme: t.copyWith(
      headlineLarge: display(34, color: c.onSurface),
      headlineMedium: display(30, color: c.onSurface),
      headlineSmall: display(26, color: c.onSurface),
      titleLarge: display(24, color: c.onSurface),
      titleMedium: b(17, FontWeight.w700),
      titleSmall: b(15, FontWeight.w700),
      bodyLarge: b(16, FontWeight.w400),
      bodyMedium: b(15, FontWeight.w400),
      bodySmall: b(13.5, FontWeight.w400, c.onSurfaceVariant),
      labelLarge: b(15, FontWeight.w600),
      labelMedium: b(14, FontWeight.w600),
      labelSmall: b(13, FontWeight.w500, c.onSurfaceVariant),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: c.surface,
      foregroundColor: c.onSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: 4,
      titleTextStyle: display(26, color: c.onSurface),
      systemOverlayStyle: systemBars(brightness),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface,
      modalBackgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      showDragHandle: true,
      dragHandleColor: c.outline,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      titleTextStyle: display(24, color: c.onSurface),
      contentTextStyle: b(16, FontWeight.w400),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        textStyle: button,
        shape: const StadiumBorder(),
        elevation: 0,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        minimumSize: const Size(0, 50),
        backgroundColor: c.primary,
        foregroundColor: c.onPrimary,
        textStyle: button,
        shape: const StadiumBorder(),
        elevation: 0,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        foregroundColor: c.onSurface,
        textStyle: button.copyWith(fontWeight: FontWeight.w600),
        side: BorderSide(color: c.outline, width: 1.5),
        shape: const StadiumBorder(),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(44, 44),
        foregroundColor: c.primary,
        textStyle: button.copyWith(fontSize: 15),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(44, 44))),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? c.surfaceContainerLow : Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      hintStyle: b(16, FontWeight.w400, c.onSurfaceVariant),
      labelStyle: b(16, FontWeight.w500, c.onSurfaceVariant),
      floatingLabelStyle: b(15, FontWeight.w600, c.primary),
      errorStyle: b(14, FontWeight.w500, c.error),
      helperStyle: b(14, FontWeight.w400, c.onSurfaceVariant),
      helperMaxLines: 3,
      errorMaxLines: 3,
      border: field(c.outline, 1.5),
      enabledBorder: field(c.outline, 1.5),
      focusedBorder: field(c.primary, 2),
      errorBorder: field(c.error, 1.5),
      focusedErrorBorder: field(c.error, 2),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: c.surface,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.outlineVariant)),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      minVerticalPadding: 10,
      horizontalTitleGap: 14,
      iconColor: c.onSurface,
      titleTextStyle: b(16, FontWeight.w600),
      subtitleTextStyle: b(14, FontWeight.w400, c.onSurfaceVariant),
    ),
    dividerTheme: DividerThemeData(color: c.outlineVariant, space: 1, thickness: 1),
    chipTheme: ChipThemeData(
      backgroundColor: c.surface,
      selectedColor: c.primary,
      disabledColor: c.surfaceContainerLow,
      labelStyle: b(15, FontWeight.w600).copyWith(color: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? c.onPrimary : c.onSurface)),
      iconTheme: IconThemeData(size: 18, color: c.onSurfaceVariant),
      secondaryLabelStyle: b(15, FontWeight.w700, c.onPrimary),
      checkmarkColor: c.onPrimary,
      showCheckmark: false,
      side: BorderSide(color: c.outlineVariant, width: 1.5),
      shape: const StadiumBorder(),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        textStyle: WidgetStatePropertyAll(b(15, FontWeight.w600)),
        minimumSize: const WidgetStatePropertyAll(Size(0, 46)),
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.primary : c.surface),
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.onPrimary : c.onSurface),
        side: WidgetStatePropertyAll(BorderSide(color: c.outlineVariant, width: 1.5)),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: c.primary,
      unselectedLabelColor: c.onSurfaceVariant,
      labelStyle: b(16, FontWeight.w700),
      unselectedLabelStyle: b(16, FontWeight.w600),
      indicatorColor: c.primary,
      indicatorSize: TabBarIndicatorSize.label,
      dividerColor: c.outlineVariant,
      tabAlignment: TabAlignment.start,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.onPrimary : c.onSurfaceVariant),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.primary : c.surfaceContainerHighest),
      trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.primary : c.outline),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.primary : Colors.transparent),
      checkColor: WidgetStatePropertyAll(c.onPrimary),
      side: BorderSide(color: c.outline, width: 2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.primary, linearTrackColor: c.outlineVariant),
    popupMenuTheme: PopupMenuThemeData(
      color: c.surface,
      surfaceTintColor: Colors.transparent,
      textStyle: b(16, FontWeight.w500),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.outlineVariant)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.inverseSurface,
      contentTextStyle: b(15, FontWeight.w500, c.onInverseSurface),
      actionTextColor: c.inversePrimary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    badgeTheme: BadgeThemeData(backgroundColor: c.tertiary, textColor: c.onTertiary, textStyle: b(12, FontWeight.w700)),
    expansionTileTheme: ExpansionTileThemeData(
      shape: const Border(),
      collapsedShape: const Border(),
      iconColor: c.onSurface,
      collapsedIconColor: c.onSurfaceVariant,
      textColor: c.onSurface,
      collapsedTextColor: c.onSurface,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.primary,
      foregroundColor: c.onPrimary,
      elevation: 0,
      highlightElevation: 0,
      extendedTextStyle: button,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
  );
}
