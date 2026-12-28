import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../teams/team_screen.dart' show teamLocation;
import '../../core/design/bb.dart';
import '../../core/social/rich_body.dart';
import '../../core/social/share_sheet.dart' show appDownloadUrl;
import '../../providers/user_provider.dart';
import '../auth/data/account_switcher.dart';
import '../feed/data/posts_repository.dart';
import '../feed/models/feed_item.dart';
import '../feed/widgets/post_actions.dart' show cleanPostText;
import '../feed/widgets/post_media.dart' show showPhotoViewer;
import '../moderation/report_dialog.dart';
import '../privacy/privacy_settings.dart' show PeopleList;
import '../moderation/report_service.dart';
import '../news/news_share_bus.dart';
import '../social/data/social_repository.dart';
import '../social/providers/follow_providers.dart';
import '../stories/stories_providers.dart';
import '../stories/story_widgets.dart';
import '../v23/v23_social_repository.dart';
import 'data/game_repository.dart';
import 'data/profile_repository.dart';
import '../shop/shop_art.dart';
import 'package:share_plus/share_plus.dart';

final foundingFanProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  ref.watch(authScopeProvider);
  try {
    final value = await Supabase.instance.client.rpc('my_founding_fan');
    if (value is Map) return Map<String, dynamic>.from(value);
  } catch (_) {}
  return const {'founder': false};
});

final pendingFollowRequestsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) {
  ref.watch(authScopeProvider);
  return ref.read(socialRepositoryProvider).pendingFollowRequests();
});

typedef _Person = ({Map<String, dynamic>? profile, ProfileStats stats, Follow follow, bool asked, String team});

final _personProvider = FutureProvider.autoDispose.family<_Person, String>((ref, id) async {
  ref.watch(authScopeProvider);
  final social = ref.read(socialRepositoryProvider);
  final mine = Supabase.instance.client.auth.currentUser?.id == id;
  final r = await Future.wait<Object?>([
    ref.read(profileRepositoryProvider).getProfileById(id),
    social.getStats(id),
    mine ? Future.value('none') : social.followState(id),
    mine ? Future.value(false) : social.hasIncomingFollowRequest(id),
    mine ? Future.value('') : Supabase.instance.client.from('user_favorite_teams').select('team').eq('user_id', id).order('created_at', ascending: true).limit(1).then((x) => '${x.firstOrNull?['team'] ?? ''}', onError: (_) => ''),
  ]);
  final follow = switch (r[2]) { 'following' => Follow.following, 'requested' => Follow.requested, _ => Follow.none };
  if (!mine) ref.read(followsProvider.notifier).set(id, follow);
  return (profile: r[0] as Map<String, dynamic>?, stats: r[1]! as ProfileStats, follow: follow, asked: r[3]! as bool, team: r[4]! as String);
});

/// Alt menüdeki kendi profilin.
class ProfileDashboard extends ConsumerWidget {
  const ProfileDashboard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = Supabase.instance.client.auth.currentUser?.id ?? '';
    return id.isEmpty ? const SizedBox.shrink() : ProfileView(key: ValueKey(id), userId: id);
  }
}

class ProfileView extends ConsumerWidget {
  const ProfileView({super.key, required this.userId});
  final String userId;

  bool get _mine => userId == Supabase.instance.client.auth.currentUser?.id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final person = ref.watch(_personProvider(userId));
    final c = Theme.of(context).colorScheme;
    final data = person.valueOrNull;
    if (data == null || data.profile == null) {
      return SafeArea(
        child: Column(children: [
          if (!_mine) const PageHeader(title: 'Profil'),
          Expanded(
            child: person.isLoading
                ? const Center(child: CircularProgressIndicator())
                : data != null
                    ? const EmptyNote(text: 'Bu profil artık yok.')
                    : EmptyNote(text: 'Profil yüklenemedi. Bağlantını kontrol et.', action: 'Tekrar dene', onAction: () => ref.invalidate(_personProvider(userId))),
          ),
        ]),
      );
    }

