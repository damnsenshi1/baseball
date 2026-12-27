import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/design/bb.dart';
import '../../providers/user_provider.dart';
import '../../screens/social_screens.dart';
import '../feed/data/posts_repository.dart';
import '../feed/models/feed_item.dart';
import '../feed/providers/feed_providers.dart';
import '../feed/widgets/feed_item_card.dart';
import '../feed/widgets/post_actions.dart' show cleanPostText;
import '../reels/reel_composer.dart';
import '../shared/models/sports_catalog.dart';
import '../social/data/social_repository.dart';
import '../stories/stories_providers.dart';
import '../stories/story_viewer.dart';
import 'v23_social_repository.dart';

String _s(Object? v) => (v ?? '').toString().trim();
Widget _wait() => const Center(child: CircularProgressIndicator());

SocialUser _user(Map<String, dynamic> p) => SocialUser(
      id: _s(p['id']),
      username: _s(p['username']),
      displayName: _s(p['display_name']).isEmpty ? _s(p['username']) : _s(p['display_name']),
      avatarUrl: _s(p['avatar_url']),
      bio: _s(p['bio']),
    );

/// Hata olursa ekranda söyler; başarıysa true.
Future<bool> _try(BuildContext context, Future<void> Function() job) async {
  try {
    await job();
    return true;
  } catch (_) {
    if (context.mounted) showMessage(context, 'Kaydedilemedi. Bağlantını kontrol edip tekrar dene.');
    return false;
  }
}

class CloseFriendsScreen extends ConsumerStatefulWidget {
  const CloseFriendsScreen({super.key});
  @override
  ConsumerState<CloseFriendsScreen> createState() => _CloseFriendsState();
}

class _CloseFriendsState extends ConsumerState<CloseFriendsScreen> {
  List<Map<String, dynamic>> _found = const [];
  String _q = '';

  Future<void> _search(String v) async {
    _q = v.trim();
    final q = _q;
    if (q.length < 2) return setState(() => _found = const []);
    try {
      final r = await ref.read(v23SocialRepositoryProvider).searchPeople(q);
      if (mounted && q == _q) setState(() => _found = r);
    } catch (_) {
      if (mounted) showMessage(context, 'Arama yapılamadı. Tekrar dene.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(closeFriendsProvider);
    final ids = {for (final p in list.valueOrNull ?? const <Map<String, dynamic>>[]) _s(p['id'])};
    Widget tile(Map<String, dynamic> p) {
      final u = _user(p), on = ids.contains(u.id);
      Future<void> tap() async {
        if (await _try(context, () => ref.read(v23SocialRepositoryProvider).setCloseFriend(u.id, !on))) ref.invalidate(closeFriendsProvider);
      }

      return PersonTile(
        user: u,
        trailing: on
            ? OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38)), onPressed: tap, child: const Text('Çıkar'))
            : FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(0, 38)), onPressed: tap, child: const Text('Ekle')),
      );
    }

    return Scaffold(
      appBar: const PageHeader(title: 'Yakın arkadaşlar'),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Yakın arkadaşlara açtığın gönderi ve hikâyeleri yalnızca bu listedekiler görür. Kimse listeye eklendiğini öğrenmez.', style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 14),
            TextField(textInputAction: TextInputAction.search, decoration: const InputDecoration(hintText: 'Eklemek için sporcu ara', prefixIcon: Icon(Icons.search_rounded)), onChanged: _search),
          ]),
        ),
        Expanded(
          child: _q.length >= 2
              ? _found.isEmpty
                  ? const EmptyNote(text: 'Bu adda bir sporcu yok.')
                  : ListView(children: [for (final p in _found) tile(p)])
              : list.when(
                  loading: _wait,
                  error: (_, __) => EmptyNote(text: 'Liste yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(closeFriendsProvider)),
                  data: (l) => l.isEmpty ? const EmptyNote(text: 'Listen boş. Yukarıdan arayıp ekleyebilirsin.') : ListView(children: [for (final p in l) tile(p)]),
                ),
        ),
      ]),
    );
  }
}

class CollectionsScreen extends ConsumerWidget {
  const CollectionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> add() async {
      final name = await askText(context, title: 'Yeni koleksiyon', hint: 'Örneğin: Serbest vuruşlar', yes: 'Oluştur');
      if (name == null || !context.mounted) return;
      if (await _try(context, () => ref.read(v23SocialRepositoryProvider).createCollection(name))) ref.invalidate(collectionsProvider);
    }

