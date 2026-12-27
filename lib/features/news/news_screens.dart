import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/design/bb.dart';
import '../../core/social/collection_picker.dart';
import '../../core/social/people_picker.dart';
import '../communities/communities_screen.dart';
import '../social/data/messages_repository.dart';
import '../v23/v23_social_repository.dart';
import 'news_share_bus.dart';
import 'rss_news.dart';

const newsSports = ['Tümü', 'Futbol', 'Basketbol', 'Voleybol', 'Formula 1', 'Tenis', 'Beyzbol', 'Dövüş sporları', 'Motor sporları', 'E-spor', 'Olimpiyatlar', 'Amerikan futbolu', 'Buz hokeyi', 'Golf', 'Bilardo', 'Diğer'];

void _open(BuildContext context, RssNewsItem n) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => RssNewsDetailScreen(item: n)));
String _meta(RssNewsItem n) => n.published == null ? n.source : '${n.source}, ${shortAgo(n.published)}';

class RssNewsHubScreen extends ConsumerStatefulWidget {
  const RssNewsHubScreen({super.key});
  @override
  ConsumerState<RssNewsHubScreen> createState() => _NewsHubState();
}

class _NewsHubState extends ConsumerState<RssNewsHubScreen> {
  String _sport = 'Tümü', _q = '';
  bool _search = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: PageHeader(title: 'Spor gündemi', actions: [IconButton(tooltip: _search ? 'Aramayı kapat' : 'Haber ara', onPressed: () => setState(() => (_search = !_search, _q = '')), icon: Icon(_search ? Icons.close_rounded : Icons.search_rounded))]),
        body: Column(children: [
          if (_search) Padding(padding: const EdgeInsets.fromLTRB(16, 2, 16, 8), child: TextField(autofocus: true, textInputAction: TextInputAction.search, decoration: const InputDecoration(hintText: 'Takım, sporcu ya da konu', prefixIcon: Icon(Icons.search_rounded)), onChanged: (v) => setState(() => _q = v.trim().toLowerCase()))),
          Expanded(
            child: ref.watch(rssNewsProvider).when(
                  skipLoadingOnRefresh: true,
                  loading: () => const Center(child: CircularProgressIndicator()),
                  error: (_, __) => EmptyNote(text: 'Haberler yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(rssNewsProvider)),
                  data: (all) {
                    final has = {for (final n in all) n.category};
                    final list = [for (final n in all) if ((_sport == 'Tümü' || n.category == _sport) && (_q.isEmpty || '${n.title} ${n.description}'.toLowerCase().contains(_q))) n];
                    return Column(children: [
                      SizedBox(
                        height: 48,
                        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
                          for (final s in newsSports)
                            if (s == 'Tümü' || has.contains(s) || s == _sport) Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(s), selected: s == _sport, onSelected: (_) => setState(() => _sport = s))),
                        ]),
                      ),
                      Expanded(
                        child: list.isEmpty
                            ? EmptyNote(text: all.isEmpty ? 'Haber kaynaklarına ulaşılamadı.' : 'Burada yeni haber yok.', action: 'Yenile', onAction: () => ref.invalidate(rssNewsProvider))
                            : RefreshIndicator(
                                onRefresh: () => ref.refresh(rssNewsProvider.future),
                                child: ListView.builder(padding: const EdgeInsets.only(bottom: 28), itemCount: list.length, itemBuilder: (_, i) => i == 0 && list[i].imageUrl.isNotEmpty ? NewsLead(list[i]) : NewsTile(list[i])),
                              ),
                      ),
                    ]);
                  },
                ),
          ),
        ]),
      );
}

class NewsLead extends StatelessWidget {
  const NewsLead(this.item, {super.key});
  final RssNewsItem item;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () => _open(context, item),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: AspectRatio(aspectRatio: 16 / 9, child: CachedNetworkImage(imageUrl: item.imageUrl, fit: BoxFit.cover, memCacheWidth: 1080, placeholder: (_, __) => ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerLow), errorWidget: (_, __, ___) => const ColoredBox(color: Palet.navy))),
            ),
            const SizedBox(height: 12),
            Text(item.title, style: display(28)),
            const SizedBox(height: 4),
            Text(_meta(item), style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
      );
}

class NewsTile extends StatelessWidget {
  const NewsTile(this.item, {super.key});
  final RssNewsItem item;
  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () => _open(context, item),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item.title, maxLines: 4, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium?.copyWith(height: 1.25)),
                const SizedBox(height: 5),
                Text(_meta(item), style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
            if (item.imageUrl.isNotEmpty) ...[
              const SizedBox(width: 14),
              ClipRRect(borderRadius: BorderRadius.circular(14), child: CachedNetworkImage(imageUrl: item.imageUrl, width: 104, height: 82, fit: BoxFit.cover, memCacheWidth: 330, placeholder: (_, __) => ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerLow), errorWidget: (_, __, ___) => const SizedBox.shrink())),
            ],
          ]),
        ),
      );
}