    // Kendi profilinde düzenleme anında görünsün.
    final me = _mine ? ref.watch(userProfileProvider) : null;
    final p = data.profile!;
    String s(String k) => (p[k] ?? '').toString().trim();
    String pick(String? mine, String other) => me != null && me.id.isNotEmpty ? (mine ?? '') : other;
    final username = pick(me?.username, s('username'));
    final name = pick(me?.displayName, s('display_name')).isEmpty ? username : pick(me?.displayName, s('display_name'));
    final bio = pick(me?.bio, s('bio')) == 'Sporun olduğu her yerde.' ? '' : pick(me?.bio, s('bio'));
    final avatar = pick(me?.avatarUrl, s('avatar_url')), cover = pick(me?.coverUrl, s('cover_url'));
    final card = [
      (label: 'Spor', value: pick(me?.mainSport, s('main_sport'))),
      (label: 'Takım', value: pick(me?.favoriteTeams.firstOrNull, data.team)),
      (label: 'Şehir', value: pick(me?.city, s('city'))),
    ].where((x) => x.value.isNotEmpty).toList();
    final badge = s('team_badge');
    final frame = GameRepository.normalizeFrame(s('avatar_frame'));
    final follow = ref.watch(followsProvider.select((m) => m[userId])) ?? data.follow;
    final canSee = _mine || p['is_private'] != true || follow == Follow.following;
    final stories = _mine ? [for (final x in ref.watch(storiesProvider).valueOrNull ?? const <Story>[]) if (x.userId == userId) x] : ref.watch(userStoriesProvider(userId)).valueOrNull ?? const <Story>[];
    final plus = ref.watch(_plusProvider(userId)).valueOrNull == true;
    final founder = _mine ? ref.watch(foundingFanProvider).valueOrNull : null;

    void refresh() {
      ref.invalidate(_personProvider(userId));
      ref.invalidate(userStoriesProvider(userId));
      ref.invalidate(userPostsProvider(userId));
      ref.invalidate(userRepostsProvider(userId));
      if (_mine) {
        ref.read(userProfileProvider.notifier).load();
        ref
          ..invalidate(myPostsProvider)
          ..invalidate(myBookmarkedPostsProvider)
          ..invalidate(myRepostsProvider)
          ..invalidate(myLikedPostsProvider)
          ..invalidate(pendingFollowRequestsProvider)
          ..invalidate(highlightsProvider)
          ..invalidate(storiesProvider);
      }
    }

    // Kendi sayaçların gönderi/takip sonrası ayrıca tazelenir.
    final stats = (_mine ? ref.watch(profileStatsProvider).valueOrNull : null) ?? data.stats;
    final tabs = <(String, Widget)>[
      ('Gönderiler', _Grid(provider: _mine ? myPostsProvider : userPostsProvider(userId), mine: _mine, empty: 'Henüz gönderi yok.')),
      ('Videolar', _Grid(provider: _mine ? myPostsProvider : userPostsProvider(userId), mine: false, videos: true, empty: 'Henüz video yok.')),
      if (_mine) ('Kaydedilenler', _Grid(provider: myBookmarkedPostsProvider, empty: 'Kaydettiğin gönderiler burada durur, yalnızca sen görürsün.')),
      ('Paylaştıkları', _Grid(provider: _mine ? myRepostsProvider : userRepostsProvider(userId), empty: 'Yeniden paylaşılan gönderi yok.')),
      if (_mine) ('Beğendiklerim', _Grid(provider: myLikedPostsProvider, empty: 'Beğendiğin gönderiler burada durur, yalnızca sen görürsün.')),
    ];
    Widget round(IconData icon, String tip, VoidCallback tap) => Padding(
          padding: const EdgeInsets.all(6),
          child: Material(color: c.surface, shape: const CircleBorder(), clipBehavior: Clip.antiAlias, child: IconButton(tooltip: tip, onPressed: tap, icon: Icon(icon, size: 24))),
        );

