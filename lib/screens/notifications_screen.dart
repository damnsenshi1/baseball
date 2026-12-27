import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_update/app_update_service.dart';
import '../core/design/bb.dart';
import '../features/profile/profile_dashboard.dart';
import '../features/social/data/social_repository.dart';
import '../features/social/providers/follow_providers.dart';
import '../features/stories/stories_providers.dart';
import '../features/stories/story_viewer.dart';

enum _Kind { people, matches, app }

const _together = {'like', 'comment_like', 'story_like', 'repost', 'rt'};

_Kind _kindOf(String t) {
  if (t != 'fan_match' && ['match', 'goal', 'kickoff', 'halftime', 'half_time', 'red_card', 'score'].any(t.contains)) return _Kind.matches;
  if (const {'app_update', 'system', 'support_ticket', 'achievement', 'reward', 'moderation', 'moderation_reply', 'sanction', 'warning'}.contains(t)) return _Kind.app;
  return _Kind.people;
}

/// Aynı gönderiye gelen beğeniler tek satırda toplanır.
class _Row {
  _Row(this.first) : items = [first];
  final AppNotification first;
  final List<AppNotification> items;
}

String _sentence(String type, String message) => switch (type) {
      'follow' => 'seni takip etmeye başladı',
      'follow_request' => 'seni takip etmek istiyor',
      'follow_accept' || 'follow_accepted' => 'takip isteğini kabul etti',
      'following_post' => 'yeni bir gönderi paylaştı',
      'following_reel' => 'yeni bir video paylaştı',
      'comment' => 'gönderine yorum yaptı',
      'reply' || 'comment_reply' => 'yorumuna yanıt verdi',
      'comment_like' => 'yorumunu beğendi',
      'story_like' => 'hikâyeni beğendi',
      'story_mention' => 'hikâyesinde senden bahsetti',
      'comment_mention' => 'bir yorumda senden bahsetti',
      'mention' || 'post_mention' || 'reel_mention' => 'senden bahsetti',
      'repost' || 'rt' => 'gönderini yeniden paylaştı',
      'like' => 'gönderini beğendi',
      'collab_invite' => 'seni ortak gönderiye davet etti',
      'collab_accept' => 'ortak gönderi davetini kabul etti',
      'collab_decline' => 'ortak gönderi davetini geri çevirdi',
      'community_invite' => 'seni bir topluluğa davet etti',
      'fan_match' => 'seninle eşleşti',
      _ => message.trim().isEmpty ? 'yeni bir şey yaptı' : message.trim(),
    };

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});
  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsState();
}

class _NotificationsState extends ConsumerState<NotificationsScreen> {
  /// Ekran açılınca hepsi okunmuş sayılır; yeni olanlar bu ziyarette işaretli kalır.
  final _fresh = <String>{};

  void _seen(List<AppNotification> list) {
    final unread = [for (final n in list) if (!n.read) n.id];
    if (unread.every(_fresh.contains)) return;
    _fresh.addAll(unread);
    ref.read(socialRepositoryProvider).markAllRead().then((_) {
      if (mounted) ref.invalidate(notificationsProvider);
    }).catchError((_) {});
  }

  static String _day(DateTime? d) {
    if (d == null) return 'Daha eski';
    final now = DateTime.now(), l = d.toLocal();
    final days = DateTime(now.year, now.month, now.day).difference(DateTime(l.year, l.month, l.day)).inDays;
    return days <= 0 ? 'Bugün' : days == 1 ? 'Dün' : days < 7 ? 'Bu hafta' : 'Daha eski';
  }

