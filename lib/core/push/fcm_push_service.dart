import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../firebase_options.dart';
import '../../features/live_scores/goal_celebration.dart';
import '../../providers/app_settings_provider.dart';
import '../../router/app_router.dart';
import '../app_update/app_update_service.dart';
import '../deep_links/notification_route.dart';
import '../notifications/local_notifications.dart';
import '../qa/qa_diagnostics.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }
}

class FcmPushService {
  FcmPushService._();

  static final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  static StreamSubscription<String>? _tokenRefreshSub;
  static String? _lastToken;

  static Future<void> initializeFirebase() async {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
  }

  static Future<void> requestPermissionAndRegister() async {
    if (kIsWeb) return;
    await initializeFirebase();
    await LocalNotifications.init();
    await LocalNotifications.requestPermissionOnStartup();
    await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      provisional: false,
    );
    await registerCurrentToken();
    _tokenRefreshSub ??= _messaging.onTokenRefresh.listen((token) {
      unawaited(_registerToken(token));
    });
  }

  static Future<void> registerCurrentToken() async {
    if (kIsWeb) return;
    final uid = Supabase.instance.client.auth.currentUser?.id;
    if (uid == null) return;
    try {
      final token = await _messaging.getToken();
      if (token == null || token.isEmpty) return;
      _lastToken = token;
      await _registerToken(token);
    } catch (error) {
      QaDiagnostics.record(error, kind: 'fcm_token');
    }
  }

  static Future<void> _registerToken(String token) async {
    final uid = Supabase.instance.client.auth.currentUser?.id;
    if (uid == null || token.isEmpty) return;
    try {
      await Supabase.instance.client.rpc(
        'register_push_token',
        params: {
          'p_token': token,
          'p_platform': _platformName(),
          'p_app_version': '${AppBuildInfo.version}+${AppBuildInfo.build}',
        },
      );
      _lastToken = token;
      QaDiagnostics.markEvent('FCM token kayıtlı • ${token.substring(0, 8)}…');
    } catch (error) {
      QaDiagnostics.record(error, kind: 'fcm_register');
    }
  }

  static Future<void> unregisterCurrentDevice() async {
    if (kIsWeb) return;
    try {
      final token = _lastToken ?? await _messaging.getToken();
      if (token == null || token.isEmpty) return;
      await Supabase.instance.client.rpc(
        'unregister_push_token',
        params: {'p_token': token},
      );
    } catch (_) {
      // Çıkış sırasında push token temizliği kullanıcı çıkışını engellemez.
    }
  }

  static Future<void> syncPreferences(AppSettings settings) async {
    final uid = Supabase.instance.client.auth.currentUser?.id;
    if (uid == null) return;
    try {
      await Supabase.instance.client.rpc(
        'set_push_notification_preferences',
        params: {
          'p_all_enabled': settings.notifications,
          'p_messages': settings.messageNotifications,
          'p_likes': settings.likeNotifications,
          'p_comments': settings.commentNotifications,
          'p_follows': settings.followNotifications,
          'p_matches': settings.matchNotifications,
        },
      );
    } catch (error) {
      QaDiagnostics.record(error, kind: 'fcm_preferences_base');
    }
    try {
      await Supabase.instance.client.rpc(
        'set_push_followed_post_notifications',
        params: {'p_enabled': settings.followedPostNotifications},
      );
    } catch (error) {
      // R15 migration henüz uygulanmamışsa eski bildirim tercihleri çalışmaya devam eder.
      QaDiagnostics.record(error, kind: 'fcm_preferences_followed_posts');
    }
    try {
      await Supabase.instance.client.rpc(
        'set_push_match_notification_preferences',
        params: {
          'p_match_starting': settings.matchStartingNotifications,
          'p_match_started': settings.matchStartedNotifications,
          'p_goal': settings.goalNotifications,
          'p_opponent_goal': settings.opponentGoalNotifications,
          'p_halftime': settings.halftimeNotifications,
          'p_red_card': settings.redCardNotifications,
          'p_match_end': settings.matchEndNotifications,
          'p_spoiler_mode': settings.spoilerMode,
        },
      );
    } catch (error) {
      QaDiagnostics.record(error, kind: 'fcm_preferences_match');
    }
  }

  static String _platformName() {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      TargetPlatform.macOS => 'macos',
      TargetPlatform.windows => 'windows',
      TargetPlatform.linux => 'linux',
      _ => 'unknown',
    };
  }
}

