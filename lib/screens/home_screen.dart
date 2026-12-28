import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/adaptive/adaptive_scaffold.dart';
import '../core/branding/baseball_wordmark.dart';
import '../core/design/bb.dart';
import '../core/media/upload_queue.dart';
import '../core/system_bars.dart';
import '../features/feed/models/feed_item.dart';
import '../features/feed/providers/feed_providers.dart';
import '../features/feed/widgets/feed_item_card.dart';
import '../features/live_scores/live_scores_screen.dart';
import '../features/news/news_screens.dart';
import '../features/news/rss_news.dart';
import '../features/shared/models/sport_category.dart';
import '../features/live_scores/match_card.dart';
import '../features/profile/profile_dashboard.dart';
import '../features/reels/reels_screen.dart';
import '../features/social/data/messages_repository.dart';
import '../features/social/data/social_repository.dart';
import '../features/stories/stories_providers.dart';
import '../features/stories/story_widgets.dart';
import '../providers/app_settings_provider.dart';
import '../services/free_sports_api.dart' show EspnEvent, FreeSportsApi;
import '../features/monetization/monetization.dart';
import 'global_search_screen.dart';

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
          bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [const UploadStrip(), AppBottomBar(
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
          )]),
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
      if (ref.read(selectedFeedTabProvider) != FeedTab.news && _scroll.position.extentAfter < 1600) ref.read(_provider.notifier).loadMore();
    });
    _live = Timer.periodic(const Duration(seconds: 10), (t) {
      if (!mounted || !TickerMode.of(context) || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
      final saver = ref.read(appSettingsProvider).dataSaver;
      if (!saver || t.tick % 3 == 0) FreeSportsApi.refreshLive();
      if (t.tick % (saver ? 18 : 6) == 0) ref.invalidate(footballDayProvider(0));
    });
  }

  @override
  void dispose() {
    _live?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  AsyncNotifierProvider<FeedNotifier, List<FeedItem>> get _provider => _of(ref.read(selectedFeedTabProvider), ref.read(selectedSportProvider));
  static AsyncNotifierProvider<FeedNotifier, List<FeedItem>> _of(FeedTab tab, SportCategory sport) =>
      tab == FeedTab.following ? followingFeedProvider : sport == SportCategory.all ? feedItemsProvider : sportFeedProvider;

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
    final news = ref.read(selectedFeedTabProvider) == FeedTab.news;
    news ? ref.invalidate(rssNewsProvider) : ref.invalidate(_provider);
    try {
      await (news ? ref.read(rssNewsProvider.future) : ref.read(_provider.future));
    } catch (_) {
      if (mounted) showMessage(context, 'Akış yenilenemedi. Bağlantını kontrol et.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tab = ref.watch(selectedFeedTabProvider);
    final sport = ref.watch(selectedSportProvider);
    final provider = _of(tab, sport);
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
            const SliverToBoxAdapter(child: _Places()),
            const SliverToBoxAdapter(child: _TodayMatches()),
            SliverPersistentHeader(
              pinned: true,
              delegate: _Tabs(
                color: c.surface,
                child: Row(children: [
                  for (final (t, label) in const [(FeedTab.forYou, 'Sana özel'), (FeedTab.following, 'Takip'), (FeedTab.news, 'Gündem')])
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
            if (tab == FeedTab.forYou) const SliverToBoxAdapter(child: _SportChips()),
            if (tab == FeedTab.news) const _News() else ...feed.when(
              skipLoadingOnRefresh: true,
              skipError: feed.hasValue,
              loading: () => [SliverList.list(children: const [PostSkeleton(), PostSkeleton()])],
              error: (_, __) => [SliverFillRemaining(hasScrollBody: false, child: EmptyNote(text: 'Akış yüklenemedi. Bağlantını kontrol et.', action: 'Tekrar dene', onAction: () => ref.invalidate(provider)))],
              data: (posts) {
                final ads = watchSponsors(ref, 'akis'), items = withSponsors(posts, ads, ref.watch(monetizationProvider).valueOrNull?.every ?? 8);
                return items.isEmpty
                  ? [
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: tab == FeedTab.following
                            ? EmptyNote(title: 'Takip ettiklerin burada', text: 'İnsanları takip et, gönderileri buraya düşsün.', action: 'Kişi bul', onAction: () => context.push('/people'))
                            : sport != SportCategory.all
                                ? EmptyNote(text: '${sport.title} için henüz gönderi yok.', action: 'İlkini paylaş', onAction: () => context.push('/create'))
                                : EmptyNote(title: 'İlk paylaşımı sen yap', text: 'Antrenmanını, maçını ya da bir fotoğrafını paylaş.', action: 'Gönderi paylaş', onAction: () => context.push('/create')),
                      ),
                      if (ads.isNotEmpty) SliverToBoxAdapter(child: SponsorCard(ads.first, key: ValueKey('reklam-${ads.first.id}'))),
                    ]
                  : [
                      SliverList.builder(itemCount: items.length, itemBuilder: (_, i) => switch (items[i]) {
                        final Sponsor s => SponsorCard(s, key: ValueKey('reklam-${s.id}')),
                        final FeedItem x => RepaintBoundary(key: ValueKey(x.id), child: FeedItemCard(item: x)),
                        _ => const SizedBox.shrink(),
                      }),
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 28),
                          child: Center(
                            child: ref.read(provider.notifier).atEnd ? Text('Hepsini gördün.', style: Theme.of(context).textTheme.bodySmall) : const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.4)),
                          ),
                        ),
                      ),
                    ];
              },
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

/// Yana kayan düğme şeridi; yazı büyüyünce yüksekliği de büyür.
Widget _strip(BuildContext context, List<Widget> children, {double height = 48}) => SizedBox(
      height: MediaQuery.textScalerOf(context).scale(height).clamp(height, height * 1.3),
      child: ListView.separated(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), itemCount: children.length, separatorBuilder: (_, __) => const SizedBox(width: 8), itemBuilder: (_, i) => Center(child: children[i])),
    );

/// Uygulamanın bölümlerine kısayollar.
class _Places extends StatelessWidget {
  const _Places();
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: _strip(context, [
        ActionChip(
          avatar: Icon(Icons.explore_outlined, size: 20, color: c.onPrimary),
          label: Text('Keşfet', style: TextStyle(color: c.onPrimary)),
          backgroundColor: c.primary,
          onPressed: () => context.push('/search'),
        ),
        for (final p in appPlaces) ActionChip(avatar: Icon(p.$2, size: 20, color: c.primary), label: Text(p.$1), onPressed: () => context.push(p.$3)),
      ]),
    );
  }
}

