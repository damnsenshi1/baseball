import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/design/modern_widgets.dart';
import '../../core/media/post_media_view.dart';
import '../../core/qa/qa_diagnostics.dart';
import '../auth/data/account_switcher.dart';
import '../support/support_screen.dart';
import '../feed/providers/feed_providers.dart';
import '../feed/data/posts_repository.dart';
import '../stories/stories_providers.dart';
import 'content_tabs.dart';
import 'extra_matches_tab.dart';
import 'qa_lab_screen.dart';
import 'revenue_tab.dart';

class ModerationRepository {
  ModerationRepository() : c = Supabase.instance.client;
  final SupabaseClient c;
  String get uid => c.auth.currentUser?.id ?? '';

  Future<String> role() async {
    if (uid.isEmpty) {
      return 'user';
    }
    try {
      final row = await c.from('profiles').select('app_role').eq('id', uid).maybeSingle();
      return row?['app_role']?.toString() ?? 'user';
    } catch (_) {
      return 'user';
    }
  }

  Future<List<Map<String, dynamic>>> reports() async {
    List<Map<String,dynamic>> rows;
    try {
      rows = List<Map<String, dynamic>>.from(
        await c.from('reports').select().not('status','in', '(deleted,withdrawn)').order('created_at', ascending: false).limit(300),
      );
    } catch (_) {
      rows = List<Map<String, dynamic>>.from(
        await c.from('reports').select().order('created_at', ascending: false).limit(300),
      ).where((r)=>!['deleted','withdrawn'].contains((r['status']??'').toString())).toList();
    }
    // A report may be FK-bound to a support ticket, making physical DELETE
    // impossible on some legacy schemas. V24.5 writes a persistent tombstone;
    // filter it here so deleted panel rows do not return after logout/login.
    try {
      final hidden = List<Map<String,dynamic>>.from(
        await c.from('moderation_panel_tombstones').select('entity_id').eq('entity_type','report'),
      ).map((x)=>(x['entity_id']??'').toString()).toSet();
      if (hidden.isNotEmpty) {
        rows = rows.where((x) => !hidden.contains((x['id'] ?? '').toString())).toList();
      }
    } catch (_) {}
    return rows;
  }

  Future<Map<String, dynamic>> targetBy(String type, String id, {Map<String, dynamic>? fallback}) async {
    if (id.isEmpty) return fallback ?? <String, dynamic>{};
    try {
      if (type == 'post' || type == 'reel') {
        return Map<String, dynamic>.from(
          await c.from('posts').select('id,user_id,content,media_url,media_type,is_hidden,created_at').eq('id', id).maybeSingle() ?? {},
        );
      }
      if (type == 'comment' || type == 'reply') {
        return Map<String, dynamic>.from(
          await c.from('comments').select('id,user_id,content,media_url,post_id,created_at').eq('id', id).maybeSingle() ?? {},
        );
      }
      if (type == 'story') {
        return Map<String, dynamic>.from(
          await c.from('stories').select('id,user_id,caption,media_url,media_type,created_at').eq('id', id).maybeSingle() ?? {},
        );
      }
      if (type == 'profile' || type == 'user') {
        return Map<String, dynamic>.from(
          await c.from('profiles').select('id,display_name,username,bio,avatar_url,app_role').eq('id', id).maybeSingle() ?? {},
        );
      }
    } catch (_) {}
    return fallback ?? <String, dynamic>{};
  }

  Future<Map<String, dynamic>> target(Map<String, dynamic> report) async {
    final fallback = report['target_snapshot'] is Map
        ? Map<String, dynamic>.from(report['target_snapshot'] as Map)
        : <String, dynamic>{};
    final result = await targetBy(
      (report['target_type'] ?? '').toString(),
      (report['target_id'] ?? '').toString(),
      fallback: fallback,
    );
    return result.isEmpty ? fallback : result;
  }

  Future<Map<String, dynamic>> profile(String id) async {
    if (id.isEmpty) return {};
    try {
      return Map<String, dynamic>.from(
        await c.from('profiles').select('id,display_name,username,avatar_url,app_role').eq('id', id).maybeSingle() ?? {},
      );
    } catch (_) {
      return {};
    }
  }

  Future<void> status(String id, String value) async {
    if (id.isEmpty) {
      throw ArgumentError('Rapor kimliği eksik');
    }

    Object? last;
    try {
      final out = await c.rpc('moderation_set_report_status', params: {
        'p_report_id': id,
        'p_semantic': value,
      });
      final actual = out?.toString().trim() ?? '';
      if (actual.isNotEmpty && actual != 'null') {
        return;
      }
      last = StateError('Moderasyon status RPC boş sonuç döndürdü.');
    } catch (e) {
      last = e;
    }

    // Legacy fallback: old backends may not have the staff RPC yet.
    final candidates = switch (value) {
      'reviewing' => const ['reviewing', 'in_review', 'open', 'pending'],
      'resolved' => const ['resolved', 'closed', 'accepted', 'actioned'],
      'dismissed' => const ['dismissed', 'rejected', 'no_violation', 'closed'],
      'removed' => const ['removed', 'resolved', 'actioned', 'closed'],
      _ => [value],
    };
    for (final candidate in candidates) {
      for (final payload in <Map<String, dynamic>>[
        {'status': candidate, 'updated_at': DateTime.now().toIso8601String()},
        {'status': candidate},
      ]) {
        try {
          final rows = await c.from('reports').update(payload).eq('id', id).select('id,status');
          if (rows.isNotEmpty) {
            final actual = rows.first['status']?.toString() ?? candidate;
            await _audit('report_status', 'report', id, {'requested': value, 'status': actual});
            return;
          }
          last = StateError('Rapor güncellemesi 0 satır etkiledi. Backend moderasyon yetkisini kontrol et.');
        } catch (e) {
          last = e;
        }
      }
    }
    throw last ?? StateError('Rapor durumu güncellenemedi');
  }

  Future<void> deleteReport(String id) async {
    if (id.isEmpty) {
      throw ArgumentError('Rapor kimliği eksik');
    }
    Object? last;
    try {
      final rows = await c.from('reports').delete().eq('id', id).select('id');
      if (rows.isNotEmpty) {
        await _audit('report_deleted', 'report', id, {});
        return;
      }
      last = StateError('DELETE 0 satır etkiledi. RLS DELETE yetkisi eksik olabilir.');
    } catch (e) {
      last = e;
    }
    try {
      final result = await c.rpc('delete_moderation_report', params: {'p_report_id': id});
      // V24.5 RPC may use a persistent tombstone when legacy FKs block a
      // physical DELETE. Either "row gone" or "tombstone exists" is success.
      final remaining = await c.from('reports').select('id').eq('id', id).maybeSingle();
      var hidden=false;
      try{hidden=await c.from('moderation_panel_tombstones').select('entity_id').eq('entity_type','report').eq('entity_id',id).maybeSingle()!=null;}catch(_){}
      if (remaining == null || hidden || result == true || result?.toString() == 'true') {
        await _audit('report_deleted', 'report', id, {'via': 'rpc', 'tombstone': hidden});
        return;
      }
      last = StateError('delete_moderation_report çağrıldı ancak rapor hâlâ görünür.');
    } catch (e) {
      last = e;
    }
    throw last;
  }