    return Scaffold(
      appBar: PageHeader(title: 'Koleksiyonlar', actions: [IconButton(tooltip: 'Yeni koleksiyon', onPressed: add, icon: const Icon(Icons.add_rounded, size: 28))]),
      body: ref.watch(collectionsProvider).when(
            loading: _wait,
            error: (_, __) => EmptyNote(text: 'Koleksiyonlar yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(collectionsProvider)),
            data: (items) => items.isEmpty
                ? EmptyNote(title: 'Beğendiklerini topla', text: 'Gönderi, video ve haberleri konularına göre ayır.', action: 'Koleksiyon oluştur', onAction: add)
                : ListView(children: [
                    for (final x in items)
                      SettingRow(
                        _s(x['name']),
                        note: '${x['count'] ?? 0} kayıt',
                        icon: Icons.bookmark_border_rounded,
                        trailing: PopupMenuButton<String>(
                          tooltip: 'Seçenekler',
                          icon: const Icon(Icons.more_horiz_rounded),
                          onSelected: (_) async {
                            if (!await askConfirm(context, title: '${_s(x['name'])} silinsin mi?', text: 'İçindeki gönderiler yerinde kalır.', yes: 'Sil', danger: true) || !context.mounted) return;
                            if (await _try(context, () => ref.read(v23SocialRepositoryProvider).deleteCollection(_s(x['id'])))) ref.invalidate(collectionsProvider);
                          },
                          itemBuilder: (_) => const [PopupMenuItem(value: 'delete', child: Text('Koleksiyonu sil'))],
                        ),
                        onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => CollectionDetailScreen(id: _s(x['id']), title: _s(x['name'])))),
                      ),
                  ]),
          ),
    );
  }
}

class CollectionDetailScreen extends ConsumerStatefulWidget {
  const CollectionDetailScreen({super.key, required this.id, required this.title});
  final String id, title;
  @override
  ConsumerState<CollectionDetailScreen> createState() => _CollectionDetailState();
}

class _CollectionDetailState extends ConsumerState<CollectionDetailScreen> {
  late var _items = _load();
  Future<List<Map<String, dynamic>>> _load() => ref.read(v23SocialRepositoryProvider).collectionItems(widget.id);

  void _open(String type, String id, Map meta) {
    if (type == 'reel') {
      context.push('/reels?post=$id');
    } else if (type == 'post') {
      context.push('/post/$id');
    } else {
      final uri = Uri.tryParse(_s(meta['url']));
      if (uri != null && uri.hasScheme) launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: PageHeader(title: widget.title),
        body: FutureBuilder(
          future: _items,
          builder: (_, s) {
            if (s.connectionState != ConnectionState.done) return _wait();
            if (s.hasError) return EmptyNote(text: 'Koleksiyon yüklenemedi.', action: 'Tekrar dene', onAction: () => setState(() {_items = _load();}));
            final items = s.data!;
            if (items.isEmpty) return const EmptyNote(text: 'Bu koleksiyon henüz boş. Bir gönderinin menüsünden buraya ekleyebilirsin.');
            return ListView(children: [
              for (final x in items)
                Builder(builder: (context) {
                  final meta = x['metadata'] is Map ? x['metadata'] as Map : const {};
                  final type = _s(x['item_type']), id = _s(meta['source_id']).isEmpty ? _s(x['item_id']) : _s(meta['source_id']);
                  final title = [_s(meta['title']), _s(meta['body']), _s(meta['author'])].firstWhere((x) => x.isNotEmpty, orElse: () => '');
                  final kind = switch (type) { 'reel' => 'Video', 'news' => 'Haber', 'culture' => 'Spor kültürü', 'match' => 'Maç', _ => 'Gönderi' };
                  return ListTile(
                    minTileHeight: 72,
                    leading: _Thumb(url: _s(meta['image_url']).isNotEmpty ? _s(meta['image_url']) : _s(meta['media_url']), icon: switch (type) { 'reel' => Icons.play_arrow_rounded, 'news' => Icons.newspaper_rounded, 'culture' => Icons.menu_book_rounded, 'match' => Icons.scoreboard_outlined, _ => Icons.article_outlined }),
                    title: Text(title.isEmpty ? kind : title, maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text(kind),
                    trailing: IconButton(
                      tooltip: 'Koleksiyondan çıkar',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () async {
                        if (!await _try(context, () => ref.read(v23SocialRepositoryProvider).removeCollectionItem(_s(x['id'])))) return;
                        ref.invalidate(collectionsProvider);
                        if (mounted) setState(() {_items = _load();});
                      },
                    ),
                    onTap: () => _open(type, id, meta),
                  );
                }),
            ]);
          },
        ),
      );
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.url, required this.icon});
  final String url;
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final empty = ColoredBox(color: c.surfaceContainerLow, child: Icon(icon, color: c.primary));
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(width: 54, height: 54, child: url.isEmpty ? empty : CachedNetworkImage(imageUrl: url, fit: BoxFit.cover, memCacheWidth: 200, errorWidget: (_, __, ___) => empty)),
    );
  }
}