/// Bugünün maçları: önce oynananlar, sonra sıradakiler, en son bitenler.
class _TodayMatches extends ConsumerWidget {
  const _TodayMatches();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final events = [...?ref.watch(footballDayProvider(0)).valueOrNull];
    if (events.isEmpty) return const SizedBox(height: 4);
    int rank(EspnEvent e) => (e.live ? 0 : e.completed ? 4 : 2) + (e.league.contains('friendly') ? 1 : 0);
    events.sort((a, b) {
      final r = rank(a) - rank(b);
      return r != 0 ? r : (a.date ?? DateTime(2100)).compareTo(b.date ?? DateTime(2100));
    });
    final spoiler = ref.watch(appSettingsProvider.select((s) => s.spoilerMode));
    final width = (MediaQuery.sizeOf(context).width - 32).clamp(0.0, 420.0);
    final many = events.length > 1;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _strip(context, height: 54, [
        for (final e in events.take(10))
          SizedBox(width: many ? width * .93 : width, child: ScorePill(event: e, compact: true, hidden: spoiler && (e.live || e.completed), onTap: () => context.push(matchLocation(e, 'soccer'), extra: e))),
        if (many) ActionChip(label: const Text('Bütün maçlar'), onPressed: () => ref.read(homeTabProvider.notifier).state = 1),
      ]),
    );
  }
}

/// Akışı spor dalına göre süzer.
class _SportChips extends ConsumerWidget {
  const _SportChips();
  static const _main = [
    SportCategory.all, SportCategory.futbol, SportCategory.basketbol, SportCategory.voleybol, SportCategory.baseball, SportCategory.tenis, SportCategory.fitness, SportCategory.atletizm,
    SportCategory.yuzme, SportCategory.bisiklet, SportCategory.dovusSporlari, SportCategory.ufc, SportCategory.kickboks, SportCategory.f1, SportCategory.motorSporlari, SportCategory.esports, //
  ];
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(selectedSportProvider);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: _strip(context, [for (final s in _main) ChoiceChip(label: Text(s.title), selected: s == now, onSelected: (_) => ref.read(selectedSportProvider.notifier).state = s)]),
    );
  }
}

/// Gündem sekmesi: konuşulan etiketler ve spor haberleri.
class _News extends ConsumerStatefulWidget {
  const _News();
  @override
  ConsumerState<_News> createState() => _NewsState();
}

class _NewsState extends ConsumerState<_News> {
  String _sport = newsSports.first;

  @override
  Widget build(BuildContext context) {
    final tags = ref.watch(popularTagsProvider).valueOrNull ?? const <String>[];
    return ref.watch(rssNewsProvider).when(
          skipLoadingOnRefresh: true,
          loading: () => SliverList.list(children: const [PostSkeleton(), PostSkeleton()]),
          error: (_, __) => SliverFillRemaining(hasScrollBody: false, child: EmptyNote(text: 'Haberler yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(rssNewsProvider))),
          data: (all) {
            final has = {for (final n in all) n.category};
            final list = [for (final n in all) if (_sport == newsSports.first || n.category == _sport) n];
            return SliverMainAxisGroup(slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: _strip(context, [
                    for (final s in newsSports)
                      if (s == newsSports.first || has.contains(s)) ChoiceChip(label: Text(s), selected: s == _sport, onSelected: (_) => setState(() => _sport = s)),
                  ]),
                ),
              ),
              if (tags.isNotEmpty) SliverToBoxAdapter(child: _strip(context, [for (final t in tags) ActionChip(label: Text('#$t'), onPressed: () => context.push('/topic/${Uri.encodeComponent(t)}'))])),
              if (list.isEmpty)
                SliverFillRemaining(hasScrollBody: false, child: EmptyNote(text: 'Haber kaynaklarına ulaşılamadı.', action: 'Yenile', onAction: () => ref.invalidate(rssNewsProvider)))
              else
                SliverPadding(
                  padding: const EdgeInsets.only(bottom: 28),
                  sliver: SliverList.builder(itemCount: list.length, itemBuilder: (_, i) => i == 0 && list[i].imageUrl.isNotEmpty ? NewsLead(list[i]) : NewsTile(list[i])),
                ),
            ]);
          },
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
