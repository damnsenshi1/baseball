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
import 'core/design/app_theme.dart';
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
    final light = appTheme(Brightness.light);
    final dark = appTheme(Brightness.dark, black: settings.amoled);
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
      locale: const Locale('tr'),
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
                // Telefonun yazı boyutu da sayılır; taşma olmasın diye üst sınır var.
                textScaler: TextScaler.linear((settings.textScale * MediaQuery.textScalerOf(context).scale(16) / 16).clamp(.85, 1.4)),
              ),
              child: child ?? const SizedBox.shrink(),
            ),
          ),
        ),
      )),
    );
  }
}