  Future<void> removeTarget(String type, String id, {String? reportId}) async {
    if (id.isEmpty) {
      throw ArgumentError('Hedef içerik bulunamadı');
    }

    // Topluluk ve kültür içerikleri tek işlevle kaldırılır; bildirim ve kayıt sunucuda yazılır.
    if (staffRemovable.contains(type)) return c.rpc('staff_remove', params: {'p_type': type, 'p_id': id});

    bool changed = false;
    Object? last;

    // Release backend exposes one SECURITY DEFINER RPC. It is attempted first
    // so moderator actions are not silently blocked by end-user table RLS.
    try {
      await c.rpc('moderation_remove_content', params: {
        'p_target_type': type,
        'p_target_id': id,
        'p_report_id': reportId,
      });
      if (type == 'post' || type == 'reel') {
        final row = await c.from('posts').select('id,is_hidden').eq('id', id).maybeSingle();
        changed = row == null || row['is_hidden'] == true;
      } else if (type == 'story') {
        changed = await c.from('stories').select('id').eq('id', id).maybeSingle() == null;
      } else if (type == 'comment' || type == 'reply') {
        changed = await c.from('comments').select('id').eq('id', id).maybeSingle() == null;
      }
    } catch (e) {
      last = e;
    }

    // Legacy fallback for deployments that have not installed the RPC yet.
    if (!changed && (type == 'post' || type == 'reel')) {
      try {
        final rows = await c.from('posts').update({'is_hidden': true}).eq('id', id).select('id,is_hidden');
        changed = rows.isNotEmpty && rows.first['is_hidden'] == true;
      } catch (e) { last = e; }
      if (!changed) {
        try {
          final rows = await c.from('posts').delete().eq('id', id).select('id');
          changed = rows.isNotEmpty;
        } catch (e) { last = e; }
      }
    } else if (!changed && (type == 'comment' || type == 'reply')) {
      try {
        final rows = await c.from('comments').delete().eq('id', id).select('id');
        changed = rows.isNotEmpty;
      } catch (e) { last = e; }
    } else if (!changed && type == 'story') {
      try {
        final rows = await c.from('stories').delete().eq('id', id).select('id');
        changed = rows.isNotEmpty;
      } catch (e) { last = e; }
    } else if (!['post','reel','comment','reply','story'].contains(type)) {
      throw ArgumentError('Bu hedef türü içerik kaldırmayı desteklemiyor: $type');
    }

    if (!changed) {
      throw last ?? StateError('İçerik kaldırma doğrulanamadı. Moderasyon RPC/RLS yetkisini kontrol et.');
    }
    if (reportId != null && reportId.isNotEmpty) {
      try { await status(reportId, 'removed'); } catch (_) {}
    }
    await _audit('content_removed', type, id, {'report_id': reportId});
  }

  Future<void> remove(Map<String, dynamic> report) => removeTarget(
        (report['target_type'] ?? '').toString(),
        (report['target_id'] ?? '').toString(),
        reportId: (report['id'] ?? '').toString(),
      );