/// Akışı şekillendiren spor ve lig seçimi, favori takımlara giriş.
class SportsFollowingScreen extends ConsumerStatefulWidget {
  const SportsFollowingScreen({super.key});
  @override
  ConsumerState<SportsFollowingScreen> createState() => _SportsFollowingState();
}

class _SportsFollowingState extends ConsumerState<SportsFollowingScreen> {
  final _busy = <String>{};

  Future<void> _toggle(String type, String key) async {
    if (!_busy.add('$type:$key')) return;
    setState(() {});
    if (await _try(context, () => ref.read(v23SocialRepositoryProvider).toggleEntity(type: type, key: key, label: key))) {
      ref.invalidate(followedEntitiesProvider);
      ref.invalidate(feedItemsProvider);
    }
    if (mounted) setState(() => _busy.remove('$type:$key'));
  }

  @override
  Widget build(BuildContext context) {
    final on = {for (final e in ref.watch(followedEntitiesProvider).valueOrNull ?? const <Map<String, dynamic>>[]) '${e['entity_type']}:${e['entity_key']}'};
    final teams = ref.watch(userProfileProvider).favoriteTeams;
    final sports = {for (final l in fullSportsCatalog) l.sport};
    Widget chip(String type, String key) => FilterChip(selected: on.contains('$type:$key') != _busy.contains('$type:$key'), label: Text(key), onSelected: (_) => _toggle(type, key));
    Widget chips(Iterable<Widget> list) => Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Wrap(spacing: 8, runSpacing: 8, children: [...list]));
    return Scaffold(
      appBar: const PageHeader(title: 'Sporlarım ve takımlarım'),
      body: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
        SettingRow('Favori takımlarım', note: teams.isEmpty ? 'Maç haberleri almak için takım seç.' : teams.join(', '), icon: Icons.shield_outlined, onTap: () => context.push('/favorites')),
        const SectionTitle('Takip ettiğin sporlar'),
        chips([for (final s in sports) chip('sport', s)]),
        const SectionTitle('Ligler ve yarışmalar'),
        chips([for (final l in fullSportsCatalog) chip('league', l.league)]),
        Padding(padding: const EdgeInsets.fromLTRB(16, 20, 16, 0), child: Text('Sana özel akışında bu dallardaki paylaşımlar öne geçer.', style: Theme.of(context).textTheme.bodySmall)),
      ]),
    );
  }
}

class CreatorInsightsScreen extends ConsumerWidget {
  const CreatorInsightsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: const PageHeader(title: 'Paylaşım istatistiklerin'),
        body: ref.watch(creatorInsightsProvider).when(
              loading: _wait,
              error: (_, __) => EmptyNote(text: 'İstatistikler yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(creatorInsightsProvider)),
              data: (m) {
                final likes = m['likes'] ?? 0, comments = m['comments'] ?? 0, saves = m['saves'] ?? 0;
                return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 28), children: [
                  NavyPanel(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(compactCount(likes + comments + saves), style: display(54, color: Palet.cream, height: 1)),
                      const SizedBox(height: 4),
                      const Text('Paylaşımların toplam bu kadar beğeni, yorum ve kaydetme aldı.', style: TextStyle(fontSize: 16)),
                    ]),
                  ),
                  const SizedBox(height: 8),
                  for (final x in [('Beğeni', likes), ('Yorum', comments), ('Kaydetme', saves), ('Gönderi', m['posts'] ?? 0), ('Hikâye', m['stories'] ?? 0), ('Takipçi', m['followers'] ?? 0)]) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      child: Row(children: [Expanded(child: Text(x.$1, style: Theme.of(context).textTheme.bodyLarge)), Text(compactCount(x.$2), style: display(26))]),
                    ),
                    const Divider(),
                  ],
                ]);
              },
            ),
      );
}

