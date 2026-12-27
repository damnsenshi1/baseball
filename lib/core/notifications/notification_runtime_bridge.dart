import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/data/account_switcher.dart';
import '../../features/live_scores/goal_celebration.dart';
import '../../providers/app_settings_provider.dart';
import '../../router/app_router.dart';
import '../deep_links/notification_route.dart';
import 'local_notifications.dart';

/// Uygulama açıkken gelen mesaj ve etkileşimleri bildirim olarak gösterir.
/// Uygulama arkadayken aynı işi telefon bildirimi (FCM) yapar.
class NotificationRuntimeBridge extends ConsumerStatefulWidget {
  const NotificationRuntimeBridge({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<NotificationRuntimeBridge> createState() => _BridgeState();
}

class _BridgeState extends ConsumerState<NotificationRuntimeBridge> with WidgetsBindingObserver {
  final _c = Supabase.instance.client;
  RealtimeChannel? _channel;
  String? _uid;
  bool _front = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!kIsWeb) {
        await LocalNotifications.init();
        await LocalNotifications.cleanupLegacyNotificationsOnce();
      }
      if (mounted) _listen();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _channel?.unsubscribe();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _front = state == AppLifecycleState.resumed;

  void _listen() {
    final uid = _c.auth.currentUser?.id;
    if (uid == _uid || kIsWeb) return;
    _uid = uid;
    _channel?.unsubscribe();
    _channel = null;
    if (uid == null) return;
    PostgresChangeFilter mine(String column) => PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: column, value: uid);
    _channel = _c
        .channel('on_bildirim_$uid')
        .onPostgresChanges(event: PostgresChangeEvent.insert, schema: 'public', table: 'direct_messages', filter: mine('receiver_id'), callback: (p) => _message(p.newRecord))
        .onPostgresChanges(event: PostgresChangeEvent.insert, schema: 'public', table: 'notifications', filter: mine('user_id'), callback: (p) => _notice(p.newRecord))
        .subscribe();
  }

  String get _place {
    final at = ref.read(routerProvider).routerDelegate.currentConfiguration;
    return at.isEmpty ? '' : at.last.matchedLocation;
  }

  Future<String> _name(String id) async {
    if (id.isEmpty) return '';
    try {
      final p = await _c.from('profiles').select('display_name,username').eq('id', id).maybeSingle();
      final n = '${p?['display_name'] ?? ''}'.trim();
      return n.isEmpty ? '${p?['username'] ?? ''}' : n;
    } catch (_) {
      return '';
    }
  }

  Future<void> _message(Map<String, dynamic> m) async {
    final s = ref.read(appSettingsProvider), from = '${m['sender_id'] ?? ''}';
    var text = '${m['body'] ?? ''}';
    if (!_front || !s.notifications || !s.messageNotifications || text.startsWith('::react::') || _place == '/messages/$from') return;
    text = text.replaceFirst(RegExp(r'^::reply::[^:]+::'), '').trim();
    if (text.startsWith('baseball://post/')) text = 'Bir gönderi yolladı';
    if (text.isEmpty) text = switch ('${m['media_type']}') { 'audio' => 'Sesli mesaj', 'video' => 'Video', _ => '${m['media_url'] ?? ''}'.isEmpty ? 'Yeni mesaj' : 'Fotoğraf' };
    final name = await _name(from);
    if (mounted) await LocalNotifications.show(id: 'dm:$from'.hashCode & 0x7fffffff, title: name.isEmpty ? 'Yeni mesaj' : name, body: text, groupKey: 'baseball_dm', data: {'type': 'dm', 'peer_id': from, 'route': '/messages/$from'});
  }

  Future<void> _notice(Map<String, dynamic> n) async {
    final s = ref.read(appSettingsProvider), type = '${n['type'] ?? ''}'.toLowerCase();
    if (!_front || !s.notifications || type == 'app_update' || type.contains('message') || _place == '/notifications' || !_wanted(type, s)) return;
    final actor = '${n['actor_id'] ?? ''}', data = {'type': type, if (actor.isNotEmpty) 'actor_id': actor, if (n['post_id'] != null) 'post_id': '${n['post_id']}'};
    var text = '${n['message'] ?? ''}'.trim();
    final match = NotificationRoute.fromData(data) == '/live-scores';
    if (s.spoilerMode && match && RegExp(r'\d\s*[-–:]\s*\d').hasMatch(text)) text = 'Takımının maçında gelişme var. Skoru görmek için dokun.';
    if (type == 'goal' && !s.spoilerMode && text.contains(' gol attı: ')) {
      final overlay = ref.read(routerProvider).routerDelegate.navigatorKey.currentState?.overlay;
      if (overlay != null) return GoalCelebration.show(overlay, text);
    }
    if (text.isEmpty) text = 'Yeni bildirimin var';
    text = (text[0] == 'i' ? 'İ' : text[0].toUpperCase()) + text.substring(1);
    final name = match || type == 'app_update' ? '' : await _name(actor);
    if (mounted) await LocalNotifications.show(id: '${n['id']}'.hashCode & 0x7fffffff, title: name.isEmpty ? 'BASEBALL' : name, body: text, data: data);
  }

  static bool _wanted(String t, AppSettings s) {
    if (const {'following_post', 'following_reel', 'followed_post'}.contains(t)) return s.followedPostNotifications;
    if (t == 'fan_match') return true;
    if (t.contains('like')) return s.likeNotifications;
    if (t.contains('comment')) return s.commentNotifications;
    if (t.contains('follow')) return s.followNotifications;
    if (t.contains('opponent_goal')) return s.matchNotifications && s.opponentGoalNotifications;
    if (t.contains('goal')) return s.matchNotifications && s.goalNotifications;
    if (t.contains('red_card')) return s.matchNotifications && s.redCardNotifications;
    if (t.contains('halftime')) return s.matchNotifications && s.halftimeNotifications;
    if (t.contains('match_starting')) return s.matchNotifications && s.matchStartingNotifications;
    if (t.contains('match_started')) return s.matchNotifications && s.matchStartedNotifications;
    if (t.contains('match_end')) return s.matchNotifications && s.matchEndNotifications;
    return !t.contains('match') || s.matchNotifications;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authScopeProvider, (_, __) => _listen());
    return widget.child;
  }
}
