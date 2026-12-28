import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/stories/story_widgets.dart';
import '../core/design/bb.dart';
import '../core/session/user_prefs.dart';
import '../features/auth/data/account_switcher.dart';
import '../features/feed/data/posts_repository.dart';
import '../features/feed/models/feed_item.dart';
import '../features/feed/providers/feed_providers.dart';
import '../features/feed/widgets/feed_item_card.dart';
import '../features/news/rss_news.dart';
import '../features/profile/profile_dashboard.dart';
import '../features/social/data/social_repository.dart';
import '../features/social/providers/follow_providers.dart';
import 'social_screens.dart';

final suggestedPeopleProvider = FutureProvider.autoDispose<List<SocialUser>>((ref) {
  ref.watch(authScopeProvider);
  return ref.read(socialRepositoryProvider).suggestions();
});
final popularTagsProvider = FutureProvider.autoDispose<List<String>>((ref) => ref.read(socialRepositoryProvider).popularTags());

/// Uygulamanın bütün bölümleri. Ana sayfadaki kısayol şeridi de bunu kullanır.
const appPlaces = [
  ('Haberler', Icons.newspaper_rounded, '/news-hub'),
  ('Topluluklar', Icons.groups_outlined, '/communities'),
  ('Oyunlar', Icons.sports_esports_outlined, '/game'),
  ('Mağaza', Icons.storefront_outlined, '/store'),
  ('Antrenman', Icons.fitness_center_rounded, '/fitness'),
  ('Tanış', Icons.handshake_outlined, '/fan-match'),
  ('Yayın odası', Icons.live_tv_rounded, '/broadcast-room'),
  ('Maçlar', Icons.scoreboard_outlined, '/sports-calendar'),
  ('Görevler', Icons.task_alt_rounded, '/daily-quests'),
  ('Başarılar', Icons.emoji_events_outlined, '/achievements'),
  ('Kültür', Icons.menu_book_rounded, '/sport-culture'),
  ('Yardımcı', Icons.help_outline_rounded, '/ai-assistant'),
];

/// Keşfet: arama, bölümler, sporcu önerileri, gündem ve paylaşımlar.
class GlobalSearchScreen extends ConsumerStatefulWidget {
  const GlobalSearchScreen({super.key});
  @override
  ConsumerState<GlobalSearchScreen> createState() => _GlobalSearchState();
}