class DraftsScreen extends ConsumerWidget {
  const DraftsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: const PageHeader(title: 'Taslaklar'),
        body: ref.watch(draftsProvider).when(
              loading: _wait,
              error: (_, __) => EmptyNote(text: 'Taslaklar yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(draftsProvider)),
              data: (items) => items.isEmpty
                  ? const EmptyNote(title: 'Taslak yok', text: 'Yarım bıraktığın gönderi ve videolar burada bekler.')
                  : ListView(children: [
                      for (final raw in items)
                        Builder(builder: (context) {
                          final d = Map<String, dynamic>.from(raw);
                          final p = d['payload'] is Map ? Map<String, dynamic>.from(d['payload'] as Map) : <String, dynamic>{};
                          final reel = d['kind'] == 'reel';
                          final text = _s(p['caption']).isNotEmpty ? _s(p['caption']) : _s(p['content']);
                          final when = DateTime.tryParse(_s(d['scheduled_for']))?.toLocal();
                          return ListTile(
                            minTileHeight: 76,
                            leading: _Thumb(url: reel ? _s(p['cover_url']) : _s(p['media_url']), icon: reel ? Icons.play_arrow_rounded : Icons.article_outlined),
                            title: Text(text.isEmpty ? (reel ? 'Video taslağı' : 'Gönderi taslağı') : text, maxLines: 2, overflow: TextOverflow.ellipsis),
                            subtitle: Text(when == null ? '${reel ? 'Video' : 'Gönderi'}, ${shortAgo(DateTime.tryParse(_s(d['updated_at'])))}' : '${when.day}.${when.month.toString().padLeft(2, '0')} ${when.hour.toString().padLeft(2, '0')}.${when.minute.toString().padLeft(2, '0')} için planlandı'),
                            trailing: IconButton(
                              tooltip: 'Taslağı sil',
                              icon: const Icon(Icons.delete_outline_rounded),
                              onPressed: () async {
                                if (!await askConfirm(context, title: 'Taslak silinsin mi?', yes: 'Sil', danger: true) || !context.mounted) return;
                                if (await _try(context, () => ref.read(v23SocialRepositoryProvider).deleteDraft(_s(d['id'])))) ref.invalidate(draftsProvider);
                              },
                            ),
                            onTap: () async {
                              if (reel) {
                                await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ReelComposerScreen(initialDraft: d)));
                              } else {
                                await context.push('/create', extra: d);
                              }
                              ref.invalidate(draftsProvider);
                            },
                          );
                        }),
                    ]),
            ),
      );
}

Story _story(WidgetRef ref, Map<String, dynamic> row) {
  final me = ref.read(userProfileProvider);
  return Story.fromRow(row, {'display_name': me.displayName, 'username': me.username, 'avatar_url': me.avatarUrl});
}

/// Hikâye seçme ve gösterme için 3'lü ızgara.
class _StoryGrid extends StatelessWidget {
  const _StoryGrid({required this.rows, required this.onTap, this.picked = const {}, this.onLongPress});
  final List<Map<String, dynamic>> rows;
  final Set<String> picked;
  final void Function(int) onTap;
  final void Function(int)? onLongPress;

  @override
  Widget build(BuildContext context) => GridView.builder(
        padding: const EdgeInsets.only(bottom: 24),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 2, crossAxisSpacing: 2, childAspectRatio: .62),
        itemCount: rows.length,
        itemBuilder: (_, i) {
          final r = rows[i], d = DateTime.tryParse(_s(r['created_at']))?.toLocal();
          final url = _s(r['media_url']), video = _s(r['media_type']) == 'video', on = picked.contains(_s(r['id']));
          final words = Container(color: Palet.navy, alignment: Alignment.center, padding: const EdgeInsets.all(10), child: video ? const Icon(Icons.play_arrow_rounded, color: Palet.cream, size: 34) : Text(_s(r['caption']), maxLines: 6, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: display(19, color: Palet.cream)));
          return Semantics(
            button: true,
            selected: on,
            label: 'Hikâye, ${d == null ? '' : '${d.day}.${d.month}.${d.year}'}',
            excludeSemantics: true,
            child: GestureDetector(
              onTap: () => onTap(i),
              onLongPress: onLongPress == null ? null : () => onLongPress!(i),
              child: Stack(fit: StackFit.expand, children: [
                url.isEmpty || video ? words : CachedNetworkImage(imageUrl: url, fit: BoxFit.cover, memCacheWidth: 420, errorWidget: (_, __, ___) => words),
                if (d != null)
                  Positioned(
                    left: 6,
                    top: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
                      child: Text('${d.day}.${d.month.toString().padLeft(2, '0')}.${d.year}', style: const TextStyle(color: Palet.navy, fontSize: 12, fontWeight: FontWeight.w700), textScaler: TextScaler.noScaling),
                    ),
                  ),
                if (on) const ColoredBox(color: Color(0x6600264C), child: Center(child: Icon(Icons.check_circle_rounded, color: Palet.cream, size: 40))),
              ]),
            ),
          );
        },
      );
}