    return DefaultTabController(
      length: tabs.length,
      child: RefreshIndicator(
        notificationPredicate: (n) => n.depth == 1 || n.depth == 2,
        onRefresh: () async => refresh(),
        child: NestedScrollView(
          headerSliverBuilder: (context, _) => [
            SliverToBoxAdapter(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  height: 176 + MediaQuery.paddingOf(context).top * .5,
                  child: Stack(clipBehavior: Clip.none, children: [
                    Positioned.fill(bottom: 46, child: ProfileCover(url: cover, theme: s('profile_theme'))),
                    Positioned(
                      top: MediaQuery.paddingOf(context).top,
                      left: 6,
                      right: 6,
                      child: Row(children: [
                        if (!_mine) round(Icons.arrow_back_ios_new_rounded, 'Geri', () => context.canPop() ? context.pop() : context.go('/home')),
                        const Spacer(),
                        if (_mine) ...[
                          round(Icons.qr_code_2_rounded, 'Profil kodun', () => context.push('/qr')),
                          round(Icons.tune_rounded, 'Ayarlar ve araçlar', () => context.push('/settings')),
                        ] else
                          round(Icons.more_horiz_rounded, 'Seçenekler', () => _menu(context, ref, name, p, stats.followsMe)),
                      ]),
                    ),
                    Positioned(
                      left: FramedAvatar.has(frame) ? 4 : 16,
                      bottom: FramedAvatar.has(frame) ? -10 : 0,
                      child: Stack(children: [
                        Builder(builder: (_) {
                          final framed = FramedAvatar.has(frame);
                          final face = StoryAvatar(
                            userId: userId,
                            name: name,
                            url: avatar,
                            frame: frame,
                            animate: true,
                            size: 96,
                            stories: stories,
                            onTap: () => avatar.isNotEmpty ? showPhotoViewer(context, [avatar]) : _mine ? context.push('/profile-edit') : null,
                          );
                          return framed ? face : Container(padding: const EdgeInsets.all(4), decoration: BoxDecoration(shape: BoxShape.circle, color: c.surface), child: face);
                        }),
                        if (_mine)
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: IconButton(
                              tooltip: 'Hikâye ekle',
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                              onPressed: () => context.push('/story/create'),
                              icon: Container(width: 34, height: 34, decoration: BoxDecoration(color: c.primary, shape: BoxShape.circle, border: Border.all(color: c.surface, width: 3)), child: Icon(Icons.add_rounded, size: 22, color: c.onPrimary)),
                            ),
                          ),
                      ]),
                    ),
                    Positioned(
                      right: 16,
                      bottom: 0,
                      child: _mine
                          ? OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size(0, 42)), onPressed: () => context.push('/profile-edit'), child: const Text('Profili düzenle'))
                          : Row(children: [
                              FollowButton(userId: userId, name: name, initial: data.follow, followsMe: stats.followsMe),
                              const SizedBox(width: 8),
                              OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 14)), onPressed: () => context.push('/messages/$userId'), child: const Text('Mesaj')),
                            ]),
                    ),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: display(32, color: c.onSurface)),
                    Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
                      Text('@$username', style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: c.onSurfaceVariant)),
                      if (p['is_private'] == true) Icon(Icons.lock_outline_rounded, size: 17, color: c.onSurfaceVariant, semanticLabel: 'Gizli hesap'),
                      if (BadgeArt.has(badge)) BadgeArt(badge, size: 26),
                      if (plus) _Chip('Plus', color: Palet.navy, on: Palet.cream),
                      if (founder?['founder'] == true) _Chip('Kurucu', color: Palet.cream, on: Palet.navy),
                    ]),
                    const SizedBox(height: 8),
                    if (bio.isNotEmpty)
                      RichBody(bio, collapsedLines: 4)
                    else if (_mine)
                      GestureDetector(onTap: () => context.push('/profile-edit'), child: Text('Kendini kısaca anlat.', style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: c.onSurfaceVariant))),
                    if (data.asked) _RequestBox(userId: userId, onDone: refresh),
                    if (_mine) const _Requests(),
                    const SizedBox(height: 14),
                    if (card.isNotEmpty)
                      Semantics(
                        button: _mine,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: _mine ? () => context.push('/profile-edit') : null,
                          child: Ink(
                            decoration: BoxDecoration(color: Theme.of(context).brightness == Brightness.dark ? Palet.nightCard : Palet.navy, borderRadius: BorderRadius.circular(16)),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                            child: Row(children: [
                              for (final x in card)
                                Expanded(
                                  child: InkWell(
                                    onTap: x.label == 'Takım' ? () => context.push(teamLocation(x.value)) : null,
                                    child: Column(children: [
                                    Text(x.label, style: const TextStyle(fontSize: 14, color: Palet.cream)),
                                    const SizedBox(height: 2),
                                    FittedBox(child: Text(x.value, style: display(24, color: Palet.cream))),
                                  ])),
                                ),
                            ]),
                          ),
                        ),
                      )
                    else if (_mine)
                      SizedBox(width: double.infinity, child: OutlinedButton(onPressed: () => context.push('/profile-edit'), child: const Text('En sevdiğin sporu ekle'))),
                    const SizedBox(height: 14),
                    Row(children: [
                      _Stat(stats.posts, 'Gönderi', null),
                      _Stat(stats.followers, 'Takipçi', canSee ? () => context.push('/connections/$userId/followers') : null),
                      _Stat(stats.following, 'Takip', canSee ? () => context.push('/connections/$userId/following') : null),
                    ]),
                    if (stats.mutualCount > 0) _Mutual(stats),
                    if (canSee) _Highlights(userId: userId, mine: _mine, name: name, avatar: avatar),
                    const SizedBox(height: 6),
                  ]),
                ),
              ]),
            ),
            if (canSee)
              SliverOverlapAbsorber(
                handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
                sliver: SliverPersistentHeader(
                  pinned: true,
                  delegate: _TabHeader(TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [for (final t in tabs) Tab(height: 48, text: t.$1)]), c.surface, MediaQuery.paddingOf(context).top),
                ),
              ),
          ],
          body: canSee
              ? TabBarView(children: [for (final t in tabs) t.$2])
              : const EmptyNote(title: 'Bu hesap gizli', text: 'Gönderilerini görmek için takip isteği gönder.'),
        ),
      ),
    );
  }

  Future<void> _menu(BuildContext context, WidgetRef ref, String name, Map<String, dynamic> p, bool followsMe) async {
    final red = Theme.of(context).colorScheme.error;
    final n = PeopleList.of(ref);
    final hidden = await n.has(PeopleList.stories, userId), restricted = await n.has(PeopleList.restricted, userId);
    if (!context.mounted) return;
    final v = await showModalBottomSheet<String>(
      isScrollControlled: true,
      context: context,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.ios_share_rounded), title: const Text('Profili paylaş'), onTap: () => Navigator.pop(s, 'share')),
          if (followsMe) ListTile(leading: const Icon(Icons.person_remove_outlined), title: const Text('Takipçilerimden çıkar'), subtitle: const Text('Seni takip etmeyi bırakır, haberi olmaz.'), onTap: () => Navigator.pop(s, 'unfollow_me')),
          ListTile(leading: const Icon(Icons.volume_off_outlined), title: const Text('Gönderilerini akışımda gösterme'), onTap: () => Navigator.pop(s, 'mute')),
          ListTile(leading: const Icon(Icons.hide_source_rounded), title: Text(hidden ? 'Hikâyemi göster' : 'Hikâyemi gizle'), subtitle: hidden ? null : const Text('Hikâyelerini görmez, haberi olmaz.'), onTap: () => Navigator.pop(s, 'story')),
          ListTile(leading: const Icon(Icons.front_hand_outlined), title: Text(restricted ? 'Kısıtlamayı kaldır' : 'Kısıtla'), subtitle: restricted ? null : const Text('Yorumunu yalnızca kendisi görür, mesajı isteklere düşer.'), onTap: () => Navigator.pop(s, 'restrict')),
          ListTile(leading: Icon(Icons.block_rounded, color: red), title: Text('Engelle', style: TextStyle(color: red)), onTap: () => Navigator.pop(s, 'block')),
          ListTile(leading: Icon(Icons.flag_outlined, color: red), title: Text('Şikâyet et', style: TextStyle(color: red)), onTap: () => Navigator.pop(s, 'report')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (v == null || !context.mounted) return;
    try {
      switch (v) {
        case 'share':
          await Share.share('$name, BASEBALL\'da: @${p['username']}\nbaseball://user/$userId\nUygulamayı indir: $appDownloadUrl');
        case 'unfollow_me':
          if (!await removeFollower(context, ref, userId)) return;
          ref.invalidate(_personProvider(userId));
          if (context.mounted) showMessage(context, '$name artık seni takip etmiyor.');
        case 'mute':
          await ref.read(v23SocialRepositoryProvider).setUserMuted(userId, true);
          if (context.mounted) showMessage(context, '$name artık akışında görünmeyecek.');
        case 'story':
          await n.set(PeopleList.stories, userId, !hidden);
          if (context.mounted) showMessage(context, hidden ? '$name hikâyelerini yeniden görebilir.' : '$name artık hikâyelerini görmeyecek.');
        case 'restrict':
          await n.set(PeopleList.restricted, userId, !restricted);
          if (context.mounted) showMessage(context, restricted ? 'Kısıtlama kaldırıldı.' : '$name kısıtlandı.');
        case 'block':
          final yes = await showDialog<bool>(
            context: context,
            builder: (d) => AlertDialog(
              title: Text('$name engellensin mi?'),
              content: const Text('Birbirinizin gönderilerini göremez, mesajlaşamazsınız. Takip de biter.'),
              actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Vazgeç')), TextButton(style: TextButton.styleFrom(foregroundColor: red), onPressed: () => Navigator.pop(d, true), child: const Text('Engelle'))],
            ),
          );
          if (yes != true) return;
          await ref.read(socialRepositoryProvider).blockUser(userId);
          ref.read(followsProvider.notifier).set(userId, Follow.none);
          if (context.mounted) {
            showMessage(context, '$name engellendi.');
            context.canPop() ? context.pop() : context.go('/home');
          }
        case 'report':
          final r = await showReportDialog(context, target: 'Profil', reasons: const ['Sahte hesap', 'Taciz ya da hakaret', 'Uygunsuz içerik', 'Başkasını taklit ediyor', 'Diğer']);
          if (r == null) return;
          final id = await ReportService().submit(targetType: 'user', targetId: userId, reason: r.reason, details: r.details, snapshot: p);
          if (context.mounted) showMessage(context, id != null ? 'Şikâyetin alındı. Destek bölümünden takip edebilirsin.' : 'Şikâyet gönderilemedi. Tekrar dene.');
      }
    } catch (_) {
      if (context.mounted) showMessage(context, 'İşlem tamamlanamadı. Bağlantını kontrol et.');
    }
  }
}