  Future<List<Map<String, dynamic>>> users(String query) async {
    var request = c.from('profiles').select('id,display_name,username,avatar_url,app_role').neq('id', uid);
    final q = query.trim();
    if (q.isNotEmpty) {
      request = request.or('username.ilike.%$q%,display_name.ilike.%$q%');
    }
    final rows = await request.limit(50);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<List<Map<String, dynamic>>> activeSanctions(String userId) async {
    try {
      return List<Map<String, dynamic>>.from(
        await c.from('user_sanctions').select('id,action,reason,active,starts_at,ends_at,created_at').eq('user_id', userId).eq('active', true).order('created_at', ascending: false),
      );
    } catch (_) {
      try {
        return List<Map<String, dynamic>>.from(
          await c.from('user_sanctions').select().eq('user_id', userId).eq('active', true),
        );
      } catch (_) {
        return [];
      }
    }
  }

  Future<List<Map<String, dynamic>>> recentContent(String userId) async {
    final result = <Map<String, dynamic>>[];
    try {
      final posts = await c.from('posts').select('id,content,media_url,media_type,is_hidden,created_at').eq('user_id', userId).order('created_at', ascending: false).limit(20);
      for (final raw in posts) {
        result.add({...Map<String, dynamic>.from(raw), '_type': 'post'});
      }
    } catch (_) {}
    try {
      final stories = await c.from('stories').select('id,caption,media_url,media_type,created_at').eq('user_id', userId).order('created_at', ascending: false).limit(12);
      for (final raw in stories) {
        result.add({...Map<String, dynamic>.from(raw), '_type': 'story'});
      }
    } catch (_) {}
    try {
      final comments = await c.from('comments').select('id,content,post_id,created_at').eq('user_id', userId).order('created_at', ascending: false).limit(12);
      for (final raw in comments) {
        result.add({...Map<String, dynamic>.from(raw), '_type': 'comment'});
      }
    } catch (_) {}
    result.sort((a, b) => (b['created_at'] ?? '').toString().compareTo((a['created_at'] ?? '').toString()));
    return result;
  }

  Future<void> setRole(String id, String value) async {
    await c.rpc('set_app_role', params: {'p_user': id, 'p_role': value});
  }

  Future<void> sanction(String userId, String action, String reason, {int? minutes}) async {
    if (userId.isEmpty || userId == uid) {
      throw ArgumentError('Geçersiz yaptırım hedefi');
    }
    final cleanReason = reason.trim().isEmpty ? 'Topluluk kuralları ihlali' : reason.trim();
    final beforeRows = await c.from('user_sanctions').select('id').eq('user_id', userId).limit(200);
    final beforeIds = beforeRows.map((e) => (e['id'] ?? '').toString()).where((e) => e.isNotEmpty).toSet();

    Object? last;
    bool rpcCalled = false;
    try {
      await c.rpc('apply_user_sanction', params: {
        'p_user': userId,
        'p_action': action,
        'p_reason': cleanReason,
        'p_minutes': minutes,
      });
      rpcCalled = true;
    } catch (e) {
      last = e;
    }

    if (!rpcCalled) {
      final now = DateTime.now().toUtc();
      final ends = (action == 'mute' || action == 'suspend') ? now.add(Duration(minutes: minutes ?? 1440)) : null;
      final candidates = <Map<String, dynamic>>[
        {'user_id': userId, 'action': action, 'reason': cleanReason, 'active': action != 'warning', 'issued_by': uid, 'starts_at': now.toIso8601String(), 'ends_at': ends?.toIso8601String()},
        {'user_id': userId, 'action': action, 'reason': cleanReason, 'active': action != 'warning', 'issued_by': uid, 'ends_at': ends?.toIso8601String()},
        {'user_id': userId, 'action': action, 'reason': cleanReason, 'active': action != 'warning', 'ends_at': ends?.toIso8601String()},
      ];
      bool inserted = false;
      for (final data in candidates) {
        try {
          final rows = await c.from('user_sanctions').insert(data).select('id,user_id,action,active');
          if (rows.isNotEmpty) {
            inserted = true;
            break;
          }
          last = StateError('Yaptırım INSERT 0 satır döndürdü.');
        } catch (e) {
          last = e;
        }
      }
      if (!inserted) {
        throw last ?? StateError('Yaptırım kaydı oluşturulamadı');
      }
    }

    // RPC başarı dönse bile gerçekten yeni yaptırım satırı oluştuğunu doğrula.
    final verifyRows = await c
        .from('user_sanctions')
        .select('id,action,reason,active,created_at')
        .eq('user_id', userId)
        .eq('action', action)
        .order('created_at', ascending: false)
        .limit(20);
    final created = verifyRows.any((e) {
      final id = (e['id'] ?? '').toString();
      return id.isNotEmpty && !beforeIds.contains(id);
    });
    if (!created) {
      throw StateError('Yaptırım çağrısı tamamlandı ancak yeni "$action" kaydı doğrulanamadı. RPC/RLS politikasını kontrol et.');
    }

    // V24.1 RPC already writes notification + support ticket + audit.
    // Only legacy direct fallback needs client-side side effects.
    if (!rpcCalled) {
      try {
        await c.from('notifications').insert({
          'user_id': userId,
          'actor_id': uid,
          'type': action == 'warning' ? 'warning' : 'sanction',
          'message': action == 'warning' ? 'Hesabına moderasyon uyarısı verildi: $cleanReason' : 'Hesabına $action işlemi uygulandı: $cleanReason',
          'is_read': false,
        });
      } catch (_) {}
      await _audit('user_sanction', 'user', userId, {'action': action, 'reason': cleanReason, 'minutes': minutes});
    }
  }

  Future<void> revokeSanctions(String userId) async {
    if(userId.isEmpty) {
      throw ArgumentError('Kullanıcı bulunamadı');
    }
    Object? last;
    var rpcRevoked=false;
    try {
      await c.rpc('revoke_user_sanctions', params: {'p_user': userId});
      rpcRevoked=true;
    } catch (e) { last = e; }
    var remaining = await activeSanctions(userId);
    if (remaining.isNotEmpty) {
      try {
        await c.from('user_sanctions').update({'active': false}).eq('user_id', userId).eq('active', true);
      } catch (e) { last = e; }
      remaining = await activeSanctions(userId);
    }
    if (remaining.isNotEmpty) {
      throw last ?? StateError('Aktif yaptırımlar kaldırılmadı. Backend moderasyon yetkisi eksik.');
    }
    if (!rpcRevoked) {
      await _audit('sanctions_revoked', 'user', userId, {});
    }
  }

  Future<List<Map<String, dynamic>>> notes(String reportId) async {
    if (reportId.isEmpty) {
      return [];
    }
    try {
      return List<Map<String, dynamic>>.from(
        await c.from('moderation_notes').select('id,note,staff_id,created_at').eq('report_id', reportId).order('created_at', ascending: false),
      );
    } catch (_) {
      return [];
    }
  }

  Future<void> addNote(String reportId, String targetUser, String note) async {
    if (reportId.isEmpty || note.trim().isEmpty) {
      return;
    }
    Object? last;
    try {
      final out = await c.rpc('add_moderation_note', params: {
        'p_report_id': reportId,
        'p_target_user': targetUser.isEmpty ? null : targetUser,
        'p_note': note.trim(),
      });
      if ((out?.toString().trim() ?? '').isNotEmpty) {
        return;
      }
    } catch (e) {
      last = e;
    }
    try {
      await c.from('moderation_notes').insert({
        'report_id': reportId,
        'target_user_id': targetUser.isEmpty ? null : targetUser,
        'staff_id': uid,
        'note': note.trim(),
      });
      await _audit('moderation_note', 'report', reportId, {'note': note.trim()});
      return;
    } catch (e) {
      last = e;
    }
    throw last;
  }

  Future<List<Map<String, dynamic>>> history(String targetId) async {
    if (targetId.isEmpty) {
      return [];
    }
    try {
      return List<Map<String, dynamic>>.from(
        await c.from('moderation_audit').select('action,target_type,target_id,details,created_at').eq('target_id', targetId).order('created_at', ascending: false).limit(80),
      );
    } catch (_) {
      return [];
    }
  }

  Future<void> _audit(String action, String targetType, String targetId, Map<String, dynamic> details) async {
    try {
      await c.rpc('v23_audit', params: {
        'p_action': action,
        'p_target_type': targetType,
        'p_target_id': targetId,
        'p_details': details,
      });
    } catch (_) {}
  }
}

const staffRemovable = {'community_item', 'community_comment', 'community_message', 'culture_review'};

final moderationRepositoryProvider = Provider((ref) {
  ref.watch(authScopeProvider);
  return ModerationRepository();
});
final moderationRoleProvider = FutureProvider((ref) => ref.watch(moderationRepositoryProvider).role());
final isModeratorProvider = FutureProvider<bool>((ref) async => ['moderator', 'admin', 'owner'].contains(await ref.watch(moderationRepositoryProvider).role()));
final moderationReportsProvider = FutureProvider.autoDispose((ref) => ref.watch(moderationRepositoryProvider).reports());

void invalidateModeratedContent(WidgetRef ref) {
  ref.invalidate(moderationReportsProvider);
  ref.invalidate(feedItemsProvider);
  ref.invalidate(myPostsProvider);
  ref.invalidate(myLikedPostsProvider);
  ref.invalidate(myBookmarkedPostsProvider);
  ref.invalidate(myRepostsProvider);
  ref.invalidate(storiesProvider);
}
final staffTicketsProvider = FutureProvider.autoDispose((ref) {
  ref.watch(authScopeProvider);
  return ref.watch(supportRepositoryProvider).list(staff: true);
});

class ModerationScreen extends ConsumerWidget {
  const ModerationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    QaDiagnostics.markArea('Güvenlik Merkezi');
    final role = ref.watch(moderationRoleProvider);
    return role.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: Center(child: Text('Moderasyon yüklenemedi: $e'))),
      data: (value) {
        if (!['moderator', 'admin', 'owner'].contains(value)) {
          return const Scaffold(body: Center(child: Text('Bu alan için moderasyon yetkisi gerekiyor.')));
        }
        final owner = value == 'owner', admin = owner || value == 'admin';
        return DefaultTabController(
          length: 6 + (admin ? 6 : 0) + (owner ? 1 : 0),
          child: Scaffold(
            appBar: AppBar(
              title: Text('Yönetim'),
              bottom: TabBar(
                isScrollable: true,
                tabs: [
                  const Tab(text: 'Şikâyetler', icon: Icon(Icons.flag_rounded)),
                  const Tab(text: 'Gönderiler', icon: Icon(Icons.grid_view_rounded)),
                  const Tab(text: 'Topluluklar', icon: Icon(Icons.groups_rounded)),
                  const Tab(text: 'Kullanıcılar', icon: Icon(Icons.people_alt_rounded)),
                  const Tab(text: 'Test Merkezi', icon: Icon(Icons.science_rounded)),
                  const Tab(text: 'Destek', icon: Icon(Icons.support_agent_rounded)),
                  if (admin) const Tab(text: 'Maçlar', icon: Icon(Icons.scoreboard_rounded)),
                  if (admin) const Tab(text: 'Mağaza', icon: Icon(Icons.storefront_rounded)),
                  if (admin) const Tab(text: 'Oyunlar', icon: Icon(Icons.sports_esports_rounded)),
                  if (admin) const Tab(text: 'Kültür', icon: Icon(Icons.local_movies_outlined)),
                  if (admin) const Tab(text: 'Şarkılar', icon: Icon(Icons.library_music_outlined)),
                  if (admin) const Tab(text: 'Gelir', icon: Icon(Icons.payments_outlined)),
                  if (owner) const Tab(text: 'Yetkiler', icon: Icon(Icons.admin_panel_settings_rounded)),
                ],
              ),
            ),
            body: TabBarView(
              children: [
                const _ReportsTab(),
                const PostsTab(),
                CommunitiesTab(admin: admin),
                const _UsersTab(),
                const QaLabScreen(),
                const _TicketsTab(),
                if (admin) const ExtraMatchesTab(),
                if (admin) ShopTab(owner: owner),
                if (admin) const GamesTab(),
                if (admin) const CultureTab(),
                if (admin) const SongsTab(),
                if (admin) RevenueTab(owner: owner),
                if (owner) const _RolesTab(),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ReportsTab extends ConsumerStatefulWidget {
  const _ReportsTab();
  @override
  ConsumerState<_ReportsTab> createState() => _ReportsTabState();
}

class _ReportsTabState extends ConsumerState<_ReportsTab> {
  String filter = 'all';
  RealtimeChannel? _channel;
  Timer? _refreshDebounce;

  void _queueRemoteRefresh() {
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 220), () {
      if (!mounted) {
        return;
      }
      ref.invalidate(staffTicketsProvider);
      ref.invalidate(moderationReportsProvider);
    });
  }

  @override
  void initState() {
    super.initState();
    var channel = Supabase.instance.client.channel('yonetim_${identityHashCode(this)}');
    for (final t in ['reports', 'support_tickets', 'moderation_panel_tombstones']) {
      channel = channel.onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: t, callback: (_) => _queueRemoteRefresh());
    }
    _channel = channel.subscribe();
  }

  @override
  void dispose() {
    _channel?.unsubscribe();
    _refreshDebounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reportsAsync = ref.watch(moderationReportsProvider);
    final ticketsAsync = ref.watch(staffTicketsProvider);
    if (reportsAsync.isLoading || ticketsAsync.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (reportsAsync.hasError) {
      return _ErrorState(message: reportsAsync.error.toString(), onRetry: _refresh);
    }

    final all = reportsAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final moderationTickets = (ticketsAsync.valueOrNull ?? const <SupportTicket>[])
        .where((t) => t.category == 'Moderasyon' || t.reportId.isNotEmpty)
        .toList();
    final filtered = filter == 'all'
        ? all
        : all.where((e) => _statusGroup((e['status'] ?? '').toString()) == filter).toList();

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 30),
        children: [
          _ModerationHero(reportCount: all.length, ticketCount: moderationTickets.length),
          const SizedBox(height: 14),
          SizedBox(
            height: 42,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _filterChip('Tümü', 'all'),
                _filterChip('Bekleyen', 'pending'),
                _filterChip('İnceleniyor', 'reviewing'),
                _filterChip('Çözülen', 'resolved'),
                _filterChip('Reddedilen', 'dismissed'),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (filtered.isEmpty)
            const _EmptyCard(icon: Icons.inbox_outlined, title: 'Bu filtrede rapor yok', body: 'Yeni bir şikâyet geldiğinde hedef içerik ve kullanıcı işlemleri burada görünecek.')
          else
            for (final report in filtered) _ReportCard(report: report),
          if (moderationTickets.isNotEmpty) ...[
            const SizedBox(height: 20),
            const Text('Destek üzerinden gelen şikâyetler', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            for (final ticket in moderationTickets) _ModerationTicketCard(ticket: ticket),
          ],
        ],
      ),
    );
  }

  Widget _filterChip(String label, String value) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(label: Text(label), selected: filter == value, onSelected: (_) => setState(() => filter = value)),
      );

  Future<void> _refresh() async {
    ref.invalidate(moderationReportsProvider);
    ref.invalidate(staffTicketsProvider);
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
}

class _ModerationHero extends StatelessWidget {
  const _ModerationHero({required this.reportCount, required this.ticketCount});
  final int reportCount, ticketCount;
  @override
  Widget build(BuildContext context) => ModernCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [Icon(Icons.shield_rounded, size: 30), SizedBox(width: 10), Expanded(child: Text('Şikâyetler', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700)))]),
          const SizedBox(height: 8),
          const Text('Şikâyet olmasa da Kullanıcılar bölümünden işlem yapabilirsin.'),
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: [
            Chip(avatar: const Icon(Icons.flag_outlined, size: 18), label: Text('$reportCount şikâyet')),
            Chip(avatar: const Icon(Icons.support_agent_rounded, size: 18), label: Text('$ticketCount itiraz')),
          ]),
        ]),
      );
}