class StoryArchiveScreen extends ConsumerStatefulWidget {
  const StoryArchiveScreen({super.key});
  @override
  ConsumerState<StoryArchiveScreen> createState() => _StoryArchiveState();
}

class _StoryArchiveState extends ConsumerState<StoryArchiveScreen> {
  late var _rows = ref.read(v23SocialRepositoryProvider).ownStoryArchive();
  void _reload() => setState(() {_rows = ref.read(v23SocialRepositoryProvider).ownStoryArchive();});

  Future<void> _menu(Map<String, dynamic> row) async {
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.star_border_rounded), title: const Text('Öne çıkanlara ekle'), onTap: () => Navigator.pop(sheet, 'add')),
          ListTile(leading: Icon(Icons.delete_outline_rounded, color: Theme.of(sheet).colorScheme.error), title: Text('Hikâyeyi sil', style: TextStyle(color: Theme.of(sheet).colorScheme.error)), onTap: () => Navigator.pop(sheet, 'delete')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (!mounted) return;
    if (v == 'add') await _addToHighlight(context, ref, _s(row['id']));
    if (v == 'delete' && mounted && await askConfirm(context, title: 'Hikâye silinsin mi?', text: 'Arşivinden ve öne çıkanlarından da silinir.', yes: 'Sil', danger: true) && mounted) {
      if (await _try(context, () => ref.read(storiesRepositoryProvider).deleteOwn(_s(row['id'])))) {
        ref.invalidate(storiesProvider);
        ref.invalidate(highlightsProvider);
        if (mounted) _reload();
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const PageHeader(title: 'Hikâye arşivi'),
        body: FutureBuilder(
          future: _rows,
          builder: (_, s) {
            if (s.connectionState != ConnectionState.done) return _wait();
            if (s.hasError) return EmptyNote(text: 'Arşiv yüklenemedi.', action: 'Tekrar dene', onAction: _reload);
            final rows = s.data!;
            if (rows.isEmpty) return EmptyNote(title: 'Arşivin boş', text: 'Paylaştığın hikâyeler 24 saat sonra yalnızca senin görebileceğin şekilde burada saklanır.', action: 'Hikâye paylaş', onAction: () => context.push('/story/create'));
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: Text('Açmak için dokun, eklemek ya da silmek için basılı tut.', style: Theme.of(context).textTheme.bodySmall)),
              Expanded(child: _StoryGrid(rows: rows, onTap: (i) => openStories(context, ref, [[_story(ref, rows[i])]]), onLongPress: (i) => _menu(rows[i]))),
            ]);
          },
        ),
      );
}

Future<void> _addToHighlight(BuildContext context, WidgetRef ref, String storyId) async {
  final repo = ref.read(v23SocialRepositoryProvider);
  final list = await repo.highlights();
  if (!context.mounted) return;
  var id = list.isEmpty
      ? ''
      : await showModalBottomSheet<String>(
          context: context,
          builder: (sheet) => SafeArea(
            child: ListView(shrinkWrap: true, children: [
              for (final h in list) ListTile(leading: _Thumb(url: _s(h['preview_media_type']) == 'video' ? '' : _s(h['preview_url']), icon: Icons.star_border_rounded), title: Text(_s(h['title'])), onTap: () => Navigator.pop(sheet, _s(h['id']))),
              ListTile(leading: const Icon(Icons.add_rounded), title: const Text('Yeni öne çıkan'), onTap: () => Navigator.pop(sheet, '')),
            ]),
          ),
        );
  if (id == null || !context.mounted) return;
  if (id.isEmpty) {
    final name = await askText(context, title: 'Yeni öne çıkan', hint: 'Örneğin: Maç günleri', yes: 'Oluştur');
    if (name == null || !context.mounted) return;
    if (!await _try(context, () async => id = await repo.createHighlight(name)) || !context.mounted) return;
  }
  if (await _try(context, () => repo.addStoryToHighlight(id!, storyId))) {
    ref.invalidate(highlightsProvider);
    if (context.mounted) showMessage(context, 'Profilindeki öne çıkanlara eklendi.');
  }
}

