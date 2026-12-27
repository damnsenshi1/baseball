import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/localization/app_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/session/user_scope.dart';
import 'core/system_bars.dart';
import 'router/app_router.dart';
import 'providers/app_settings_provider.dart';
import 'core/qa/qa_diagnostics.dart';
import 'core/app_update/app_update_service.dart';
import 'core/notifications/notification_runtime_bridge.dart';
import 'core/push/fcm_push_service.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final previousFlutterError=FlutterError.onError;
  FlutterError.onError=(details){QaDiagnostics.recordFlutterError(details);previousFlutterError?.call(details);};
  PlatformDispatcher.instance.onError=(error,stack){QaDiagnostics.record(error,kind:'platform');return false;};
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  if (!kIsWeb) {
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  }
  await Supabase.initialize(
    url: 'https://kzebtlzmpeqglnuevhbe.supabase.co',
    publishableKey: 'sb_publishable_YzMKSgt3w897W_gVh41qxQ_CbnoNtCO',
  );
  runApp(const ProviderScope(child: BaseballApp()));
}

class BaseballApp extends ConsumerWidget {
  const BaseballApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Hesap değişiminde kullanıcıya özel tüm state'i sıfırlayan koruma.
    ref.watch(userScopeGuardProvider);
    final router = ref.watch(routerProvider);
    final settings = ref.watch(appSettingsProvider);
    final seed = settings.seedColor;
    const sportNavy = Color(0xFF06070B);
    const sportSurface = Color(0xFF0D1119);
    const sportSurface2 = Color(0xFF141A25);
    const sportAccent = Color(0xFF8B7CFF);

    final lightScheme = ColorScheme.fromSeed(seedColor: seed).copyWith(
      primary: sportAccent,
      surface: const Color(0xFFF7F9FC),
    );
    final darkScheme = ColorScheme.fromSeed(
      seedColor: seed, brightness: Brightness.dark,
    ).copyWith(
      primary: const Color(0xFFA596FF),
      secondary: const Color(0xFF22D3EE),
      tertiary: const Color(0xFF2DD4BF),
      surface: sportNavy,
      surfaceContainer: sportSurface,
      surfaceContainerHigh: sportSurface2,
      surfaceContainerHighest: const Color(0xFF1B2230),
      outlineVariant: const Color(0xFF2A3342),
    );
    final light = ThemeData(
      useMaterial3: true, colorScheme: lightScheme,
      scaffoldBackgroundColor: const Color(0xFFF4F7FB),
      visualDensity: VisualDensity.standard,
      navigationBarTheme: const NavigationBarThemeData(height: 68, elevation: 0),
      appBarTheme: const AppBarTheme(centerTitle: false, elevation: 0, scrolledUnderElevation: 0, surfaceTintColor: Colors.transparent, titleTextStyle: TextStyle(color: Color(0xFF111827), fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: -.35)),
      bottomSheetTheme: const BottomSheetThemeData(showDragHandle: true, elevation: 0, surfaceTintColor: Colors.transparent),
      dialogTheme: DialogThemeData(elevation: 0, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(44,44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)))),
      listTileTheme: const ListTileThemeData(contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 3)),
      cardTheme: CardThemeData(elevation: 0, margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
      inputDecorationTheme: InputDecorationTheme(filled: true,
        fillColor: const Color(0xFFE9EEF5),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none)),
      dividerTheme: const DividerThemeData(space: 1),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(0,50),padding: const EdgeInsets.symmetric(horizontal:18,vertical:13),textStyle: const TextStyle(fontWeight:FontWeight.w800),shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)))),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: const Size(0,48),shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)))),
      chipTheme: ChipThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
    );
    final dark = ThemeData(
      useMaterial3: true, brightness: Brightness.dark, colorScheme: darkScheme,
      scaffoldBackgroundColor: settings.amoled ? Colors.black : Color.alphaBlend(seed.withValues(alpha:.075), sportNavy),
      visualDensity: VisualDensity.standard,
      navigationBarTheme: const NavigationBarThemeData(height: 68, backgroundColor: sportSurface, elevation: 0, indicatorColor: Color(0xFF29234D)),
      navigationRailTheme: const NavigationRailThemeData(backgroundColor: sportSurface, indicatorColor: Color(0xFF7768E8)),
      appBarTheme: const AppBarTheme(backgroundColor: Colors.transparent, surfaceTintColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0, centerTitle: false, titleTextStyle: TextStyle(color: Colors.white,fontSize:20,fontWeight:FontWeight.w900,letterSpacing:-.35)),
      bottomSheetTheme: const BottomSheetThemeData(backgroundColor: sportSurface, modalBackgroundColor: sportSurface, showDragHandle: true, elevation: 0, surfaceTintColor: Colors.transparent),
      dialogTheme: DialogThemeData(backgroundColor: sportSurface, elevation: 0, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26), side: const BorderSide(color: Color(0x242DD4BF)))),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(44,44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)))),
      listTileTheme: const ListTileThemeData(contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 3), iconColor: Color(0xFFD9D6E8)),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: Color(0xFFA596FF), linearTrackColor: Color(0xFF1A202C), circularTrackColor: Color(0xFF1A202C)),
      cardTheme: CardThemeData(elevation: 0, color: sportSurface, margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: Color(0x1622D3EE)))),
      inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: sportSurface2,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none)),
      dividerTheme: const DividerThemeData(color: Color(0xFF242C38), space: 1),
      popupMenuTheme: PopupMenuThemeData(color: sportSurface2, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(0,50),padding: const EdgeInsets.symmetric(horizontal:18,vertical:13),textStyle: const TextStyle(fontWeight:FontWeight.w800),shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)))),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: const Size(0,50),padding: const EdgeInsets.symmetric(horizontal:18,vertical:13),textStyle: const TextStyle(fontWeight:FontWeight.w800),side: const BorderSide(color: Color(0xFF354052)),shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)))),
      chipTheme: ChipThemeData(backgroundColor: sportSurface2,side: const BorderSide(color: Color(0xFF263141)),shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
      snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating,backgroundColor: sportSurface2,shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
    );
    return MaterialApp.router(
      title: 'BASEBALL',
      debugShowCheckedModeBanner: false,
      theme: light,
      darkTheme: dark,
      themeMode: settings.themeMode,
      // Chrome'da tüm tema ağacını animasyonla boyamak ciddi jank üretebiliyor.
      // Tema geçişini webde anlık, native'de kısa tutuyoruz.
      themeAnimationDuration: kIsWeb ? Duration.zero : const Duration(milliseconds: 120),
      themeAnimationCurve: Curves.easeOut,
      locale: Locale(settings.languageCode),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: router,
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: systemBars(Theme.of(context).brightness),
        child: FcmPushBridge(
        child: NotificationRuntimeBridge(
          child: AppUpdateGate(
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(settings.textScale),
              ),
              child: child ?? const SizedBox.shrink(),
            ),
          ),
        ),
      )),
    );
  }
}