class _GlobalSearchState extends ConsumerState<GlobalSearchScreen> {
  final _c = TextEditingController(), _focus = FocusNode();
  Timer? _wait;
  String _q = '';
  bool _typing = false;
  List<String> _recent = const [];
  Future<(List<SocialUser>, List<FeedItem>)>? _found;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() => _typing = _focus.hasFocus || _q.isNotEmpty));
    UserPrefs.getString('recent_searches').then((v) {
      if (mounted && v != null && v.isNotEmpty) setState(() => _recent = v.split('\n'));
    });
  }

  @override
  void dispose() {
    _wait?.cancel();
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed(String v) {
    _wait?.cancel();
    _q = v.trim();
    if (_q.length < 2) {
      setState(() => _found = null);
    } else {
      _wait = Timer(const Duration(milliseconds: 350), _search);
      setState(() {});
    }
  }

  void _search() {
    final q = _q;
    setState(() {_found = (ref.read(socialRepositoryProvider).searchUsers(q), ref.read(postsRepositoryProvider).searchPosts(q)).wait;});
  }

  void _saveRecent([List<String>? list]) {
    if (list == null && _q.length < 2) return;
    setState(() => _recent = list ?? [_q, ..._recent.where((x) => x != _q)].take(8).toList());
    UserPrefs.setString('recent_searches', _recent.join('\n'));
  }

  void _use(String text) {
    _c.text = text;
    _changed(text);
  }

  void _close() {
    _c.clear();
    _changed('');
    _focus.unfocus();
    setState(() => _typing = false);
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_typing,
        onPopInvokedWithResult: (done, _) => done ? null : _close(),
        child: Scaffold(
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(66),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 6, 16, 6),
                child: Row(children: [
                  IconButton(tooltip: 'Geri', onPressed: () => _typing ? _close() : Navigator.maybePop(context), icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 22)),
                  Expanded(
                    child: TextField(
                      controller: _c,
                      focusNode: _focus,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: 'Kişi, gönderi ya da konu',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _c.text.isEmpty ? null : IconButton(tooltip: 'Temizle', onPressed: () => _use(''), icon: const Icon(Icons.close_rounded)),
                      ),
                      onChanged: _changed,
                      onSubmitted: (_) => _saveRecent(),
                    ),
                  ),
                ]),
              ),
            ),
          ),
          body: !_typing ? const _Discover() : _q.length < 2 ? _history() : _results(),
        ),
      );

  Widget _history() => ListView(children: [
        if (_recent.isNotEmpty) SectionTitle('Son aramalar', action: 'Temizle', onAction: () => _saveRecent(const [])),
        for (final r in _recent) ListTile(leading: const Icon(Icons.history_rounded), title: Text(r, maxLines: 1, overflow: TextOverflow.ellipsis), onTap: () => _use(r)),
      ]);

  Widget _results() => FutureBuilder(
        future: _found,
        builder: (_, s) {
          if (_found == null || s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (s.hasError) return EmptyNote(text: 'Arama yapılamadı. Bağlantını kontrol et.', action: 'Tekrar dene', onAction: _search);
          final (people, posts) = s.data!;
          if (people.isEmpty && posts.isEmpty) return EmptyNote(title: 'Sonuç yok', text: '“$_q” ile ilgili biri ya da gönderi bulunamadı.');
          return DefaultTabController(
            key: ValueKey(_q),
            length: 2,
            initialIndex: people.isEmpty ? 1 : 0,
            child: Column(children: [
              TabBar(tabAlignment: TabAlignment.fill, tabs: [Tab(text: 'Kişiler (${people.length})'), Tab(text: 'Gönderiler (${posts.length})')]),
              Expanded(
                child: NotificationListener<ScrollStartNotification>(
                  onNotification: (_) {
                    if (_focus.hasFocus) _saveRecent();
                    _focus.unfocus();
                    return false;
                  },
                  child: TabBarView(children: [
                    people.isEmpty ? const EmptyNote(text: 'Bu adda biri yok.') : ListView(children: [for (final u in people) PersonTile(user: u)]),
                    posts.isEmpty ? const EmptyNote(text: 'Bu sözü içeren gönderi yok.') : ListView.builder(itemCount: posts.length, itemBuilder: (_, i) => FeedItemCard(item: posts[i])),
                  ]),
                ),
              ),
            ]),
          );
        },
      );
}