class FcmPushBridge extends ConsumerStatefulWidget {
  const FcmPushBridge({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<FcmPushBridge> createState() => _FcmPushBridgeState();
}

class _FcmPushBridgeState extends ConsumerState<FcmPushBridge> {
  StreamSubscription<RemoteMessage>? _foregroundSub;
  StreamSubscription<RemoteMessage>? _openedSub;
  StreamSubscription<AuthState>? _authSub;
  StreamSubscription<Uri>? _appLinkSub;
  String _lastPreferenceSignature = '';
  bool _initialMessageHandled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  Future<void> _bootstrap() async {
    if (kIsWeb) return;
    try {
      await FcmPushService.requestPermissionAndRegister();
      if (!mounted) return;

      LocalNotifications.setTapHandler(_openData);

      _foregroundSub ??= FirebaseMessaging.onMessage.listen((message) {
        // Foreground sistem bildirimi Supabase Realtime köprüsünden üretiliyor.
        // Burada ikinci bir notification göstermeyerek çift bildirimi engelliyoruz.
        QaDiagnostics.markEvent(
          'FCM foreground • ${message.messageId ?? message.data['type'] ?? 'event'}',
        );
      });
      _openedSub ??= FirebaseMessaging.onMessageOpenedApp.listen(_openMessage);
      _appLinkSub ??= AppLinks().uriLinkStream.listen(_openUri, onError: (_) {});
      _authSub ??= Supabase.instance.client.auth.onAuthStateChange.listen((event) {
        if (event.session != null) {
          unawaited(FcmPushService.registerCurrentToken());
          unawaited(
            FcmPushService.syncPreferences(ref.read(appSettingsProvider)),
          );
        }
      });

      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null && mounted && !_initialMessageHandled) {
        _initialMessageHandled = true;
        _openMessage(initial);
      }
    } catch (error) {
      QaDiagnostics.record(error, kind: 'fcm_bootstrap');
    }
  }

  void _openMessage(RemoteMessage message) => _openData(message.data);

  void _openData(Map<String, dynamic> data) {
    if (!mounted) return;
    final route = NotificationRoute.fromData(data);
    if (route == null || route.isEmpty) return;
    _go(route).then((_) {
      final overlay = ref.read(routerProvider).routerDelegate.navigatorKey.currentState?.overlay;
      // Bildirim zaten sesli geldi; dokununca yalnızca görüntüsü oynar.
      if (mounted && overlay != null && data['type'] == 'goal') GoalCelebration.show(overlay, '${data['message'] ?? ''}', sound: false);
    });
  }

  void _openUri(Uri uri) {
    if (!mounted || uri.scheme != 'baseball') return;
    String? route;
    if (uri.host == 'user' && uri.pathSegments.isNotEmpty) {
      route = '/user/${uri.pathSegments.first}';
    } else if (uri.host == 'post' && uri.pathSegments.isNotEmpty) {
      route = '/post/${uri.pathSegments.first}';
    } else if (uri.host == 'community' && uri.pathSegments.isNotEmpty) {
      route = '/communities/${uri.pathSegments.first}';
    } else if (uri.host == 'match-room' && uri.pathSegments.isNotEmpty) {
      route = '/match-room/${uri.pathSegments.first}';
    }
    if (route == null) return;
    _go(route);
  }

  /// Açılış ekranı bitmeden gelen dokunuş ana sayfayı bekler; geri tuşu ana sayfaya döner.
  Future<void> _go(String route) async {
    final router = ref.read(routerProvider);
    const outside = {'/', '/auth', '/onboarding', '/forgot-password', '/sanction'};
    for (var i = 0; i < 60; i++) {
      if (!mounted) return;
      final at = router.routerDelegate.currentConfiguration;
      if (at.isNotEmpty && !outside.contains(at.last.matchedLocation)) {
        if (at.last.matchedLocation != route) router.push(route);
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }

  String _signature(AppSettings settings) => [
        settings.notifications,
        settings.messageNotifications,
        settings.likeNotifications,
        settings.commentNotifications,
        settings.followNotifications,
        settings.followedPostNotifications,
        settings.matchNotifications,
        settings.matchStartingNotifications,
        settings.matchStartedNotifications,
        settings.goalNotifications,
        settings.opponentGoalNotifications,
        settings.halftimeNotifications,
        settings.redCardNotifications,
        settings.matchEndNotifications,
        settings.spoilerMode,
      ].join('|');

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final signature = _signature(settings);
    if (signature != _lastPreferenceSignature) {
      _lastPreferenceSignature = signature;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(FcmPushService.syncPreferences(settings));
      });
    }
    return widget.child;
  }

  @override
  void dispose() {
    _foregroundSub?.cancel();
    _openedSub?.cancel();
    _authSub?.cancel();
    _appLinkSub?.cancel();
    LocalNotifications.setTapHandler(null);
    super.dispose();
  }
}