class _ReportCard extends ConsumerWidget {
  const _ReportCard({required this.report});
  final Map<String, dynamic> report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(moderationRepositoryProvider);
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: () async {
        final target = await repo.target(report);
        final reporter = await repo.profile((report['reporter_id'] ?? '').toString());
        final type = (report['target_type'] ?? '').toString();
        final targetId = (report['target_id'] ?? '').toString();
        final ownerId = (type == 'user' || type == 'profile') ? targetId : (target['user_id'] ?? '').toString();
        final owner = await repo.profile(ownerId);
        return [target, reporter, owner];
      }(),
      builder: (context, snapshot) {
        final target = snapshot.data?.isNotEmpty == true ? snapshot.data![0] : <String, dynamic>{};
        final reporter = snapshot.data?.length != null && snapshot.data!.length > 1 ? snapshot.data![1] : <String, dynamic>{};
        final owner = snapshot.data?.length != null && snapshot.data!.length > 2 ? snapshot.data![2] : <String, dynamic>{};
        final type = (report['target_type'] ?? 'content').toString();
        final reason = (report['reason'] ?? 'Belirtilmedi').toString();
        final status = (report['status'] ?? 'pending').toString();
        final media = (target['media_url'] ?? target['avatar_url'] ?? report['evidence_url'] ?? '').toString();
        final text = (target['content'] ?? target['caption'] ?? target['bio'] ?? '').toString();
        final reporterName = (reporter['display_name'] ?? reporter['username'] ?? 'Kullanıcı').toString();
        final ownerName = (owner['display_name'] ?? owner['username'] ?? 'Bilinmeyen kullanıcı').toString();
        final ownerUsername = (owner['username'] ?? '').toString();
        final hasTarget = target.isNotEmpty;

        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: ModernCard(
            onTap: () => _showReportDetail(context, ref, report, target, reporter, owner),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _TargetThumb(media: media, mediaType: (target['media_type'] ?? 'auto').toString(), type: type),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text('$type • $reason', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5))),
                    const SizedBox(width: 6),
                    _StatusDot(status: status),
                  ]),
                  const SizedBox(height: 5),
                  Text(hasTarget ? (text.isEmpty ? 'İçerik önizlemesi hazır' : text) : 'Hedef silinmiş veya erişilemiyor', maxLines: 2, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 7),
                  Row(children: [
                    Icon(Icons.person_rounded, size: 15, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(width: 5),
                    Expanded(child: Text('Hedef: $ownerName${ownerUsername.isEmpty ? '' : ' • @$ownerUsername'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
                  ]),
                  const SizedBox(height: 3),
                  Text('Şikâyet eden: $reporterName', maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelMedium),
                ]),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right_rounded),
            ]),
          ),
        );
      },
    );
  }
}