  Future<void> _open(AppNotification n) async {
    final t = n.type;
    if (t == 'app_update') {
      final r = ref.read(latestAppReleaseProvider).valueOrNull;
      if (r?.isNewer == true) return startAppUpdate(context, ref, r!);
      context.push('/settings');
    } else if (t == 'follow_request') {
      await showFollowRequests(context);
    } else if (t == 'story_like') {
      final uid = Supabase.instance.client.auth.currentUser?.id;
      final mine = [for (final s in await ref.read(storiesProvider.future).catchError((_) => <Story>[])) if (s.userId == uid) s];
      if (!mounted) return;
      if (mine.isEmpty) return showMessage(context, 'Bu hikâyenin süresi dolmuş.');
      await openStories(context, ref, [mine]);
    } else if (t == 'collab_invite') {
      context.push('/collaborations');
    } else if (t.startsWith('community')) {
      context.push('/communities');
    } else if (t == 'fan_match') {
      context.push('/fan-matches');
    } else if (const {'sanction', 'warning', 'moderation', 'moderation_reply'}.contains(t)) {
      context.push('/support-center');
    } else if (_kindOf(t) == _Kind.matches) {
      context.push('/live-scores');
    } else if (t == 'following_reel' && n.postId.isNotEmpty) {
      context.push('/reels?post=${n.postId}');
    } else if (n.postId.isNotEmpty) {
      context.push('/post/${n.postId}');
    } else if (n.actorId.isNotEmpty) {
      context.push('/user/${n.actorId}');
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: PageHeader(title: 'Bildirimler', actions: [
            PopupMenuButton<String>(
              tooltip: 'Seçenekler',
              icon: const Icon(Icons.more_horiz_rounded),
              onSelected: (v) async {
                if (v == 'settings') {
                  context.push('/settings/notifications');
                } else if (await askConfirm(context, title: 'Bildirimlerin silinsin mi?', yes: 'Sil', danger: true)) {
                  try {
                    await ref.read(socialRepositoryProvider).clearNotifications();
                    ref.invalidate(notificationsProvider);
                  } catch (_) {
                    if (context.mounted) showMessage(context, 'Silinemedi. Tekrar dene.');
                  }
                }
              },
              itemBuilder: (_) => const [PopupMenuItem(value: 'settings', child: Text('Bildirim ayarları')), PopupMenuItem(value: 'clear', child: Text('Hepsini sil'))],
            ),
          ]),
          body: Column(children: [
            const TabBar(tabAlignment: TabAlignment.fill, tabs: [Tab(text: 'Sosyal'), Tab(text: 'Maçlar'), Tab(text: 'BASEBALL')]),
            Expanded(
              child: ref.watch(notificationsProvider).when(
                    skipLoadingOnReload: true,
                    loading: () => const Center(child: CircularProgressIndicator()),
                    error: (_, __) => EmptyNote(text: 'Bildirimler yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(notificationsProvider)),
                    data: (all) {
                      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _seen(all) : null);
                      return TabBarView(children: [
                        _list(all, _Kind.people, 'Beğeni, yorum ve takipler burada görünür.'),
                        _list(all, _Kind.matches, 'Favori takımların oynadığında haberler burada görünür.'),
                        _list(all, _Kind.app, 'Güncellemeler ve hesabınla ilgili bilgiler burada görünür.'),
                      ]);
                    },
                  ),
            ),
          ]),
        ),
      );

  Widget _list(List<AppNotification> all, _Kind kind, String empty) {
    final days = <String, List<_Row>>{};
    final groups = <String, _Row>{};
    for (final n in all) {
      if (_kindOf(n.type) != kind) continue;
      final day = _day(n.createdAt);
      final key = '$day|${n.type}|${n.postId}';
      if (_together.contains(n.type) && groups.containsKey(key)) {
        groups[key]!.items.add(n);
        continue;
      }
      final row = _Row(n);
      if (_together.contains(n.type)) groups[key] = row;
      (days[day] ??= []).add(row);
    }
    return RefreshIndicator(
      onRefresh: () => ref.refresh(notificationsProvider.future),
      child: days.isEmpty
          ? LayoutBuilder(builder: (_, box) => ListView(children: [SizedBox(height: box.maxHeight, child: EmptyNote(title: 'Yeni bir şey yok', text: empty))]))
          : ListView(padding: const EdgeInsets.only(bottom: 24), children: [
              for (final d in days.entries) ...[SectionTitle(d.key, padding: const EdgeInsets.fromLTRB(16, 18, 16, 4)), for (final r in d.value) _tile(r, kind)],
            ]),
    );
  }

  Widget _tile(_Row r, _Kind kind) {
    final c = Theme.of(context).colorScheme;
    final n = r.first;
    final people = {for (final x in r.items) x.actorId: x.actorName}.values.toList();
    final who = people.length == 1 ? people.first : people.length == 2 ? '${people[0]} ve ${people[1]}' : '${people[0]} ve ${people.length - 1} kişi daha';
    final body = kind == _Kind.people ? _sentence(n.type, n.message) : n.message.trim();
    final fresh = r.items.any((x) => _fresh.contains(x.id) || !x.read);
    return Material(
      color: fresh ? c.surfaceContainerLow : c.surface,
      child: InkWell(
        onTap: () => _open(n),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
          child: Row(children: [
            if (kind == _Kind.people)
              Avatar(name: n.actorName, url: n.actorAvatar, size: 46)
            else
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(color: c.tertiaryContainer, shape: BoxShape.circle),
                child: Icon(kind == _Kind.matches ? Icons.scoreboard_outlined : n.type == 'app_update' ? Icons.system_update_alt_rounded : Icons.info_outline_rounded, color: c.onTertiaryContainer),
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  if (kind == _Kind.people) TextSpan(text: '$who ', style: const TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(text: body.isEmpty ? 'Yeni bildirim' : body),
                  TextSpan(text: '  ${shortAgo(n.createdAt)}', style: TextStyle(color: c.onSurfaceVariant)),
                ]),
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(fontSize: 15.5),
              ),
            ),
            if (n.type == 'follow') ...[const SizedBox(width: 10), FollowButton(userId: n.actorId, name: n.actorName, hideWhenFollowing: true)],
            if (n.type == 'follow_request') ...[const SizedBox(width: 10), FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 16)), onPressed: () => _open(n), child: const Text('Yanıtla'))],
          ]),
        ),
      ),
    );
  }
}