/// Profil kapağı: fotoğraf ya da seçilen renk.
class ProfileCover extends StatelessWidget {
  const ProfileCover({super.key, this.url = '', required this.theme});
  final String url, theme;
  @override
  Widget build(BuildContext context) {
    final code = GameRepository.normalizeTheme(theme);
    final fallback = CoverArt.has(code) ? CoverArt(code) : const ColoredBox(color: Palet.cream, child: ClipRect(child: CustomPaint(size: Size.infinite, painter: StitchPainter(corner: true))));
    return url.isEmpty ? fallback : CachedNetworkImage(imageUrl: url, width: double.infinity, fit: BoxFit.cover, placeholder: (_, __) => const ColoredBox(color: Palet.cream), errorWidget: (_, __, ___) => fallback);
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.text, {required this.color, required this.on});
  final String text;
  final Color color, on;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
        child: Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: on)),
      );
}

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label, this.onTap);
  final int value;
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Column(children: [
              Text(compactCount(value), style: display(27, color: Theme.of(context).colorScheme.onSurface, height: 1.05)),
              Text(label, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ]),
          ),
        ),
      );
}

class _TabHeader extends SliverPersistentHeaderDelegate {
  const _TabHeader(this.bar, this.color, this.inset);
  final TabBar bar;
  final Color color;