class _TargetThumb extends StatelessWidget {
  const _TargetThumb({required this.media, required this.mediaType, required this.type});
  final String media, mediaType, type;
  @override
  Widget build(BuildContext context) {
    if (media.isNotEmpty) {
      return ClipRRect(borderRadius: BorderRadius.circular(14), child: SizedBox(width: 72, height: 72, child: PostMediaView(url: media, mediaType: mediaType)));
    }
    return Container(width: 72, height: 72, decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(14)), child: Icon(type == 'user' || type == 'profile' ? Icons.person_rounded : Icons.description_outlined));
  }
}

String _statusGroup(String raw) {
  final status = raw.trim().toLowerCase();
  if (['reviewing', 'in_review'].contains(status)) {
    return 'reviewing';
  }
  if (['resolved', 'removed', 'closed', 'accepted', 'actioned'].contains(status)) {
    return 'resolved';
  }
  if (['dismissed', 'rejected', 'declined', 'no_violation'].contains(status)) {
    return 'dismissed';
  }
  return 'pending';
}

class _StatusDot extends StatelessWidget {
  const _StatusDot({required this.status});
  final String status;
  @override
  Widget build(BuildContext context) {
    final group = _statusGroup(status);
    final color = group == 'resolved'
        ? Colors.green
        : group == 'reviewing'
            ? Colors.orange
            : group == 'dismissed'
                ? Colors.grey
                : Theme.of(context).colorScheme.error;
    return Tooltip(message: status, child: Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)));
  }
}

Future<void> _showReportDetail(BuildContext context, WidgetRef ref, Map<String, dynamic> report, Map<String, dynamic> target, Map<String, dynamic> reporter, Map<String, dynamic> owner) async {
  final repo = ref.read(moderationRepositoryProvider);
  final type = (report['target_type'] ?? 'content').toString();
  final targetId = (report['target_id'] ?? '').toString();
  final reportId = (report['id'] ?? '').toString();
  final targetUserId = type == 'user' || type == 'profile' ? targetId : (target['user_id'] ?? '').toString();
  final media = (target['media_url'] ?? target['avatar_url'] ?? report['evidence_url'] ?? '').toString();
  final text = (target['content'] ?? target['caption'] ?? target['bio'] ?? '').toString();
  final reason = (report['reason'] ?? 'Belirtilmedi').toString();
  final details = (report['details'] ?? '').toString();

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheet) => FractionallySizedBox(
      heightFactor: .9,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Row(children: [
            const Icon(Icons.gavel_rounded, size: 30),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Şikâyet inceleme', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              Text('$type • ${report['status'] ?? 'pending'}', style: Theme.of(sheet).textTheme.bodySmall),
            ])),
          ]),
          const SizedBox(height: 14),
          if (targetUserId.isNotEmpty)
            ModernCard(
              child: Row(children: [
                CircleAvatar(
                  radius: 25,
                  backgroundImage: (owner['avatar_url'] ?? '').toString().isEmpty ? null : NetworkImage((owner['avatar_url'] ?? '').toString()),
                  child: (owner['avatar_url'] ?? '').toString().isEmpty ? const Icon(Icons.person_rounded) : null,
                ),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Şikâyet edilen kullanıcı', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  Text((owner['display_name'] ?? owner['username'] ?? targetUserId).toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  if ((owner['username'] ?? '').toString().isNotEmpty) Text('@${owner['username']}'),
                ])),
                IconButton(
                  tooltip: 'Kullanıcıyı yönet',
                  onPressed: owner.isEmpty ? null : () => _showUserModeration(sheet, ref, owner),
                  icon: const Icon(Icons.manage_accounts_rounded),
                ),
              ]),
            ),
          if (targetUserId.isNotEmpty) const SizedBox(height: 10),
          ModernCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(reason, style: TextStyle(color: Theme.of(sheet).colorScheme.error, fontWeight: FontWeight.w700, fontSize: 17)),
            if (details.isNotEmpty) ...[const SizedBox(height: 6), Text(details)],
            const Divider(height: 24),
            Text('Şikâyet eden: ${(reporter['display_name'] ?? reporter['username'] ?? 'Kullanıcı')}'),
            Text('Hedef ID: $targetId', style: Theme.of(sheet).textTheme.labelSmall),
          ])),
          const SizedBox(height: 12),
          if (target.isEmpty)
            const _EmptyCard(icon: Icons.link_off_rounded, title: 'Hedef içerik bulunamadı', body: 'İçerik daha önce silinmiş olabilir veya bu rolün SELECT yetkisi yoktur. Rapor yine yönetilebilir.')
          else ...[
            if (media.isNotEmpty) ClipRRect(borderRadius: BorderRadius.circular(18), child: SizedBox(height: 240, child: PostMediaView(url: media, mediaType: (target['media_type'] ?? 'auto').toString()))),
            if (text.isNotEmpty) ...[const SizedBox(height: 10), ModernCard(child: Text(text))],
          ],
          if (reportId.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text('Rapor işlemleri', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              ModernButton(label: 'İnceleniyor', variant: ModernButtonVariant.tonal, onPressed: () => _safeAction(sheet, () => repo.status(reportId, 'reviewing'), 'Rapor incelemeye alındı.', onDone: () => ref.invalidate(moderationReportsProvider))),
              ModernButton(label: 'Çözüldü', variant: ModernButtonVariant.tonal, onPressed: () => _safeAction(sheet, () => repo.status(reportId, 'resolved'), 'Rapor çözüldü.', onDone: () => ref.invalidate(moderationReportsProvider))),
              ModernButton(label: 'İhlal yok', variant: ModernButtonVariant.outlined, onPressed: () => _safeAction(sheet, () => repo.status(reportId, 'dismissed'), 'Rapor ihlal yok olarak kapatıldı.', onDone: () => ref.invalidate(moderationReportsProvider))),
            ]),
          ],
          if (['post', 'reel', 'story', 'comment', 'reply', ...staffRemovable].contains(type) && targetId.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text('İçerik işlemleri', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            ModernButton(
              label: 'İçeriği kaldır / sil',
              icon: Icons.delete_forever_rounded,
              expanded: true,
              onPressed: () async {
                final ok = await _confirm(sheet, 'İçeriği kaldır?', 'Bu işlem hedef post/story/yorum içeriğini kullanıcı akışından kaldırır. Silme yetkisi yoksa post gizlenir.', 'Kaldır');
                if (!sheet.mounted) {
                  return;
                }
                if (ok) {
                  await _safeAction(sheet, () => repo.removeTarget(type, targetId, reportId: reportId), 'İçerik kaldırıldı.', onDone: () => invalidateModeratedContent(ref));
                }
              },
            ),
          ],
          const SizedBox(height: 16),
          const Text('Kullanıcı işlemleri', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          if (targetUserId.isEmpty)
            const _EmptyCard(icon: Icons.person_off_outlined, title: 'Hedef kullanıcı çözümlenemedi', body: 'Eski raporlarda içerik sahibi snapshot’a kaydedilmemiş olabilir. Yeni şikâyetlerde kullanıcı bilgisi otomatik korunur.')
          else ...[
            ModernButton(label: 'Uyar / sustur / uzaklaştır / ban', icon: Icons.gavel_rounded, expanded: true, onPressed: () => _showSanctionDialog(sheet, repo, targetUserId, reason)),
            const SizedBox(height: 8),
            ModernButton(label: 'Aktif yaptırımları kaldır', variant: ModernButtonVariant.outlined, icon: Icons.settings_backup_restore_rounded, expanded: true, onPressed: () => _safeAction(sheet, () => repo.revokeSanctions(targetUserId), 'Aktif yaptırımlar kaldırıldı.')),
            const SizedBox(height: 8),
            ModernButton(label: 'Kullanıcının içeriklerini yönet', variant: ModernButtonVariant.outlined, icon: Icons.manage_accounts_rounded, expanded: true, onPressed: () async {
              final user = await repo.profile(targetUserId);
              if (sheet.mounted) {
                await _showUserModeration(sheet, ref, user);
              }
            }),
          ],
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (reportId.isNotEmpty) ModernButton(label: 'Admin notu', variant: ModernButtonVariant.outlined, icon: Icons.note_add_outlined, onPressed: () => _addNote(sheet, repo, reportId, targetUserId)),
            ModernButton(label: 'Geçmiş', variant: ModernButtonVariant.outlined, icon: Icons.history_rounded, onPressed: () => _showHistory(sheet, repo, reportId, targetUserId)),
            if (reportId.isNotEmpty) ModernButton(label: 'Raporu sil', variant: ModernButtonVariant.outlined, icon: Icons.delete_sweep_outlined, onPressed: () async {
              final ok = await _confirm(sheet, 'Raporu sil?', 'Moderasyon raporu kaldırılacak. İçerik veya kullanıcıya daha önce uygulanan işlemler geri alınmaz.', 'Sil');
              if (!sheet.mounted) {
                return;
              }
              if (ok) {
                await _safeAction(sheet, () => repo.deleteReport(reportId), 'Rapor silindi.', onDone: () => ref.invalidate(moderationReportsProvider));
              }
            }),
          ]),
        ],
      ),
    ),
  );
}

