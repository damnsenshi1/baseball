import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/data/account_switcher.dart';
import '../../providers/app_settings_provider.dart';
import 'local_notifications.dart';

/// Uygulamanın hangi ekranında olunursa olunsun yeni DM ve sosyal etkileşimleri
/// dinler. Böylece bildirim almak için ilgili sohbeti/profili açmak gerekmez.
///
/// Bu köprü uygulama prosesi çalışırken (ön plan veya Android'in prosesi canlı
/// tuttuğu arka plan süresince) sistem bildirimi üretir. Uygulama tamamen
/// öldürülmüşken güvenilir anlık teslimat ayrıca FCM/APNs gerektirir.
class NotificationRuntimeBridge extends ConsumerStatefulWidget {
  const NotificationRuntimeBridge({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<NotificationRuntimeBridge> createState() =>
      _NotificationRuntimeBridgeState();
}

class _NotificationRuntimeBridgeState
    extends ConsumerState<NotificationRuntimeBridge> with WidgetsBindingObserver {
  StreamSubscription<List<Map<String, dynamic>>>? _dmSub;
  StreamSubscription<List<Map<String, dynamic>>>? _socialSub;
  String? _subscribedUid;
  bool _dmSeeded = false;
  bool _socialSeeded = false;
  final Set<String> _knownDmIds = <String>{};
  final Set<String> _knownNotificationIds = <String>{};
  final Map<String, DateTime> _recentSemanticNotifications = <String, DateTime>{};
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dmSub?.cancel();
    _socialSub?.cancel();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    if (!kIsWeb) {
      await LocalNotifications.init();
      await LocalNotifications.cleanupLegacyNotificationsOnce();
    }
    if (!mounted) return;
    await _ensureSubscriptions();
  }

  Future<void> _ensureSubscriptions() async {
    final uid = Supabase.instance.client.auth.currentUser?.id;
    if (uid == _subscribedUid) return;

    await _dmSub?.cancel();
    await _socialSub?.cancel();
    _dmSub = null;
    _socialSub = null;
    _subscribedUid = uid;
    _dmSeeded = false;
    _socialSeeded = false;
    _knownDmIds.clear();
    _knownNotificationIds.clear();
    _recentSemanticNotifications.clear();

    if (uid == null || kIsWeb) return;

    final client = Supabase.instance.client;
    _dmSub = client
        .from('direct_messages')
        .stream(primaryKey: ['id'])
        .eq('receiver_id', uid)
        .order('created_at')
        .listen(_onDmRows, onError: (_) {});

    _socialSub = client
        .from('notifications')
        .stream(primaryKey: ['id'])
        .eq('user_id', uid)
        .order('created_at')
        .listen(_onNotificationRows, onError: (_) {});
  }

  Future<void> _onDmRows(List<Map<String, dynamic>> rows) async {
    final current = rows.map((x) => (x['id'] ?? '').toString()).where((x) => x.isNotEmpty).toSet();
    if (!_dmSeeded) {
      _knownDmIds
        ..clear()
        ..addAll(current);
      _dmSeeded = true;
      return;
    }

    final fresh = rows.where((x) {
      final id = (x['id'] ?? '').toString();
      final body = (x['body'] ?? '').toString();
      return id.isNotEmpty &&
          !_knownDmIds.contains(id) &&
          x['is_read'] != true &&
          !body.startsWith('::react::') &&
          !body.startsWith('[QA NEWS DM ') &&
          !body.startsWith('[BASEBALL_QA_') &&
          !body.startsWith('QA-E2E-');
    }).toList();

    _knownDmIds
      ..clear()
      ..addAll(current);

    if (fresh.isEmpty || !mounted || !_foreground) return;
    final settings = ref.read(appSettingsProvider);
    if (!settings.notifications || !settings.messageNotifications) return;

    for (final row in fresh) {
      final sender = (row['sender_id'] ?? '').toString();
      final body = _displayDmBody((row['body'] ?? '').toString());
      final title = await _senderTitle(sender);
      if (!mounted) return;
      await LocalNotifications.show(
        id: _stableNotificationId('dm:$sender'),
        title: title,
        body: body.isEmpty ? 'Yeni mesaj' : body,
        groupKey: 'baseball_dm',
        data: {
          'type': 'dm',
          'peer_id': sender,
          'message_id': (row['id'] ?? '').toString(),
          'route': '/messages/$sender',
        },
      );
    }
  }

  Future<void> _onNotificationRows(List<Map<String, dynamic>> rows) async {
    final current = rows.map((x) => (x['id'] ?? '').toString()).where((x) => x.isNotEmpty).toSet();
    if (!_socialSeeded) {
      _knownNotificationIds
        ..clear()
        ..addAll(current);
      _socialSeeded = true;
      return;
    }

    final fresh = rows.where((x) {
      final id = (x['id'] ?? '').toString();
      return id.isNotEmpty && !_knownNotificationIds.contains(id) && x['is_read'] != true;
    }).toList();

    _knownNotificationIds
      ..clear()
      ..addAll(current);

    if (fresh.isEmpty || !mounted || !_foreground) return;
    final settings = ref.read(appSettingsProvider);
    if (!settings.notifications) return;

    for (final row in fresh) {
      final type = (row['type'] ?? '').toString().toLowerCase();
      // DM yalnız direct_messages kanalı tarafından gösterilir. notifications
      // tablosundaki message/dm satırlarını tekrar göstermek çift push üretir.
      if (type == 'app_update' || type == 'dm' || type.contains('message') ||
          !_enabledForType(type, settings)) {
        continue;
      }
      if (_isSemanticDuplicate(row, type)) continue;
      final message = (row['message'] ?? 'Yeni bildirimin var').toString();
      final actor = (row['actor_id'] ?? '').toString();
      final post = (row['post_id'] ?? row['entity_id'] ?? '').toString();
      final actorName = actor.isEmpty ? '' : await _actorName(actor);
      final notificationTitle = actorName.isEmpty ? 'BASEBALL' : '$actorName • BASEBALL';
      final socialBody = _socialBody(type, message);
      await LocalNotifications.show(
        id: _stableNotificationId((row['id'] ?? '').toString()),
        title: notificationTitle,
        body: settings.spoilerMode ? _spoilerSafeBody(type, socialBody) : socialBody,
        data: {
          'type': type,
          if (actor.isNotEmpty) 'actor_id': actor,
          if (post.isNotEmpty) 'post_id': post,
        },
      );
    }
  }

  bool _enabledForType(String type, AppSettings settings) {
    if (type == 'following_post' || type == 'following_reel' || type == 'followed_post') {
      return settings.followedPostNotifications;
    }
    if (type.contains('follow')) return settings.followNotifications;
    if (type.contains('like')) return settings.likeNotifications;
    if (type.contains('comment')) return settings.commentNotifications;
    if (type.contains('message') || type == 'dm') return settings.messageNotifications;
    // Fan Match sosyal eşleşmedir; favori takım maç bildirimi değildir.
    if (type == 'fan_match') return true;
    if (type.contains('opponent_goal')) {
      return settings.matchNotifications && settings.opponentGoalNotifications;
    }
    if (type.contains('goal')) {
      return settings.matchNotifications && settings.goalNotifications;
    }
    if (type.contains('red_card') || type.contains('redcard')) {
      return settings.matchNotifications && settings.redCardNotifications;
    }
    if (type.contains('halftime') || type.contains('half_time')) {
      return settings.matchNotifications && settings.halftimeNotifications;
    }
    if (type.contains('match_starting') || type.contains('starting_soon')) {
      return settings.matchNotifications && settings.matchStartingNotifications;
    }
    if (type.contains('match_started') || type.contains('kickoff')) {
      return settings.matchNotifications && settings.matchStartedNotifications;
    }
    if (type.contains('match_end') || type.contains('match_finished') || type.contains('final')) {
      return settings.matchNotifications && settings.matchEndNotifications;
    }
    if (type.contains('match')) return settings.matchNotifications;
    return true;
  }

  bool _isSemanticDuplicate(Map<String, dynamic> row, String type) {
    final now = DateTime.now();
    _recentSemanticNotifications.removeWhere(
      (_, seenAt) => now.difference(seenAt) > const Duration(minutes: 3),
    );
    final actor = (row['actor_id'] ?? '').toString();
    final entity = (row['post_id'] ?? row['entity_id'] ?? '').toString();
    final message = (row['message'] ?? '').toString().trim().toLowerCase();
    final key = '$type|$actor|$entity|$message';
    final seenAt = _recentSemanticNotifications[key];
    if (seenAt != null && now.difference(seenAt) < const Duration(seconds: 90)) {
      return true;
    }
    _recentSemanticNotifications[key] = now;
    return false;
  }

  String _spoilerSafeBody(String type, String original) {
    if (type.contains('opponent_goal')) {
      return 'Favori takımının maçında rakip gol attı. Skor spoiler modu nedeniyle gizli.';
    }
    if (type.contains('goal')) {
      return 'Favori takımının maçında gol var. Skor spoiler modu nedeniyle gizli.';
    }
    if (type.contains('match_end') || type.contains('match_finished') || type.contains('final')) {
      return 'Favori takımının maçı bitti. Sonuç spoiler modu nedeniyle gizli.';
    }
    if (type.contains('match') && RegExp(r'\d\s*[-–:]\s*\d').hasMatch(original)) {
      return 'Favori takımınla ilgili yeni maç bildirimi var. Skor spoiler modu nedeniyle gizli.';
    }
    return original;
  }

  String _socialBody(String type, String original) {
    if (type == 'following_reel') return 'Yeni bir Reels paylaştı.';
    if (type == 'following_post' || type == 'followed_post') {
      return 'Yeni bir gönderi paylaştı.';
    }
    return original;
  }

  Future<String> _actorName(String userId) async {
    if (userId.isEmpty) return '';
    try {
      final row = await Supabase.instance.client
          .from('profiles')
          .select('display_name,username')
          .eq('id', userId)
          .maybeSingle();
      final display = (row?['display_name'] ?? '').toString().trim();
      final username = (row?['username'] ?? '').toString().trim();
      return display.isNotEmpty ? display : username;
    } catch (_) {
      return '';
    }
  }

  Future<String> _senderTitle(String senderId) async {
    if (senderId.isEmpty) return 'Yeni mesaj';
    try {
      final row = await Supabase.instance.client
          .from('profiles')
          .select('display_name,username')
          .eq('id', senderId)
          .maybeSingle();
      final display = (row?['display_name'] ?? '').toString().trim();
      final username = (row?['username'] ?? '').toString().trim();
      final name = display.isNotEmpty ? display : username;
      return name.isEmpty ? 'Yeni mesaj' : '$name • Yeni mesaj';
    } catch (_) {
      return 'Yeni mesaj';
    }
  }

  String _displayDmBody(String body) {
    if (!body.startsWith('::reply::')) return body;
    final rest = body.substring('::reply::'.length);
    final marker = rest.indexOf('::');
    return marker < 0 ? body : rest.substring(marker + 2);
  }

  int _stableNotificationId(String value) => value.hashCode & 0x7fffffff;

  @override
  Widget build(BuildContext context) {
    // Auth değişikliğini izleyip listener'ları yeni kullanıcıya taşır.
    ref.listen<AsyncValue<String?>>(authScopeProvider, (_, __) {
      _ensureSubscriptions();
    });
    return widget.child;
  }
}