  /// Yukarı yapışınca saat ve pil simgelerinin altında kalmasın.
  final double inset;
  @override
  double get minExtent => 49 + inset;
  @override
  double get maxExtent => 49 + inset;
  @override
  Widget build(BuildContext context, double shrink, bool overlaps) => Material(color: color, child: Align(alignment: Alignment.bottomCenter, child: SizedBox(height: 49, child: bar)));
  @override
  bool shouldRebuild(_TabHeader old) => true;
}

/// Gönderiler üçlü ızgarada; yazılı olanlar kendi karesinde okunur.
class _Grid extends ConsumerWidget {
  const _Grid({required this.provider, required this.empty, this.videos = false, this.mine = false});
  final ProviderListenable<AsyncValue<List<FeedItem>>> provider;
  final String empty;
  final bool videos, mine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(provider);
    final c = Theme.of(context).colorScheme;
    return Builder(
      builder: (context) => CustomScrollView(slivers: [
        SliverOverlapInjector(handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context)),
        ...value.when(
          skipLoadingOnRefresh: true,
          loading: () => const [SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())))],
          error: (_, __) => const [SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(36), child: Text('Yüklenemedi. Yenilemek için aşağı çek.', textAlign: TextAlign.center)))],
          data: (all) {
            final items = [for (final x in all) if (!videos || x.isVideo) x]..sort((a, b) => a.isPinned == b.isPinned ? 0 : (a.isPinned ? -1 : 1));
            if (items.isEmpty) {
              return [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(32, 40, 32, 32),
                    child: Column(children: [
                      Text(mine ? 'İlk antrenmanını ya da maçını paylaş, profilin burada dolsun.' : empty, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
                      if (mine) ...[const SizedBox(height: 16), FilledButton(onPressed: () => context.push('/create'), child: const Text('İlk gönderini paylaş'))],
                    ]),
                  ),
                ),
              ];
            }
            return [
              SliverPadding(
                padding: const EdgeInsets.only(top: 2, bottom: 24),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 2, crossAxisSpacing: 2, childAspectRatio: videos ? .62 : .85),
                  itemCount: items.length,
                  itemBuilder: (_, i) => PostCell(item: items[i], color: c.surfaceContainerLow, onTap: () => context.push(videos ? '/reels?post=${items[i].id}' : '/post/${items[i].id}')),
                ),
              ),
            ];
          },
        ),
      ]),
    );
  }
}

