import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/adaptive/adaptive_scaffold.dart';
import '../core/branding/baseball_wordmark.dart';
import '../core/design/bb.dart';
import '../core/system_bars.dart';
import '../features/feed/models/feed_item.dart';
import '../features/feed/providers/feed_providers.dart';
import '../features/feed/widgets/feed_item_card.dart';
import '../features/live_scores/live_scores_screen.dart';
import '../features/live_scores/match_card.dart';
import '../features/profile/profile_dashboard.dart';
import '../features/reels/reels_screen.dart';
import '../features/social/data/messages_repository.dart';
import '../features/social/data/social_repository.dart';
import '../features/stories/stories_providers.dart';
import '../features/stories/story_widgets.dart';
import '../providers/app_settings_provider.dart';
import '../services/free_sports_api.dart' show EspnEvent;

/// 0 ana sayfa, 1 canlı, 2 video, 3 profil.
final homeTabProvider = StateProvider<int>((ref) => 0);

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _opened = <int>{0};
  final _feedKey = GlobalKey<_FeedPageState>();

  @override
  Widget build(BuildContext context) {
    final index = ref.watch(homeTabProvider);
    _opened.add(index);
    final video = index == 2;
    Widget page(int i) => switch (i) {
          0 => FeedPage(key: _feedKey),
          1 => const LiveScoresScreen(embedded: true),
          2 => const ReelsScreen(embedded: true),
          _ => const ProfileDashboard(),
        };
    return PopScope(
      canPop: index == 0,
      onPopInvokedWithResult: (did, _) {
        if (!did) ref.read(homeTabProvider.notifier).state = 0;
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: systemBars(video ? Brightness.dark : Theme.of(context).brightness),
        child: Scaffold(
          backgroundColor: video ? Palet.nightDeep : null,
          // Açılan sekme yerinde kalır; dönünce kaldığı satırdan devam eder.
          // Video sekmesi kapanınca bırakılır ki arkada oynamasın.
          body: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: video ? double.infinity : 720),
              child: IndexedStack(
                index: index,
                children: [
                  for (var i = 0; i < 4; i++) TickerMode(enabled: i == index, child: _opened.contains(i) && (i != 2 || video) ? page(i) : const SizedBox.shrink()),
                ],
              ),
            ),
          ),
          bottomNavigationBar: AppBottomBar(
            index: index,
            dark: video,
            onTap: (i) {
              if (i == index && i == 0) {
                _feedKey.currentState?.toTop();
              } else {
                ref.read(homeTabProvider.notifier).state = i;
              }
            },
            onCreate: () => context.push(video ? '/reels/create' : '/create'),
          ),
        ),
      ),
    );
  }
}