class RssNewsDetailScreen extends ConsumerWidget {
  const RssNewsDetailScreen({super.key, required this.item});
  final RssNewsItem item;

  String get _quote => '${item.title}\n${item.source}: ${item.link}';
  Future<void> _source() => launchUrl(Uri.parse(item.link), mode: LaunchMode.externalApplication);
  void _post(BuildContext context) => context.push('/create', extra: NewsShareDraft(title: item.title, source: item.source, url: item.link, description: item.description, imageUrl: item.imageUrl, category: item.category));

  Future<void> _share(BuildContext context, WidgetRef ref) async {
    final v = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final a in const [('post', Icons.edit_outlined, 'Yorumunla paylaş'), ('dm', Icons.send_outlined, 'Mesajla gönder'), ('group', Icons.groups_outlined, 'Toplulukta paylaş'), ('save', Icons.bookmark_border_rounded, 'Koleksiyona ekle'), ('copy', Icons.link_rounded, 'Bağlantıyı kopyala')])
            ListTile(leading: Icon(a.$2), title: Text(a.$3), onTap: () => Navigator.pop(sheet, a.$1)),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (v == null || !context.mounted) return;
    var done = '';
    try {
      switch (v) {
        case 'post':
          return _post(context);
        case 'copy':
          await Clipboard.setData(ClipboardData(text: item.link));
          done = 'Bağlantı kopyalandı.';
        case 'dm':
          final p = await showPeoplePicker(context, ref, title: 'Kime gönderilsin?');
          if (p == null) return;
          await ref.read(messagesRepositoryProvider).send('${p['id']}', _quote);
          ref.invalidate(conversationsProvider);
          done = 'Haber gönderildi.';
        case 'save':
          final c = await pickCollection(context, ref);
          if (c == null) return;
          await ref.read(v23SocialRepositoryProvider).addUniversalCollectionItem(collectionId: '${c['id']}', itemType: 'news', sourceId: item.link, metadata: {'title': item.title, 'source': item.source, 'url': item.link, 'description': item.description, 'image_url': item.imageUrl, 'category': item.category});
          ref.invalidate(collectionsProvider);
          done = '${c['name']} koleksiyonuna eklendi.';
        case 'group':
          final repo = ref.read(communityRepositoryProvider);
          final mine = [for (final x in await repo.list()) if (x['created_by'] == repo.uid || x['my_status'] == 'active') x];
          if (!context.mounted) return;
          if (mine.isEmpty) return showMessage(context, 'Önce bir topluluğa katılman gerekiyor.');
          final g = await showModalBottomSheet<Map<String, dynamic>>(
            context: context,
            builder: (sheet) => SafeArea(child: ListView(shrinkWrap: true, children: [for (final x in mine) ListTile(leading: Avatar(name: '${x['name']}', url: '${x['avatar_url'] ?? ''}', size: 42), title: Text('${x['name']}'), onTap: () => Navigator.pop(sheet, x))])),
          );
          if (g == null) return;
          await repo.shareText('${g['id']}', _quote);
          done = '${g['name']} topluluğunda paylaşıldı.';
      }
    } catch (_) {
      done = 'İşlem tamamlanamadı. Bağlantını kontrol et.';
    }
    if (context.mounted) showMessage(context, done);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final body = ref.watch(articleBodyProvider(item)).valueOrNull ?? item.description;
    final related = [...?ref.watch(rssNewsProvider).valueOrNull?.where((n) => n.link != item.link && n.category == item.category).take(4)];
    return Scaffold(
      appBar: PageHeader(title: item.source, actions: [IconButton(tooltip: 'Paylaş', onPressed: () => _share(context, ref), icon: const Icon(Icons.ios_share_rounded))]),
      body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        if (item.imageUrl.isNotEmpty) AspectRatio(aspectRatio: 16 / 9, child: CachedNetworkImage(imageUrl: item.imageUrl, fit: BoxFit.cover, memCacheWidth: 1200, errorWidget: (_, __, ___) => const SizedBox.shrink())),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.title, style: display(34)),
            const SizedBox(height: 6),
            Text('${item.category}, ${shortAgo(item.published)}', style: t.bodySmall),
            const SizedBox(height: 16),
            Text(body, style: t.bodyLarge?.copyWith(fontSize: 17, height: 1.5)),
            const SizedBox(height: 22),
            SizedBox(width: double.infinity, child: FilledButton(onPressed: _source, child: Text('Tamamını ${item.source} sitesinde oku', maxLines: 1, overflow: TextOverflow.ellipsis))),
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: OutlinedButton(onPressed: () => _post(context), child: const Text('Yorumunla paylaş'))),
          ]),
        ),
        if (related.isNotEmpty) const SectionTitle('Benzer haberler', padding: EdgeInsets.fromLTRB(16, 30, 16, 4)),
        for (final n in related) NewsTile(n),
      ]),
    );
  }
}