class PostCell extends StatelessWidget {
  const PostCell({super.key, required this.item, required this.color, required this.onTap});
  final FeedItem item;
  final Color color;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final news = NewsShareDraft.decode(item.body);
    final image = item.isVideo ? item.coverUrl : item.mediaUrls.isNotEmpty ? item.mediaUrls.first : news?.imageUrl ?? '';
    final text = cleanPostText(item.body).isNotEmpty ? cleanPostText(item.body) : news?.title ?? item.pollQuestion;
    const shadow = [Shadow(color: Colors.black54, blurRadius: 6)];
    return Semantics(
      button: true,
      label: '${item.isVideo ? 'Video' : 'Gönderi'}: ${text.isEmpty ? item.timeLabel : text}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Stack(fit: StackFit.expand, children: [
          if (image.isNotEmpty)
            CachedNetworkImage(imageUrl: image, fit: BoxFit.cover, memCacheWidth: 420, placeholder: (_, __) => ColoredBox(color: color), errorWidget: (_, __, ___) => ColoredBox(color: color))
          else if (item.isVideo)
            const ColoredBox(color: Palet.navy)
          else
            Container(color: color, padding: const EdgeInsets.all(10), child: Text(text.isEmpty && item.match != null ? '${item.match!['home']} – ${item.match!['away']}' : text, maxLines: 6, overflow: TextOverflow.fade, style: const TextStyle(fontSize: 14, height: 1.3, fontWeight: FontWeight.w600))),
          Positioned(
            right: 6,
            top: 6,
            child: Row(children: [
              if (item.isPinned) const Icon(Icons.push_pin_rounded, color: Colors.white, size: 17, shadows: shadow),
              if (item.isVideo) const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 22, shadows: shadow),
              if (item.mediaUrls.length > 1) const Icon(Icons.filter_none_rounded, color: Colors.white, size: 17, shadows: shadow),
            ]),
          ),
        ]),
      ),
    );
  }
}