class FeedPage extends ConsumerStatefulWidget {
  const FeedPage({super.key});
  @override
  ConsumerState<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends ConsumerState<FeedPage> {
  final _scroll = ScrollController();
  Timer? _live;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 1600) ref.read(_provider.notifier).loadMore();
    });
    _live = Timer.periodic(const Duration(seconds: 45), (t) {
      if (!mounted || !TickerMode.of(context) || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
      if (ref.read(appSettingsProvider).dataSaver && t.tick % 4 != 0) return;
      ref.invalidate(footballDayProvider(0));
    });
  }

  @override
  void dispose() {
    _live?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  AsyncNotifierProvider<FeedNotifier, List<FeedItem>> get _provider => ref.read(selectedFeedTabProvider) == FeedTab.following ? followingFeedProvider : feedItemsProvider;

  void toTop() {
    if (!_scroll.hasClients) return;
    if (_scroll.offset < 40) {
      _refresh();
    } else {
      _scroll.animateTo(0, duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic);
    }
  }

  Future<void> _refresh() async {
    ref.invalidate(storiesProvider);
    ref.invalidate(footballDayProvider(0));
    ref.invalidate(_provider);
    try {
      await ref.read(_provider.future);
    } catch (_) {
      if (mounted) showMessage(context, 'Akış yenilenemedi. Bağlantını kontrol et.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tab = ref.watch(selectedFeedTabProvider);
    final provider = tab == FeedTab.following ? followingFeedProvider : feedItemsProvider;
    final feed = ref.watch(provider);
    final c = Theme.of(context).colorScheme;
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _refresh,
        edgeOffset: 56,
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverAppBar(
              floating: true,
              snap: true,
              primary: false,
              automaticallyImplyLeading: false,
              titleSpacing: 16,
              toolbarHeight: 60,
              title: BaseballWordmark(height: 34, color: Theme.of(context).brightness == Brightness.dark ? Palet.cream : Palet.navy),
              actions: [
                IconButton(tooltip: 'Keşfet ve ara', onPressed: () => context.push('/search'), icon: const Icon(Icons.search_rounded, size: 27)),
                _Badged(tooltip: 'Mesajlar', icon: Icons.mode_comment_outlined, route: '/messages', count: ref.watch(unreadMessagesProvider).valueOrNull ?? 0),
                _Badged(tooltip: 'Bildirimler', icon: Icons.notifications_none_rounded, route: '/notifications', count: ref.watch(notificationsProvider).valueOrNull?.where((n) => !n.read).length ?? 0),
                const SizedBox(width: 4),
              ],
            ),
            const SliverToBoxAdapter(child: StoryBar()),
            const SliverToBoxAdapter(child: _LivePill()),
            SliverPersistentHeader(
              pinned: true,
              delegate: _Tabs(
                color: c.surface,
                child: Row(children: [
                  for (final (t, label) in const [(FeedTab.forYou, 'Sana özel'), (FeedTab.following, 'Takip')])
                    Expanded(
                      child: Semantics(
                        selected: t == tab,
                        button: true,
                        child: InkWell(
                          onTap: () => ref.read(selectedFeedTabProvider.notifier).state = t,
                          child: Center(
                            widthFactor: 1,
                            child: UnconstrainedBox(child: Container(
                              height: 48,
                              padding: const EdgeInsets.fromLTRB(6, 12, 6, 0),
                              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t == tab ? c.primary : Colors.transparent, width: 3))),
                              child: Text(label, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: t == tab ? c.primary : c.onSurfaceVariant)),
                            )),
                          ),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
            ...feed.when(
              skipLoadingOnRefresh: true,
              skipError: feed.hasValue,
              loading: () => [SliverList.list(children: const [PostSkeleton(), PostSkeleton()])],
              error: (_, __) => [SliverFillRemaining(hasScrollBody: false, child: EmptyNote(text: 'Akış yüklenemedi. Bağlantını kontrol et.', action: 'Tekrar dene', onAction: () => ref.invalidate(provider)))],
              data: (items) => items.isEmpty
                  ? [
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: tab == FeedTab.following
                            ? EmptyNote(title: 'Takip ettiklerin burada', text: 'Sporcuları takip et, gönderileri buraya düşsün.', action: 'Sporcu bul', onAction: () => context.push('/people'))
                            : EmptyNote(title: 'İlk paylaşımı sen yap', text: 'Antrenmanını, maçını ya da bir fotoğrafını paylaş.', action: 'Gönderi paylaş', onAction: () => context.push('/create')),
                      ),
                    ]
                  : [
                      SliverList.builder(itemCount: items.length, itemBuilder: (_, i) => RepaintBoundary(key: ValueKey(items[i].id), child: FeedItemCard(item: items[i]))),
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 28),
                          child: Center(
                            child: ref.read(provider.notifier).atEnd ? Text('Hepsini gördün.', style: Theme.of(context).textTheme.bodySmall) : const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.4)),
                          ),
                        ),
                      ),
                    ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Tabs extends SliverPersistentHeaderDelegate {
  const _Tabs({required this.child, required this.color});
  final Widget child;
  final Color color;
  @override
  double get minExtent => 49;
  @override
  double get maxExtent => 49;
  @override
  Widget build(BuildContext context, double shrink, bool overlaps) => Material(
        color: color,
        child: Container(decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Theme.of(context).colorScheme.outlineVariant))), child: child),
      );
  @override
  bool shouldRebuild(_Tabs old) => true;
}

class _Badged extends StatelessWidget {
  const _Badged({required this.tooltip, required this.icon, required this.route, required this.count});
  final String tooltip, route;
  final IconData icon;
  final int count;
  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: count > 0 ? '$tooltip, $count yeni' : tooltip,
        onPressed: () => context.push(route),
        icon: count > 0 ? Badge(label: Text(count > 99 ? '99+' : '$count'), child: Icon(icon, size: 27)) : Icon(icon, size: 27),
      );
}

/// Şu an oynanan ya da bugünün sıradaki maçı.
class _LivePill extends ConsumerWidget {
  const _LivePill();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final events = ref.watch(footballDayProvider(0)).valueOrNull ?? const <EspnEvent>[];
    final open = [for (final e in events) if (!e.completed) e];
    if (open.isEmpty) return const SizedBox(height: 4);
    open.sort((a, b) {
      if (a.live != b.live) return a.live ? -1 : 1;
      int friendly(EspnEvent e) => e.league.contains('friendly') ? 1 : 0;
      final f = friendly(a) - friendly(b);
      return f != 0 ? f : (a.date ?? DateTime(2100)).compareTo(b.date ?? DateTime(2100));
    });
    final e = open.first;
    final spoiler = ref.watch(appSettingsProvider.select((s) => s.spoilerMode));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: ScorePill(event: e, compact: true, hidden: spoiler && e.live, onTap: () => context.push(matchLocation(e, 'soccer'), extra: e)),
    );
  }
}

/// Akış yüklenirken yer tutan gri düzen.
class PostSkeleton extends StatelessWidget {
  const PostSkeleton({super.key});
  @override
  Widget build(BuildContext context) {
    final f = Theme.of(context).colorScheme.surfaceContainerLow;
    Widget bar(double w) => Container(width: w, height: 13, margin: const EdgeInsets.symmetric(vertical: 4), decoration: BoxDecoration(color: f, borderRadius: BorderRadius.circular(6)));
    return Semantics(
      label: 'Yükleniyor',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.all(16), child: Row(children: [CircleAvatar(radius: 22, backgroundColor: f), const SizedBox(width: 12), Column(crossAxisAlignment: CrossAxisAlignment.start, children: [bar(130), bar(80)])])),
        AspectRatio(aspectRatio: 1.1, child: ColoredBox(color: f)),
        Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [bar(200), bar(260)])),
      ]),
    );
  }
}