class HighlightsManagerScreen extends ConsumerWidget {
  const HighlightsManagerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(v23SocialRepositoryProvider);
    Future<void> edit(String id, String title) async {
      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => _HighlightEditor(id: id, title: title)));
      ref.invalidate(highlightsProvider);
    }

    Future<void> add() async {
      final name = await askText(context, title: 'Yeni öne çıkan', hint: 'Örneğin: Maç günleri', yes: 'Devam et');
      if (name == null || !context.mounted) return;
      var id = '';
      if (await _try(context, () async => id = await repo.createHighlight(name))) await edit(id, name);
    }

    return Scaffold(
      appBar: PageHeader(title: 'Öne çıkan hikâyeler', actions: [IconButton(tooltip: 'Yeni öne çıkan', onPressed: add, icon: const Icon(Icons.add_rounded, size: 28))]),
      body: ref.watch(highlightsProvider).when(
            loading: _wait,
            error: (_, __) => EmptyNote(text: 'Öne çıkanlar yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(highlightsProvider)),
            data: (items) => items.isEmpty
                ? EmptyNote(title: 'Hikâyelerin profilinde kalsın', text: 'Eski hikâyelerini başlıklara ayır, profiline gelen herkes görsün.', action: 'Öne çıkan oluştur', onAction: add)
                : ListView(children: [
                    for (final h in items)
                      SettingRow(
                        _s(h['title']),
                        note: '${h['count'] ?? 0} hikâye',
                        trailing: PopupMenuButton<String>(
                          tooltip: 'Seçenekler',
                          icon: const Icon(Icons.more_horiz_rounded),
                          onSelected: (_) async {
                            if (!await askConfirm(context, title: '${_s(h['title'])} silinsin mi?', text: 'Hikâyeler arşivinde kalır.', yes: 'Sil', danger: true) || !context.mounted) return;
                            if (await _try(context, () => repo.deleteHighlight(_s(h['id'])))) ref.invalidate(highlightsProvider);
                          },
                          itemBuilder: (_) => const [PopupMenuItem(value: 'delete', child: Text('Sil'))],
                        ),
                        onTap: () => edit(_s(h['id']), _s(h['title'])),
                      ),
                  ]),
          ),
    );
  }
}

/// Arşivdeki hikâyelere dokunarak ekleme ve çıkarma.
class _HighlightEditor extends ConsumerStatefulWidget {
  const _HighlightEditor({required this.id, required this.title});
  final String id, title;
  @override
  ConsumerState<_HighlightEditor> createState() => _HighlightEditorState();
}

class _HighlightEditorState extends ConsumerState<_HighlightEditor> {
  List<Map<String, dynamic>>? _rows;
  Set<String> _picked = {};

  @override
  void initState() {
    super.initState();
    final repo = ref.read(v23SocialRepositoryProvider);
    (repo.ownStoryArchive(), repo.highlightStoryRows(widget.id)).wait.then((r) {
      if (mounted) setState(() {
          _rows = r.$1;
          _picked = {for (final x in r.$2) _s(x['id'])};
        });
    });
  }

  Future<void> _tap(String id) async {
    final on = _picked.contains(id);
    setState(() => on ? _picked.remove(id) : _picked.add(id));
    final repo = ref.read(v23SocialRepositoryProvider);
    if (!await _try(context, () => on ? repo.removeStoryFromHighlight(widget.id, id) : repo.addStoryToHighlight(widget.id, id)) && mounted) setState(() => on ? _picked.add(id) : _picked.remove(id));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: PageHeader(title: widget.title, actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Bitti'))]),
        body: _rows == null
            ? _wait()
            : _rows!.isEmpty
                ? const EmptyNote(text: 'Arşivinde henüz hikâye yok. Önce bir hikâye paylaş.')
                : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: Text(_picked.isEmpty ? 'Eklemek istediğin hikâyelere dokun.' : '${_picked.length} hikâye seçili', style: Theme.of(context).textTheme.bodyMedium)),
                    Expanded(child: _StoryGrid(rows: _rows!, picked: _picked, onTap: (i) => _tap(_s(_rows![i]['id'])))),
                  ]),
      );
}