final _plusProvider = FutureProvider.autoDispose.family<bool, String>((ref, id) async => await Supabase.instance.client.rpc('is_plus', params: {'p_user': id}) == true);

/// "Ayşe, Barış ve 3 kişi daha takip ediyor".
class _Mutual extends StatelessWidget {
  const _Mutual(this.stats);
  final ProfileStats stats;
  @override
  Widget build(BuildContext context) {
    final list = stats.mutual, rest = stats.mutualCount - list.take(2).length;
    final names = list.take(2).map((x) => x.name).join(', ');
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(children: [
        SizedBox(
          width: 26 + (list.length - 1) * 16,
          height: 26,
          child: Stack(children: [for (final (i, x) in list.indexed) Positioned(left: i * 16, child: Avatar(name: x.name, url: x.avatar, size: 26))]),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(rest > 0 ? '$names ve $rest kişi daha takip ediyor' : '$names takip ediyor', maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyMedium)),
      ]),
    );
  }
}

/// Profilde kalan hikâye albümleri; kapakta hikâyenin kendisi görünür.
class _Highlights extends ConsumerWidget {
  const _Highlights({required this.userId, required this.mine, required this.name, required this.avatar});
  final String userId, name, avatar;
  final bool mine;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(mine ? highlightsProvider : userHighlightsProvider(userId)).valueOrNull ?? const <Map<String, dynamic>>[];
    // Başkasının albümünde görebileceğin hikâye yoksa albüm de çıkmaz.
    final list = [for (final h in all) if (mine || h['preview'] is Map) h];
    if (list.isEmpty) return const SizedBox.shrink();
    final c = Theme.of(context).colorScheme;
    final who = {'display_name': name, 'avatar_url': avatar};
    Future<void> open(Map<String, dynamic> h) async {
      final rows = await ref.read(v23SocialRepositoryProvider).highlightStoryRows('${h['id']}');
      if (!context.mounted) return;
      if (rows.isEmpty) return mine ? context.push<void>('/highlights').then((_) {}) : showMessage(context, 'Bu albüm açılamadı. Tekrar dene.');
      await openStories(context, ref, [[for (final r in rows) Story.fromRow(r, who)]]);
    }

    const w = 92.0, h = 138.0;
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
    return SizedBox(
      height: h + 16,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsets.only(top: 16),
        itemCount: list.length + (mine ? 1 : 0),
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (_, i) {
          if (i == list.length) {
            return Semantics(
              button: true,
              label: 'Yeni öne çıkan',
              excludeSemantics: true,
              child: Material(
                color: c.surfaceContainerLow,
                shape: shape,
                clipBehavior: Clip.antiAlias,
                child: InkWell(onTap: () => context.push('/highlights'), child: SizedBox(width: w, height: h, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.add_rounded, size: 32, color: c.primary), const SizedBox(height: 4), Text('Yeni', style: Theme.of(context).textTheme.labelLarge)]))),
              ),
            );
          }
          final x = list[i], first = x['preview'], count = (x['count'] as num?)?.toInt() ?? 0;
          return Semantics(
            button: true,
            label: '${x['title']}, $count hikâye',
            excludeSemantics: true,
            child: Material(
              color: Palet.navy,
              shape: shape,
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                width: w,
                height: h,
                child: Stack(fit: StackFit.expand, children: [
                  if (first is Map) StoryThumb(Story.fromRow(Map<String, dynamic>.from(first), who)),
                  const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: [.42, .72], colors: [Color(0x0000264C), Color(0xF200264C)]))),
                  Positioned(left: 10, right: 8, bottom: 9, child: Text('${x['title']}', maxLines: 2, overflow: TextOverflow.ellipsis, textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15), style: display(18, color: Colors.white, height: 1.05))),
                  Material(type: MaterialType.transparency, child: InkWell(onTap: () => open(x), onLongPress: mine ? () => context.push('/highlights') : null)),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Profiline girdiğin kişi sana istek göndermişse.