class _Discover extends ConsumerWidget {
  const _Discover();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Theme.of(context).colorScheme;
    final people = ref.watch(suggestedPeopleProvider).valueOrNull ?? const <SocialUser>[];
    final tags = ref.watch(popularTagsProvider).valueOrNull ?? const <String>[];
    final news = [...?ref.watch(rssNewsProvider).valueOrNull?.where((n) => n.imageUrl.isNotEmpty).take(8)];
    final posts = ref.watch(feedItemsProvider);
    final media = [for (final p in posts.valueOrNull ?? const <FeedItem>[]) if (p.mediaUrls.isNotEmpty || p.isVideo) p];
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(suggestedPeopleProvider);
        ref.invalidate(popularTagsProvider);
        ref.invalidate(rssNewsProvider);
        ref.invalidate(feedItemsProvider);
        await ref.read(feedItemsProvider.future);
      },
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) {
          if (n.metrics.axis == Axis.vertical && n.metrics.extentAfter < 900) ref.read(feedItemsProvider.notifier).loadMore();
          return false;
        },
        child: CustomScrollView(slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            sliver: SliverToBoxAdapter(
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.15,
                child: LayoutBuilder(
                  builder: (_, box) => Wrap(children: [
                    for (final p in appPlaces)
                      SizedBox(
                        width: box.maxWidth / 4,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => context.push(p.$3),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Column(children: [
                              Container(width: 52, height: 52, decoration: BoxDecoration(color: c.surfaceContainerLow, shape: BoxShape.circle), child: Icon(p.$2, color: c.primary)),
                              const SizedBox(height: 6),
                              Text(p.$1, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                            ]),
                          ),
                        ),
                      ),
                  ]),
                ),
              ),
            ),
          ),
          if (tags.isNotEmpty) ...[
            const SliverToBoxAdapter(child: SectionTitle('Konuşulanlar')),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 44,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
                  for (final t in tags) Padding(padding: const EdgeInsets.only(right: 8), child: ActionChip(label: Text('#$t'), onPressed: () => context.push('/topic/${Uri.encodeComponent(t)}'))),
                ]),
              ),
            ),
          ],
          if (people.isNotEmpty) ...[
            SliverToBoxAdapter(child: SectionTitle('Tanıyabileceğin kişiler', action: 'Ara', onAction: () => context.push('/people'))),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 196 + (MediaQuery.textScalerOf(context).scale(16) - 16) * 3.2,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [for (final u in people) _Person(user: u)]),
              ),
            ),
          ],
          if (news.isNotEmpty) ...[
            SliverToBoxAdapter(child: SectionTitle('Spor gündemi', action: 'Hepsi', onAction: () => context.push('/news-hub'))),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 168,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [for (final n in news) _News(item: n)]),
              ),
            ),
          ],
          const SliverToBoxAdapter(child: SectionTitle('Keşfet')),
          if (posts.hasError && media.isEmpty)
            SliverToBoxAdapter(child: EmptyNote(text: 'Paylaşımlar yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(feedItemsProvider)))
          else if (media.isEmpty)
            SliverToBoxAdapter(child: posts.isLoading ? const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())) : const EmptyNote(text: 'Fotoğraf ve video paylaşıldıkça burası dolar.'))
          else
            SliverPadding(
              padding: const EdgeInsets.only(bottom: 24),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 2, crossAxisSpacing: 2, childAspectRatio: .85),
                itemCount: media.length,
                itemBuilder: (_, i) => PostCell(item: media[i], color: c.surfaceContainerLow, onTap: () => context.push(media[i].isVideo ? '/reels?post=${media[i].id}' : '/post/${media[i].id}')),
              ),
            ),
        ]),
      ),
    );
  }
}

class _Person extends StatelessWidget {
  const _Person({required this.user});
  final SocialUser user;
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => context.push('/user/${user.id}'),
        child: Container(
          width: 158,
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
          decoration: BoxDecoration(border: Border.all(color: Theme.of(context).colorScheme.outlineVariant), borderRadius: BorderRadius.circular(18)),
          child: Column(children: [
            StoryAvatar(userId: user.id, name: user.displayName, url: user.avatarUrl, size: 64),
            const SizedBox(height: 8),
            Text(user.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
            Text('@${user.username}', maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
            const Spacer(),
            FittedBox(child: FollowButton(userId: user.id, name: user.displayName)),
          ]),
        ),
      );
}

class _News extends StatelessWidget {
  const _News({required this.item});
  final RssNewsItem item;
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => RssNewsDetailScreen(item: item))),
        child: Container(
          width: 250,
          margin: const EdgeInsets.symmetric(horizontal: 4),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: Palet.navy, borderRadius: BorderRadius.circular(18)),
          child: Stack(fit: StackFit.expand, children: [
            CachedNetworkImage(imageUrl: item.imageUrl, fit: BoxFit.cover, memCacheWidth: 700, errorWidget: (_, __, ___) => const SizedBox.shrink()),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment(0, -.4), end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0xE6001A33)]))),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: display(19, color: Colors.white)),
                const SizedBox(height: 3),
                Text(item.source, maxLines: 1, style: const TextStyle(color: Palet.cream, fontSize: 13.5, fontWeight: FontWeight.w600)),
              ]),
            ),
          ]),
        ),
      );
}