class TopicScreen extends ConsumerStatefulWidget {
  const TopicScreen({super.key, required this.tag});
  final String tag;
  @override
  ConsumerState<TopicScreen> createState() => _TopicState();
}

class _TopicState extends ConsumerState<TopicScreen> {
  late final _tag = Uri.decodeComponent(widget.tag).replaceFirst('#', '').trim().toLowerCase();
  late var _posts = _load();
  Future<List<FeedItem>> _load() => ref.read(postsRepositoryProvider).getPostsByTag(_tag);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: PageHeader(title: '#$_tag'),
        body: FutureBuilder(
          future: _posts,
          builder: (_, s) {
            if (s.connectionState != ConnectionState.done) return _wait();
            if (s.hasError) return EmptyNote(text: 'Gönderiler yüklenemedi.', action: 'Tekrar dene', onAction: () => setState(() {_posts = _load();}));
            final list = s.data!;
            if (list.isEmpty) return EmptyNote(title: 'Henüz gönderi yok', text: 'Bu etiketle ilk gönderiyi sen paylaş.', action: 'Gönderi yaz', onAction: () => context.push('/create'));
            return ListView.builder(itemCount: list.length, itemBuilder: (_, i) => FeedItemCard(item: list[i], onRemoved: () => setState(() {_posts = _load();})));
          },
        ),
      );
}

class CollaborationsScreen extends ConsumerWidget {
  const CollaborationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: const PageHeader(title: 'Ortak gönderiler'),
        body: ref.watch(collaborationOverviewProvider).when(
              loading: _wait,
              error: (_, __) => EmptyNote(text: 'Ortak gönderiler yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(collaborationOverviewProvider)),
              data: (all) {
                if (all.isEmpty) return const EmptyNote(title: 'Ortak gönderin yok', text: 'Gönderi paylaşırken bir sporcuyu ortak olarak ekleyebilirsin. Kabul edince gönderi iki profilde de görünür.');
                List<Map<String, dynamic>> pick(String status, [String? way]) => [for (final x in all) if (x['status'] == status && (way == null || x['direction'] == way)) x];
                final parts = [('Yanıtını bekleyenler', pick('pending', 'incoming')), ('Ortak gönderilerin', pick('accepted')), ('Gönderdiğin davetler', pick('pending', 'outgoing')), ('Kabul edilmeyenler', pick('declined'))];
                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(collaborationOverviewProvider),
                  child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
                    for (final (i, p) in parts.indexed)
                      if (p.$2.isNotEmpty) ...[SectionTitle(p.$1), for (final x in p.$2) _row(context, ref, x, incoming: i == 0)],
                  ]),
                );
              },
            ),
      );

  Widget _row(BuildContext context, WidgetRef ref, Map<String, dynamic> x, {required bool incoming}) {
    final peer = x['peer'] is Map ? Map<String, dynamic>.from(x['peer'] as Map) : <String, dynamic>{};
    final post = x['post'] is Map ? x['post'] as Map : const {};
    final u = _user(peer), id = _s(x['post_id']), hidden = post['is_hidden'] == true;
    final text = hidden ? 'Bu gönderi kaldırılmış.' : cleanPostText(_s(post['content']));
    Future<void> answer(bool yes) async {
      if (!await _try(context, () => ref.read(v23SocialRepositoryProvider).resolveCollaboration(id, yes))) return;
      ref.invalidate(collaborationsProvider);
      ref.invalidate(collaborationOverviewProvider);
      if (context.mounted) showMessage(context, yes ? 'Gönderi artık senin profilinde de görünüyor.' : 'Davet geri çevrildi.');
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ListTile(
        leading: Avatar(name: u.displayName, url: u.avatarUrl, size: 46),
        title: Text(u.displayName, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(text.isEmpty ? 'Gönderiyi görmek için dokun' : text, maxLines: 2, overflow: TextOverflow.ellipsis),
        onTap: hidden || id.isEmpty ? null : () => context.push('/post/$id'),
      ),
      if (incoming)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
          child: Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => answer(false), child: const Text('Geri çevir'))),
            const SizedBox(width: 10),
            Expanded(child: FilledButton(onPressed: () => answer(true), child: const Text('Kabul et'))),
          ]),
        ),
    ]);
  }
}