class _RequestBox extends ConsumerWidget {
  const _RequestBox({required this.userId, required this.onDone});
  final String userId;
  final VoidCallback onDone;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> answer(bool yes) async {
      try {
        await ref.read(socialRepositoryProvider).resolveFollowRequestFrom(userId, yes);
        ref.invalidate(pendingFollowRequestsProvider);
        ref.invalidate(profileStatsProvider);
        onDone();
        if (context.mounted) showMessage(context, yes ? 'Artık seni takip ediyor.' : 'İstek reddedildi.');
      } catch (_) {
        if (context.mounted) showMessage(context, 'İşlem tamamlanamadı. Tekrar dene.');
      }
    }

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Theme.of(context).colorScheme.tertiaryContainer, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Seni takip etmek istiyor', style: Theme.of(context).textTheme.titleMedium?.copyWith(color: Theme.of(context).colorScheme.onTertiaryContainer)),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: () => answer(false), child: const Text('Reddet'))),
          const SizedBox(width: 10),
          Expanded(child: FilledButton(onPressed: () => answer(true), child: const Text('Kabul et'))),
        ]),
      ]),
    );
  }
}

class _Requests extends ConsumerWidget {
  const _Requests();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(pendingFollowRequestsProvider).valueOrNull?.length ?? 0;
    if (n == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: SizedBox(width: double.infinity, child: FilledButton(onPressed: () => showFollowRequests(context), child: Text(n == 1 ? '1 takip isteği' : '$n takip isteği'))),
    );
  }
}

Future<void> showFollowRequests(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .62,
          child: Consumer(builder: (context, ref, _) {
            Future<void> answer(String id, bool yes) async {
              try {
                await ref.read(socialRepositoryProvider).resolveFollowRequestFrom(id, yes);
                ref.invalidate(profileStatsProvider);
              } catch (_) {
                if (context.mounted) showMessage(context, 'İşlem tamamlanamadı. Tekrar dene.');
              }
              ref.invalidate(pendingFollowRequestsProvider);
            }

            return Column(children: [
              Text('Takip istekleri', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Expanded(
                child: ref.watch(pendingFollowRequestsProvider).when(
                      loading: () => const Center(child: CircularProgressIndicator()),
                      error: (_, __) => EmptyNote(text: 'İstekler yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(pendingFollowRequestsProvider)),
                      data: (items) => items.isEmpty
                          ? const EmptyNote(text: 'Bekleyen istek yok.')
                          : ListView.builder(
                              itemCount: items.length,
                              itemBuilder: (_, i) {
                                final r = items[i];
                                final id = '${r['requester_id']}', user = '${r['username'] ?? ''}';
                                final name = '${r['display_name'] ?? ''}'.isEmpty ? user : '${r['display_name']}';
                                return Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
                                  child: Row(children: [
                                    Avatar(name: name, url: '${r['avatar_url'] ?? ''}', size: 46, onTap: () => context.push('/user/$id')),
                                    const SizedBox(width: 12),
                                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall), Text('@$user', maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall)])),
                                    IconButton(tooltip: 'Reddet', onPressed: () => answer(id, false), icon: const Icon(Icons.close_rounded)),
                                    FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(0, 40)), onPressed: () => answer(id, true), child: const Text('Kabul et')),
                                  ]),
                                );
                              },
                            ),
                    ),
              ),
            ]);
          }),
        ),
      ),
    );