class _UsersTab extends ConsumerStatefulWidget {
  const _UsersTab();
  @override
  ConsumerState<_UsersTab> createState() => _UsersTabState();
}

class _UsersTabState extends ConsumerState<_UsersTab> {
  final controller = TextEditingController();
  String query = '';
  @override
  void dispose() { controller.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final repo = ref.read(moderationRepositoryProvider);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
        child: ModernCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Kullanıcı Moderasyonu', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 5),
          const Text('Şikâyet beklemeden kullanıcı ara, yaptırım uygula ve içeriklerini yönet.'),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            textInputAction: TextInputAction.search,
            onSubmitted: (v) => setState(() => query = v.trim()),
            onChanged: (v) {
              if (v.trim().isEmpty && query.isNotEmpty) {
                setState(() => query = '');
              }
            },
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: 'Kullanıcı adı veya isim…', suffixIcon: IconButton(onPressed: () => setState(() => query = controller.text.trim()), icon: const Icon(Icons.arrow_forward_rounded))),
          ),
        ])),
      ),
      Expanded(
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: repo.users(query),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) return _ErrorState(message: snapshot.error.toString(), onRetry: () => setState(() {}));
            final users = snapshot.data ?? [];
            if (users.isEmpty) {
              return const Center(child: Text('Kullanıcı bulunamadı.'));
            }
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
              itemCount: users.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final user = users[i];
                final avatar = (user['avatar_url'] ?? '').toString();
                return ModernCard(
                  onTap: () => _showUserModeration(context, ref, user),
                  child: Row(children: [
                    CircleAvatar(radius: 25, backgroundImage: avatar.isEmpty ? null : NetworkImage(avatar), child: avatar.isEmpty ? const Icon(Icons.person_rounded) : null),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text((user['display_name'] ?? user['username'] ?? 'Kullanıcı').toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('@${user['username'] ?? ''} • ${user['app_role'] ?? 'user'}'),
                    ])),
                    FilledButton.tonal(onPressed: () => _showUserModeration(context, ref, user), child: const Text('Yönet')),
                  ]),
                );
              },
            );
          },
        ),
      ),
    ]);
  }
}

Future<void> _showUserModeration(BuildContext context, WidgetRef ref, Map<String, dynamic> user) async {
  final repo = ref.read(moderationRepositoryProvider);
  final userId = (user['id'] ?? '').toString();
  if (userId.isEmpty) {
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheet) => FractionallySizedBox(
      heightFactor: .9,
      child: FutureBuilder<List<dynamic>>(
        future: Future.wait([repo.activeSanctions(userId), repo.recentContent(userId)]),
        builder: (sheet, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final sanctions = snapshot.data?.isNotEmpty == true ? snapshot.data![0] as List<Map<String, dynamic>> : <Map<String, dynamic>>[];
          final content = snapshot.data?.length == 2 ? snapshot.data![1] as List<Map<String, dynamic>> : <Map<String, dynamic>>[];
          final avatar = (user['avatar_url'] ?? '').toString();
          return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 28), children: [
            Row(children: [
              CircleAvatar(radius: 30, backgroundImage: avatar.isEmpty ? null : NetworkImage(avatar), child: avatar.isEmpty ? const Icon(Icons.person_rounded) : null),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text((user['display_name'] ?? user['username'] ?? 'Kullanıcı').toString(), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                Text('@${user['username'] ?? ''} • ${user['app_role'] ?? 'user'}'),
              ])),
            ]),
            const SizedBox(height: 16),
            ModernButton(label: 'Kullanıcıya eylem uygula', icon: Icons.gavel_rounded, expanded: true, onPressed: () => _showSanctionDialog(sheet, repo, userId, 'Topluluk kuralları ihlali')),
            const SizedBox(height: 8),
            ModernButton(label: 'Aktif yaptırımları kaldır', variant: ModernButtonVariant.outlined, icon: Icons.settings_backup_restore_rounded, expanded: true, onPressed: () => _safeAction(sheet, () => repo.revokeSanctions(userId), 'Yaptırımlar kaldırıldı.')),
            const SizedBox(height: 18),
            Text('Aktif yaptırımlar (${sanctions.length})', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            if (sanctions.isEmpty) const Text('Aktif yaptırım yok.') else for (final s in sanctions) ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.policy_outlined), title: Text((s['action'] ?? 'işlem').toString()), subtitle: Text('${s['reason'] ?? ''}${(s['ends_at'] ?? '').toString().isEmpty ? '' : '\nBitiş: ${s['ends_at']}'}')),
            const Divider(height: 30),
            Text('Son içerikler (${content.length})', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            if (content.isEmpty)
              const Text('Yönetilebilecek içerik bulunamadı.')
            else
              for (final item in content) _ModerationContentTile(item: item, onRemove: () async {
                final type = (item['_type'] ?? '').toString();
                final id = (item['id'] ?? '').toString();
                final ok = await _confirm(sheet, 'İçeriği kaldır?', '$type içeriği moderasyon tarafından kaldırılacak.', 'Kaldır');
                if (!sheet.mounted) {
                  return;
                }
                if (ok) {
                  await _safeAction(sheet, () => repo.removeTarget(type, id), 'İçerik kaldırıldı.', onDone: () => invalidateModeratedContent(ref));
                }
              }),
          ]);
        },
      ),
    ),
  );
}

class _ModerationContentTile extends StatelessWidget {
  const _ModerationContentTile({required this.item, required this.onRemove});
  final Map<String, dynamic> item;
  final VoidCallback onRemove;
  @override
  Widget build(BuildContext context) {
    final type = (item['_type'] ?? 'content').toString();
    final text = (item['content'] ?? item['caption'] ?? '').toString();
    final media = (item['media_url'] ?? '').toString();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ModernCard(
        child: Row(children: [
          if (media.isNotEmpty)
            ClipRRect(borderRadius: BorderRadius.circular(10), child: SizedBox(width: 54, height: 54, child: PostMediaView(url: media, mediaType: (item['media_type'] ?? 'auto').toString())))
          else
            Container(width: 54, height: 54, decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(10)), child: const Icon(Icons.notes_rounded)),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(type.toUpperCase(), style: Theme.of(context).textTheme.labelSmall), Text(text.isEmpty ? 'Medya içeriği' : text, maxLines: 2, overflow: TextOverflow.ellipsis)])),
          IconButton(tooltip: 'Moderasyonla kaldır', onPressed: onRemove, icon: Icon(Icons.delete_forever_rounded, color: Theme.of(context).colorScheme.error)),
        ]),
      ),
    );
  }
}

class _ModerationTicketCard extends ConsumerWidget {
  const _ModerationTicketCard({required this.ticket});
  final SupportTicket ticket;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parsed = _parseTicketTarget(ticket.body);
    Future<void> openActions() async {
      final repo = ref.read(moderationRepositoryProvider);
      if (ticket.reportId.isNotEmpty) {
        try {
          final report = await Supabase.instance.client.from('reports').select().eq('id', ticket.reportId).maybeSingle();
          if (report != null) {
            final map = Map<String, dynamic>.from(report);
            final target = await repo.target(map);
            final reporter = await repo.profile(ticket.userId);
            final type = (map['target_type'] ?? '').toString();
            final targetId = (map['target_id'] ?? '').toString();
            final ownerId = (type == 'user' || type == 'profile') ? targetId : (target['user_id'] ?? '').toString();
            final owner = await repo.profile(ownerId);
            if (context.mounted) {
              await _showReportDetail(context, ref, map, target, reporter, owner);
            }
            return;
          }
        } catch (_) {}
      }
      if (parsed.$1.isNotEmpty && parsed.$2.isNotEmpty) {
        final synthetic = <String, dynamic>{
          'id': '',
          'reporter_id': ticket.userId,
          'target_type': parsed.$1,
          'target_id': parsed.$2,
          'reason': ticket.subject,
          'details': ticket.body,
          'status': ticket.status,
        };
        final target = await repo.target(synthetic);
        final reporter = await repo.profile(ticket.userId);
        final ownerId = parsed.$1 == 'user' || parsed.$1 == 'profile' ? parsed.$2 : (target['user_id'] ?? '').toString();
        final owner = await repo.profile(ownerId);
        if (context.mounted) {
          await _showReportDetail(context, ref, synthetic, target, reporter, owner);
        }
        return;
      }
      if (context.mounted) {
        await Navigator.push(context, MaterialPageRoute(builder: (_) => TicketChatScreen(ticket: ticket, staff: true)));
      }
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: ModernCard(
        onTap: openActions,
        child: Row(children: [
          const CircleAvatar(child: Icon(Icons.support_agent_rounded)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(ticket.subject, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 3),
            Text(parsed.$1.isEmpty ? ticket.body : '${parsed.$1} • ${parsed.$2}', maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 4),
            Text(ticketStatus(ticket.status), style: TextStyle(color: Theme.of(context).colorScheme.primary, fontSize: 13, fontWeight: FontWeight.w700)),
          ])),
          IconButton(
            tooltip: 'Destek mesajları',
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TicketChatScreen(ticket: ticket, staff: true))),
            icon: const Icon(Icons.chat_bubble_outline_rounded),
          ),
        ]),
      ),
    );
  }
}

(String, String) _parseTicketTarget(String body) {
  final match = RegExp(r'Hedef:\s*([^•\n]+)\s*•\s*([^\n]+)').firstMatch(body);
  return (match?.group(1)?.trim() ?? '', match?.group(2)?.trim() ?? '');
}

class _TicketsTab extends ConsumerStatefulWidget {
  const _TicketsTab();
  @override
  ConsumerState<_TicketsTab> createState() => _TicketsTabState();
}

class _TicketsTabState extends ConsumerState<_TicketsTab> {
  final selected = <String>{};
  bool busy = false;

  Future<void> _bulk(String action) async {
    if (selected.isEmpty) {
      return;
    }
    setState(() => busy = true);
    try {
      final repo = ref.read(supportRepositoryProvider);
      if (action == 'delete') {
        await repo.bulkDelete(selected.toList());
      } else {
        await repo.bulkStatus(selected.toList(), action);
      }
      selected.clear();
      ref.invalidate(staffTicketsProvider);
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tickets = ref.watch(staffTicketsProvider);
    return Column(children: [
      if (selected.isNotEmpty)
        Material(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('${selected.length} seçili', style: const TextStyle(fontWeight: FontWeight.w700)),
              TextButton.icon(onPressed: busy ? null : () => _bulk('resolved'), icon: const Icon(Icons.done_all_rounded), label: const Text('Çöz')),
              TextButton.icon(onPressed: busy ? null : () => _bulk('dismissed'), icon: const Icon(Icons.block_rounded), label: const Text('Reddet')),
              TextButton.icon(onPressed: busy ? null : () => _bulk('delete'), icon: const Icon(Icons.delete_sweep_rounded), label: const Text('Sil')),
              IconButton(onPressed: () => setState(selected.clear), icon: const Icon(Icons.close_rounded)),
            ]),
          ),
        ),
      Expanded(
        child: tickets.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => _ErrorState(message: e.toString(), onRetry: () => ref.invalidate(staffTicketsProvider)),
          data: (items) => RefreshIndicator(
            onRefresh: () async => ref.invalidate(staffTicketsProvider),
            child: items.isEmpty
                ? ListView(children: const [SizedBox(height: 180), Center(child: Text('Bekleyen destek mesajı yok.'))])
                : ListView.separated(
                    padding: const EdgeInsets.all(14),
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final t = items[i], checked = selected.contains(t.id);
                      return ModernCard(
                        onTap: () => selected.isNotEmpty
                            ? setState(() => checked ? selected.remove(t.id) : selected.add(t.id))
                            : Navigator.push(context, MaterialPageRoute(builder: (_) => TicketChatScreen(ticket: t, staff: true))).then((_) => ref.invalidate(staffTicketsProvider)),
                        child: Row(children: [
                          Checkbox(value: checked, onChanged: (v) => setState(() => v == true ? selected.add(t.id) : selected.remove(t.id))),
                          const SizedBox(width: 8),
                          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t.subject, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)), Text('${t.category} • ${ticketStatus(t.status)}'), Text(t.body, maxLines: 1, overflow: TextOverflow.ellipsis)])),
                          const Icon(Icons.chevron_right_rounded),
                        ]),
                      );
                    },
                  ),
          ),
        ),
      ),
    ]);
  }
}

class _RolesTab extends ConsumerStatefulWidget {
  const _RolesTab();
  @override
  ConsumerState<_RolesTab> createState() => _RolesState();
}

class _RolesState extends ConsumerState<_RolesTab> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final repo = ref.read(moderationRepositoryProvider);
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: repo.users(query),
      builder: (context, snapshot) {
        final users = snapshot.data ?? [];
        return Column(children: [
          Padding(padding: const EdgeInsets.all(14), child: TextField(onSubmitted: (v) => setState(() => query = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Kullanıcı adı veya isim ara…'))),
          Expanded(child: ListView.builder(itemCount: users.length, itemBuilder: (_, i) {
            final user = users[i], role = (user['app_role'] ?? 'user').toString(), avatar = (user['avatar_url'] ?? '').toString();
            return ListTile(
              leading: CircleAvatar(backgroundImage: avatar.isEmpty ? null : NetworkImage(avatar)),
              title: Text((user['display_name'] ?? user['username'] ?? 'Kullanıcı').toString()),
              subtitle: Text('@${user['username'] ?? ''} • $role'),
              trailing: PopupMenuButton<String>(
                onSelected: (value) async { await repo.setRole(user['id'].toString(), value); setState(() {}); },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'user', child: Text('Yetkiyi kaldır')),
                  PopupMenuItem(value: 'moderator', child: Text('Moderatör yap')),
                  PopupMenuItem(value: 'admin', child: Text('Admin yap')),
                ],
              ),
            );
          })),
        ]);
      },
    );
  }
}

Future<void> _showSanctionDialog(BuildContext context, ModerationRepository repo, String userId, String defaultReason) async {
  final reason = TextEditingController(text: defaultReason);
  int minutes = 1440;
  final action = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheet) => StatefulBuilder(builder: (sheet, setState) => Padding(
      padding: EdgeInsets.fromLTRB(16, 4, 16, 16 + MediaQuery.viewInsetsOf(sheet).bottom),
      child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Kullanıcı eylemi', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        const Text('Bu işlem için aktif bir şikâyet bulunması gerekmez.'),
        const SizedBox(height: 14),
        TextField(controller: reason, maxLines: 3, maxLength: 500, decoration: const InputDecoration(labelText: 'Kullanıcıya gösterilecek sebep', alignLabelWithHint: true)),
        const SizedBox(height: 8),
        DropdownButtonFormField<int>(
          initialValue: minutes,
          items: const [
            DropdownMenuItem(value: 60, child: Text('1 saat')),
            DropdownMenuItem(value: 1440, child: Text('1 gün')),
            DropdownMenuItem(value: 4320, child: Text('3 gün')),
            DropdownMenuItem(value: 10080, child: Text('7 gün')),
            DropdownMenuItem(value: 43200, child: Text('30 gün')),
          ],
          onChanged: (v) => setState(() => minutes = v ?? 1440),
          decoration: const InputDecoration(labelText: 'Mute / uzaklaştırma süresi'),
        ),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(onPressed: () => Navigator.pop(sheet, 'warning'), icon: const Icon(Icons.warning_amber_rounded), label: const Text('Uyar')),
          FilledButton.tonalIcon(onPressed: () => Navigator.pop(sheet, 'mute'), icon: const Icon(Icons.volume_off_rounded), label: const Text('Mute')),
          FilledButton.tonalIcon(onPressed: () => Navigator.pop(sheet, 'suspend'), icon: const Icon(Icons.timer_off_outlined), label: const Text('Uzaklaştır')),
          FilledButton.icon(onPressed: () => Navigator.pop(sheet, 'ban'), icon: const Icon(Icons.block_rounded), label: const Text('Kalıcı ban')),
        ]),
      ])),
    )),
  );
  final cleanReason = reason.text.trim().isEmpty ? 'Topluluk kuralları ihlali' : reason.text.trim();
  reason.dispose();
  if (action == null || !context.mounted) {
    return;
  }
  await _safeAction(context, () => repo.sanction(userId, action, cleanReason, minutes: (action == 'mute' || action == 'suspend') ? minutes : null), 'Kullanıcı işlemi uygulandı.');
}

Future<void> _addNote(BuildContext context, ModerationRepository repo, String reportId, String targetUser) async {
  final controller = TextEditingController();
  final note = await showDialog<String>(context: context, builder: (dialog) => AlertDialog(
    title: const Text('Moderasyon notu'),
    content: TextField(controller: controller, autofocus: true, maxLines: 5, maxLength: 4000, decoration: const InputDecoration(hintText: 'Yalnız moderasyon ekibinin göreceği not…')),
    actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Vazgeç')), FilledButton(onPressed: () => Navigator.pop(dialog, controller.text.trim()), child: const Text('Kaydet'))],
  ));
  controller.dispose();
  if (note == null || note.isEmpty || !context.mounted) {
    return;
  }
  await _safeAction(context, () => repo.addNote(reportId, targetUser, note), 'Admin notu kaydedildi.');
}

Future<void> _showHistory(BuildContext context, ModerationRepository repo, String reportId, String targetUser) async {
  final data = await Future.wait([repo.notes(reportId), repo.history(targetUser)]);
  if (!context.mounted) {
    return;
  }
  final notes = data[0], audit = data[1];
  await showModalBottomSheet<void>(context: context, isScrollControlled: true, useSafeArea: true, showDragHandle: true, builder: (sheet) => FractionallySizedBox(
    heightFactor: .72,
    child: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Moderasyon geçmişi', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
      const SizedBox(height: 12),
      if (notes.isEmpty && audit.isEmpty) const _EmptyCard(icon: Icons.history_toggle_off_rounded, title: 'Geçmiş boş', body: 'Bu kullanıcı veya rapor için kayıtlı işlem bulunamadı.'),
      if (notes.isNotEmpty) ...[const Text('Notlar', style: TextStyle(fontWeight: FontWeight.w700)), for (final n in notes) ListTile(leading: const Icon(Icons.sticky_note_2_outlined), title: Text(n['note'].toString()), subtitle: Text((n['created_at'] ?? '').toString()))],
      if (audit.isNotEmpty) ...[const Divider(height: 28), const Text('İşlemler', style: TextStyle(fontWeight: FontWeight.w700)), for (final a in audit) ListTile(leading: const Icon(Icons.admin_panel_settings_outlined), title: Text(a['action'].toString()), subtitle: Text('${a['created_at'] ?? ''} • ${a['details'] ?? ''}'))],
    ]),
  ));
}

Future<void> _safeAction(BuildContext context, Future<void> Function() action, String success, {VoidCallback? onDone}) async {
  try {
    await action();
    onDone?.call();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(success)));
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('İşlem tamamlanamadı: $e')));
    }
  }
}

Future<bool> _confirm(BuildContext context, String title, String body, String action) async =>
    await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Vazgeç')), FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text(action))],
    )) ?? false;

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.icon, required this.title, required this.body});
  final IconData icon;
  final String title, body;
  @override
  Widget build(BuildContext context) => ModernCard(child: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(icon, size: 30), const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(fontWeight: FontWeight.w700)), const SizedBox(height: 4), Text(body)]))])));
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.error_outline_rounded, size: 44), const SizedBox(height: 10), Text(message, textAlign: TextAlign.center), const SizedBox(height: 12), FilledButton.tonal(onPressed: onRetry, child: const Text('Tekrar dene'))])));
}
