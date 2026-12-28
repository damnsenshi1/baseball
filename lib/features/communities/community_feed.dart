import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/design/bb.dart';
import '../../core/media/xfile_upload.dart';
import '../../core/social/rich_body.dart';
import '../feed/create_post_screen.dart' show photoRatio;
import '../feed/widgets/post_media.dart' show showPhotoViewer;
import '../live_scores/match_data.dart' show monthsShort;
import '../moderation/report_dialog.dart';
import '../moderation/sanction_guard.dart';
import '../shop/shop_art.dart';

typedef _Row = Map<String, dynamic>;
final _db = Supabase.instance.client;
const _days = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];

String eventTime(DateTime d) => '${d.day} ${monthsShort[d.month - 1]} ${_days[d.weekday - 1]}, ${d.hour.toString().padLeft(2, '0')}.${d.minute.toString().padLeft(2, '0')}';

String _ago(Object? v) {
  final d = DateTime.tryParse('$v');
  if (d == null) return '';
  final m = DateTime.now().difference(d).inMinutes;
  return m < 1 ? 'şimdi' : m < 60 ? '$m dk' : m < 1440 ? '${m ~/ 60} sa' : '${m ~/ 1440} gün';
}

/// Topluluğun akışı ([kind] boş) ya da yalnızca etkinlikleri.
class CommunityFeed extends ConsumerStatefulWidget {
  const CommunityFeed({super.key, required this.id, required this.joined, required this.manager, this.kind = '', this.header});
  final String id, kind;
  final bool joined, manager;
  final Widget? header;
  @override
  ConsumerState<CommunityFeed> createState() => _CommunityFeedState();
}

class _CommunityFeedState extends ConsumerState<CommunityFeed> with AutomaticKeepAliveClientMixin {
  List<_Row>? _items;
  bool _failed = false, _end = false, _busy = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool more = false}) async {
    if (_busy) return;
    _busy = true;
    try {
      final last = more ? _items!.map((x) => '${x['created_at']}').reduce((a, b) => a.compareTo(b) < 0 ? a : b) : null;
      final r = [for (final x in (await _db.rpc('community_feed', params: {'p_community': widget.id, 'p_kind': widget.kind, 'p_before': last}) as List?) ?? const []) Map<String, dynamic>.from(x as Map)];
      if (!mounted) return;
      final have = {if (more) for (final x in _items!) x['id']};
      setState(() {
        _items = [if (more) ..._items!, for (final x in r) if (!have.contains(x['id'])) x];
        _end = r.length < 20 || widget.kind == 'event';
        _failed = false;
      });
    } catch (_) {
      if (mounted && !more) setState(() => _failed = true);
    } finally {
      _busy = false;
    }
  }

  Future<void> _new(String kind) async {
    if (await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => CommunityComposer(community: widget.id, kind: kind))) == true) await _load();
  }

  Future<void> _vote(_Row x, int choice) async {
    final old = {...x}, was = (x['mine'] as num?)?.toInt(), votes = Map<String, dynamic>.from(x['votes'] as Map? ?? const {});
    int n(int k) => (votes['$k'] as num?)?.toInt() ?? 0;
    HapticFeedback.lightImpact();
    setState(() {
      if (was != null) votes['$was'] = n(was) - 1;
      if (was != choice) votes['$choice'] = n(choice) + 1;
      x['votes'] = votes;
      x['mine'] = was == choice ? null : choice;
    });
    try {
      await _db.rpc('community_vote', params: {'p_item': x['id'], 'p_choice': choice});
      if (x['kind'] == 'event') await _load();
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() => x..clear()..addAll(old));
      showMessage(context, e.message.contains('dolu') ? 'Kontenjan doldu.' : e.message.contains('kapali') ? 'Bu artık kapalı.' : widget.joined ? 'Kaydedilemedi. Tekrar dene.' : 'Katılmak için önce topluluğa üye ol.');
    } catch (_) {
      if (!mounted) return;
      setState(() => x..clear()..addAll(old));
      showMessage(context, 'Bağlantı kurulamadı. Tekrar dene.');
    }
  }

  Future<void> _menu(_Row x) async {
    final mine = x['user_id'] == _db.auth.currentUser?.id, red = Theme.of(context).colorScheme.error;
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (widget.manager) ListTile(leading: const Icon(Icons.push_pin_outlined), title: Text(x['pinned'] == true ? 'Sabitlemeyi kaldır' : 'Üste sabitle'), onTap: () => Navigator.pop(s, 'pin')),
          if (mine && x['kind'] != 'post' && x['closed'] != true) ListTile(leading: const Icon(Icons.event_busy_outlined), title: Text(x['kind'] == 'event' ? 'Etkinliği iptal et' : 'Anketi bitir'), onTap: () => Navigator.pop(s, 'close')),
          if (mine) ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Yazıyı düzenle'), onTap: () => Navigator.pop(s, 'edit')),
          if (!mine) ListTile(leading: Icon(Icons.flag_outlined, color: red), title: Text('Şikâyet et', style: TextStyle(color: red)), onTap: () => Navigator.pop(s, 'report')),
          if (mine || widget.manager) ListTile(leading: Icon(Icons.delete_outline_rounded, color: red), title: Text('Sil', style: TextStyle(color: red)), onTap: () => Navigator.pop(s, 'delete')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (v == null || !mounted) return;
    final row = _db.from('community_items');
    try {
      switch (v) {
        case 'pin':
          await _db.rpc('community_pin', params: {'p_item': x['id'], 'p_on': x['pinned'] != true});
        case 'close':
          await row.update({'closed': true}).eq('id', x['id']);
        case 'edit':
          final text = await askText(context, title: 'Yazıyı düzenle', yes: 'Kaydet', max: 2000, initial: '${x['body']}');
          if (text == null || text.trim().isEmpty) return;
          await row.update({'body': text.trim()}).eq('id', x['id']);
        case 'delete':
          if (!await askConfirm(context, title: 'Silinsin mi?', text: 'Yorumları ve oylarıyla birlikte silinir.', yes: 'Sil', danger: true)) return;
          await row.delete().eq('id', x['id']);
        case 'report':
          return reportContent(context, target: 'Topluluk paylaşımı', type: 'community_item', id: '${x['id']}', snapshot: {'content': x['body'], 'user_id': x['user_id'], 'media_url': (x['media_urls'] as List?)?.firstOrNull ?? ''});
      }
      await _load();
    } catch (_) {
      if (mounted) showMessage(context, 'Yapılamadı. Bağlantını kontrol et.');
    }
  }

  Future<void> _comments(_Row x) async {
    await showModalBottomSheet<void>(context: context, isScrollControlled: true, useSafeArea: true, builder: (_) => _Comments(item: x, joined: widget.joined, manager: widget.manager));
    if (mounted) await _load();
  }

  Future<void> _people(_Row x) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (s) => FutureBuilder(
          future: _db.rpc('community_event_people', params: {'p_item': x['id']}),
          builder: (_, r) {
            final list = (r.data as List?) ?? const [];
            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .7),
                child: ListView(shrinkWrap: true, children: [
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Text('Gelenler', style: Theme.of(context).textTheme.titleLarge)),
                  if (r.connectionState != ConnectionState.done) const Padding(padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator())),
                  if (r.hasError) const EmptyNote(text: 'Liste yüklenemedi.'),
                  for (final p in list) ListTile(leading: Avatar(name: '${p['name']}', url: '${p['avatar'] ?? ''}', size: 44), title: Text('${p['name']}'), onTap: () => context.push('/user/${p['id']}')),
                  const SizedBox(height: 12),
                ]),
              ),
            );
          },
        ),
      );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final items = _items, event = widget.kind == 'event';
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
        ?widget.header,
        if (widget.joined)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: event
                ? FilledButton.icon(onPressed: () => _new('event'), icon: const Icon(Icons.event_rounded), label: const Text('Etkinlik aç'))
                : Row(children: [
                    for (final (icon, label, kind) in const [(Icons.edit_outlined, 'Paylaş', 'post'), (Icons.event_rounded, 'Etkinlik', 'event'), (Icons.bar_chart_rounded, 'Anket', 'poll')])
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(left: kind == 'post' ? 0 : 8),
                          child: Material(
                            color: Theme.of(context).colorScheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(16),
                            child: InkWell(borderRadius: BorderRadius.circular(16), onTap: () => _new(kind), child: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Column(children: [Icon(icon, color: Theme.of(context).colorScheme.primary), const SizedBox(height: 4), FittedBox(child: Text(label, style: Theme.of(context).textTheme.labelMedium))]))),
                          ),
                        ),
                      ),
                  ]),
          ),
        if (_failed)
          EmptyNote(text: 'Paylaşımlar yüklenemedi.', action: 'Tekrar dene', onAction: _load)
        else if (items == null)
          const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
        else if (items.isEmpty)
          Padding(padding: const EdgeInsets.only(top: 24), child: EmptyNote(text: event ? 'Yaklaşan etkinlik yok. Maç, antrenman ya da birlikte izleme günü aç.' : 'Henüz paylaşım yok. İlkini sen yap.'))
        else ...[
          for (final x in items) _Item(key: ValueKey(x['id']), x: x, onVote: (c) => _vote(x, c), onMenu: () => _menu(x), onComments: () => _comments(x), onPeople: () => _people(x)),
          if (!_end) Padding(padding: const EdgeInsets.all(16), child: OutlinedButton(onPressed: () => _load(more: true), child: const Text('Daha eskiler'))),
        ],
      ]),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({super.key, required this.x, required this.onVote, required this.onMenu, required this.onComments, required this.onPeople});
  final _Row x;
  final ValueChanged<int> onVote;
  final VoidCallback onMenu, onComments, onPeople;

  int _n(int k) => ((x['votes'] as Map?)?['$k'] as num?)?.toInt() ?? 0;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme, t = Theme.of(context).textTheme;
    final name = '${x['author'] ?? 'Üye'}', kind = '${x['kind']}', frame = '${x['frame'] ?? ''}', comments = (x['comments'] as num?)?.toInt() ?? 0;
    void profile() => context.push('/user/${x['user_id']}');
    final photos = [for (final u in (x['media_urls'] as List?) ?? const []) '$u'], liked = x['mine'] == 1;
    return Container(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.outlineVariant))),
      padding: const EdgeInsets.only(top: 12, bottom: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (x['pinned'] == true)
          Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 6), child: Row(children: [Icon(Icons.push_pin_rounded, size: 16, color: c.tertiary), const SizedBox(width: 6), Text('Sabitlendi', style: t.labelMedium?.copyWith(color: c.tertiary))])),
        Padding(
          padding: const EdgeInsets.only(left: 16, right: 4),
          child: Row(children: [
            if (FramedAvatar.has(frame)) FramedAvatar(frame: frame, size: 36, animate: false, child: Avatar(name: name, url: '${x['avatar'] ?? ''}', size: 36, onTap: profile)) else Avatar(name: name, url: '${x['avatar'] ?? ''}', size: 42, onTap: profile),
            const SizedBox(width: 10),
            Expanded(child: GestureDetector(onTap: profile, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium?.copyWith(height: 1.2)), Text(_ago(x['created_at']), style: t.bodySmall)]))),
            IconButton(tooltip: 'Paylaşım seçenekleri', onPressed: onMenu, icon: const Icon(Icons.more_horiz_rounded)),
          ]),
        ),
        const SizedBox(height: 8),
        if (kind == 'event')
          _event(context)
        else ...[
          if ('${x['body']}'.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: kind == 'poll' ? Text('${x['body']}', style: t.titleLarge) : RichBody('${x['body']}', collapsedLines: 10, style: const TextStyle(fontSize: 17, height: 1.4))),
          if (kind == 'poll') _poll(context),
          if (photos.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: AspectRatio(
                aspectRatio: ((x['media_ratio'] as num?)?.toDouble() ?? 1).clamp(.8, 1.91),
                child: PageView(children: [for (final (i, u) in photos.indexed) GestureDetector(onTap: () => showPhotoViewer(context, photos, i), child: Stack(fit: StackFit.expand, children: [ColoredBox(color: c.surfaceContainerHigh), CachedNetworkImage(imageUrl: u, fit: BoxFit.cover), if (photos.length > 1) Positioned(right: 12, top: 12, child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: Colors.black.withValues(alpha: .6), borderRadius: BorderRadius.circular(20)), child: Text('${i + 1}/${photos.length}', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600))))]))]),
              ),
            ),
        ],
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(children: [
            if (kind == 'post') TextButton.icon(onPressed: () => onVote(1), icon: Icon(liked ? Icons.favorite_rounded : Icons.favorite_border_rounded, color: liked ? c.tertiary : c.onSurface, size: 25, semanticLabel: liked ? 'Beğeniyi kaldır' : 'Beğen'), label: Text(_n(1) == 0 ? 'Beğen' : '${_n(1)}', style: TextStyle(color: c.onSurface))),
            TextButton.icon(onPressed: onComments, icon: Icon(Icons.mode_comment_outlined, color: c.onSurface, size: 24), label: Text(comments == 0 ? 'Yorum yap' : '$comments yorum', style: TextStyle(color: c.onSurface))),
          ]),
        ),
      ]),
    );
  }

  Widget _event(BuildContext context) {
    final t = Theme.of(context).textTheme, at = DateTime.tryParse('${x['starts_at']}')?.toLocal() ?? DateTime.now();
    final closed = x['closed'] == true, past = at.isBefore(DateTime.now()), cap = (x['capacity'] as num?)?.toInt(), coming = _n(1), mine = (x['mine'] as num?)?.toInt();
    final faces = [for (final p in (x['going'] as List?) ?? const []) p as Map];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Palet.navy, borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 58,
              padding: const EdgeInsets.symmetric(vertical: 7),
              decoration: BoxDecoration(color: Palet.cream, borderRadius: BorderRadius.circular(14)),
              child: Column(children: [Text('${at.day}', style: display(30, color: Palet.navy, height: 1)), Text(monthsShort[at.month - 1], style: const TextStyle(color: Palet.navy, fontSize: 14, fontWeight: FontWeight.w700, height: 1.1))]),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${x['body']}', style: display(25, color: Colors.white)),
                const SizedBox(height: 4),
                Text(eventTime(at), style: const TextStyle(color: Colors.white, fontSize: 15)),
                if ('${x['place'] ?? ''}'.isNotEmpty) Text('${x['place']}', style: const TextStyle(color: Palet.cream, fontSize: 15)),
              ]),
            ),
          ]),
          const SizedBox(height: 14),
          InkWell(
            onTap: coming == 0 ? null : onPeople,
            child: Row(children: [
              if (faces.isNotEmpty)
                SizedBox(width: 24.0 * faces.length + 18, height: 34, child: Stack(children: [for (final (i, f) in faces.indexed) Positioned(left: i * 24.0, child: Container(padding: const EdgeInsets.all(2), decoration: const BoxDecoration(color: Palet.navy, shape: BoxShape.circle), child: Avatar(name: '${f['name']}', url: '${f['avatar'] ?? ''}', size: 30)))])),
              Expanded(child: Text(closed ? 'Etkinlik iptal edildi' : coming == 0 ? 'Henüz kimse katılmadı' : cap == null ? '$coming kişi geliyor' : coming >= cap ? '$cap kişilik kadro doldu' : '$coming kişi geliyor, ${cap - coming} yer var', style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600))),
            ]),
          ),
          if (!closed && !past) ...[
            const SizedBox(height: 12),
            Row(children: [
              for (final (v, label) in const [(1, 'Geliyorum'), (0, 'Gelemem')])
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(left: v == 1 ? 0 : 10),
                    child: mine == v
                        ? FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: Palet.cream, foregroundColor: Palet.navy, minimumSize: const Size(0, 46), padding: const EdgeInsets.symmetric(horizontal: 8)), onPressed: () => onVote(v), icon: const Icon(Icons.check_rounded, size: 20), label: FittedBox(child: Text(label)))
                        : OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white60, width: 1.5), minimumSize: const Size(0, 46), padding: const EdgeInsets.symmetric(horizontal: 8)), onPressed: () => onVote(v), child: FittedBox(child: Text(label, style: t.titleSmall?.copyWith(color: Colors.white)))),
                  ),
                ),
            ]),
          ],
        ]),
      ),
    );
  }

  Widget _poll(BuildContext context) {
    final c = Theme.of(context).colorScheme, options = [for (final o in (x['options'] as List?) ?? const []) '$o'], mine = (x['mine'] as num?)?.toInt(), closed = x['closed'] == true;
    final total = [for (var i = 0; i < options.length; i++) _n(i)].fold(0, (a, b) => a + b), show = mine != null || closed;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (i, o) in options.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              clipBehavior: Clip.antiAlias,
              color: c.surface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: mine == i ? c.primary : c.outline, width: 1.5)),
              child: InkWell(
                onTap: closed ? null : () => onVote(i),
                child: Stack(children: [
                  if (show) Positioned.fill(child: Align(alignment: Alignment.centerLeft, child: AnimatedFractionallySizedBox(duration: const Duration(milliseconds: 300), widthFactor: total == 0 ? 0 : _n(i) / total, heightFactor: 1, child: ColoredBox(color: c.primaryContainer)))),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                    child: Row(children: [
                      Expanded(child: Text(o, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
                      if (mine == i) Padding(padding: const EdgeInsets.only(right: 8), child: Icon(Icons.check_circle_rounded, size: 19, color: c.primary)),
                      if (show) Text('%${total == 0 ? 0 : (_n(i) * 100 / total).round()}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        Text(closed ? '$total oy, anket bitti' : '$total oy', style: Theme.of(context).textTheme.bodySmall),
      ]),
    );
  }
}

class _Comments extends StatefulWidget {
  const _Comments({required this.item, required this.joined, required this.manager});
  final _Row item;
  final bool joined, manager;
  @override
  State<_Comments> createState() => _CommentsState();
}

class _CommentsState extends State<_Comments> {
  final _text = TextEditingController(), _people = <String, _Row>{};
  List<_Row>? _list;
  bool _busy = false, _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await _db.from('community_item_comments').select('id,user_id,body,created_at').eq('item_id', widget.item['id']).order('created_at', ascending: true).limit(300);
      final need = {for (final x in r) '${x['user_id']}'}.where((i) => !_people.containsKey(i)).toList();
      if (need.isNotEmpty) {
        for (final p in await _db.from('profiles').select('id,display_name,username,avatar_url').inFilter('id', need)) {
          _people['${p['id']}'] = p;
        }
      }
      if (mounted) setState(() => (_list = r, _failed = false));
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _send() async {
    final v = _text.text.trim();
    if (v.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      await SanctionGuard(_db).ensureCanWrite();
      await _db.from('community_item_comments').insert({'item_id': widget.item['id'], 'user_id': _db.auth.currentUser!.id, 'body': v});
      _text.clear();
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, e is SanctionWriteException ? e.message : 'Yorum gönderilemedi. Yazın duruyor.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _hold(_Row x, String name) async {
    final mine = x['user_id'] == _db.auth.currentUser?.id;
    if (mine || widget.manager) {
      if (!await askConfirm(context, title: 'Yorum silinsin mi?', yes: 'Sil', danger: true)) return;
      try {
        await _db.from('community_item_comments').delete().eq('id', x['id']);
        await _load();
      } catch (_) {
        if (mounted) showMessage(context, 'Yorum silinemedi.');
      }
    } else {
      await reportContent(context, target: 'Yorum', type: 'community_comment', id: '${x['id']}', snapshot: {'content': x['body'], 'user_id': x['user_id']});
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme, list = _list;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .72,
        child: Column(children: [
          Text('Yorumlar', style: t.titleLarge),
          Expanded(
            child: _failed
                ? EmptyNote(text: 'Yorumlar yüklenemedi.', action: 'Tekrar dene', onAction: _load)
                : list == null
                    ? const Center(child: CircularProgressIndicator())
                    : list.isEmpty
                        ? const EmptyNote(text: 'Henüz yorum yok.')
                        : ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
                            for (final x in list)
                              Builder(builder: (_) {
                                final p = _people['${x['user_id']}'], name = '${p?['display_name'] ?? p?['username'] ?? 'Üye'}';
                                return InkWell(
                                  onLongPress: () => _hold(x, name),
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(16, 9, 4, 9),
                                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Avatar(name: name, url: '${p?['avatar_url'] ?? ''}', size: 38, onTap: () => context.push('/user/${x['user_id']}')),
                                      const SizedBox(width: 11),
                                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('$name, ${_ago(x['created_at'])}', style: t.labelMedium), RichBody('${x['body']}', style: const TextStyle(fontSize: 16, height: 1.35))])),
                                      IconButton(tooltip: 'Yorum seçenekleri', onPressed: () => _hold(x, name), icon: Icon(x['user_id'] == _db.auth.currentUser?.id || widget.manager ? Icons.delete_outline_rounded : Icons.flag_outlined, size: 20)),
                                    ]),
                                  ),
                                );
                              }),
                          ]),
          ),
          if (widget.joined)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 6, 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(child: TextField(controller: _text, minLines: 1, maxLines: 4, maxLength: 600, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(hintText: 'Yorum yaz', counterText: ''))),
                  IconButton.filled(tooltip: 'Gönder', onPressed: _busy ? null : _send, icon: const Icon(Icons.arrow_upward_rounded)),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Topluluğa gönderi, etkinlik ya da anket.
class CommunityComposer extends StatefulWidget {
  const CommunityComposer({super.key, required this.community, required this.kind});
  final String community, kind;
  @override
  State<CommunityComposer> createState() => _ComposerState();
}

class _ComposerState extends State<CommunityComposer> {
  final _text = TextEditingController(), _place = TextEditingController(), _cap = TextEditingController();
  final _options = [TextEditingController(), TextEditingController()], _photos = <XFile>[], _bytes = <Uint8List>[];
  late DateTime _at;
  bool _busy = false, _done = false;
  String? _error;
  String get kind => widget.kind;

  @override
  void initState() {
    super.initState();
    final n = DateTime.now().add(const Duration(days: 1));
    _at = DateTime(n.year, n.month, n.day, 21);
  }

  @override
  void dispose() {
    for (final c in [_text, _place, _cap, ..._options]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _addPhotos() async {
    final left = 6 - _photos.length;
    if (left < 2) {
      final f = left == 0 ? null : await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 86, maxWidth: 1600, maxHeight: 2000);
      return f == null ? null : _take([f]);
    }
    await _take(await ImagePicker().pickMultiImage(imageQuality: 86, maxWidth: 1600, maxHeight: 2000, limit: left));
  }

  Future<void> _take(List<XFile> f) async {
    final b = [for (final x in f.take(6 - _photos.length)) (x, await x.readAsBytes())];
    if (mounted) {
      setState(() {
        for (final (x, y) in b) {
          _photos.add(x);
          _bytes.add(y);
        }
      });
    }
  }

  Future<void> _when() async {
    final now = DateTime.now();
    final d = await showDatePicker(context: context, firstDate: now, lastDate: now.add(const Duration(days: 365)), initialDate: _at);
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (t != null && mounted) setState(() => _at = DateTime(d.year, d.month, d.day, t.hour, t.minute));
  }

  Future<void> _send() async {
    final body = _text.text.trim(), options = [for (final o in _options) if (o.text.trim().isNotEmpty) o.text.trim()], cap = int.tryParse(_cap.text.trim());
    final e = switch (kind) {
      'event' => body.length < 3 ? 'Etkinliğin adını yaz.' : _at.isBefore(DateTime.now()) ? 'İleri bir saat seç.' : _cap.text.trim().isNotEmpty && (cap == null || cap < 2 || cap > 1000) ? 'Kişi sayısı 2 ile 1000 arasında olmalı.' : null,
      'poll' => body.length < 3 ? 'Soruyu yaz.' : options.length < 2 ? 'En az iki seçenek yaz.' : null,
      _ => body.isEmpty && _photos.isEmpty ? 'Bir şey yaz ya da fotoğraf ekle.' : null,
    };
    if (e != null) return setState(() => _error = e);
    FocusScope.of(context).unfocus();
    setState(() => (_busy = true, _error = null));
    final uid = _db.auth.currentUser!.id;
    try {
      await SanctionGuard(_db).ensureCanWrite();
      final urls = await Future.wait([
        for (final f in _photos)
          uploadXFileToStorage(file: f, bucket: 'post-media', folder: uid, extension: const {'png', 'webp'}.contains(f.name.split('.').last.toLowerCase()) ? f.name.split('.').last.toLowerCase() : 'jpg', maxBytes: 12 * 1024 * 1024),
      ]);
      await _db.from('community_items').insert({
        'community_id': widget.community,
        'user_id': uid,
        'kind': kind,
        'body': body,
        if (urls.isNotEmpty) ...{'media_urls': urls, 'media_ratio': await photoRatio(_bytes.first)},
        if (kind == 'poll') 'options': options,
        if (kind == 'event') ...{'starts_at': _at.toUtc().toIso8601String(), if (_place.text.trim().isNotEmpty) 'place': _place.text.trim(), if (cap != null) 'capacity': cap},
      });
      if (!mounted) return;
      setState(() => _done = true);
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => (_busy = false, _error = e is SanctionWriteException ? e.message : 'Paylaşılamadı. Yazdıkların duruyor, tekrar dene.'));
    }
  }

  bool get _dirty => !_done && (_text.text.trim().isNotEmpty || _photos.isNotEmpty);

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_dirty && !_busy,
        onPopInvokedWithResult: (did, _) async {
          if (did || _busy) return;
          if (await askConfirm(context, title: 'Yazdıkların silinsin mi?', yes: 'Sil ve çık') && context.mounted) {
            setState(() => _done = true);
            WidgetsBinding.instance.addPostFrameCallback((_) => context.mounted ? Navigator.pop(context) : null);
          }
        },
        child: Scaffold(
          appBar: PageHeader(title: switch (kind) { 'event' => 'Etkinlik aç', 'poll' => 'Anket aç', _ => 'Toplulukta paylaş' }, close: true),
          body: AbsorbPointer(
            absorbing: _busy,
            child: Column(children: [
              if (_busy) const LinearProgressIndicator(minHeight: 2),
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 28), children: [
                  TextField(
                    controller: _text,
                    autofocus: true,
                    onChanged: (_) => setState(() {}),
                    minLines: kind == 'post' ? 5 : 1,
                    maxLines: kind == 'post' ? 12 : 3,
                    maxLength: kind == 'post' ? 2000 : 160,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(labelText: switch (kind) { 'event' => 'Ne yapıyorsunuz?', 'poll' => 'Soru', _ => null }, hintText: switch (kind) { 'event' => 'Salı halı saha maçı', 'poll' => 'Maçı nerede izleyelim?', _ => 'Topluluğa ne söylemek istersin?' }, counterText: ''),
                  ),
                  const SizedBox(height: 14),
                  if (kind == 'event') ...[
                    ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.schedule_rounded), title: const Text('Ne zaman?'), subtitle: Text(eventTime(_at)), trailing: const Icon(Icons.chevron_right_rounded), onTap: _when),
                    const SizedBox(height: 8),
                    TextField(controller: _place, maxLength: 120, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Nerede?', hintText: 'Saha, kafe ya da adres', counterText: '')),
                    const SizedBox(height: 14),
                    TextField(controller: _cap, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Kaç kişilik? (isteğe bağlı)', helperText: 'Dolunca yeni katılım alınmaz.')),
                    const SizedBox(height: 10),
                    Text('Üyelere bildirim gider. Gelenlere başlamadan bir saat önce hatırlatılır.', style: Theme.of(context).textTheme.bodyMedium),
                  ],
                  if (kind == 'poll') ...[
                    for (final (i, o) in _options.indexed)
                      Padding(padding: const EdgeInsets.only(bottom: 10), child: TextField(controller: o, maxLength: 60, decoration: InputDecoration(labelText: '${i + 1}. seçenek', counterText: '', suffixIcon: i < 2 ? null : IconButton(tooltip: 'Seçeneği kaldır', onPressed: () => setState(() => _options.removeAt(i).dispose()), icon: const Icon(Icons.close_rounded))))),
                    if (_options.length < 6) Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: () => setState(() => _options.add(TextEditingController())), child: const Text('Seçenek ekle'))),
                  ],
                  if (kind == 'post') ...[
                    if (_bytes.isNotEmpty)
                      SizedBox(
                        height: 130,
                        child: ListView(scrollDirection: Axis.horizontal, children: [
                          for (final (i, b) in _bytes.indexed)
                            Padding(
                              padding: const EdgeInsets.only(right: 10),
                              child: Stack(children: [
                                ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.memory(b, width: 110, height: 130, fit: BoxFit.cover, cacheHeight: 390)),
                                Positioned(right: 0, top: 0, child: IconButton(tooltip: 'Fotoğrafı kaldır', onPressed: () => setState(() => (_photos.removeAt(i), _bytes.removeAt(i))), icon: CircleAvatar(radius: 14, backgroundColor: Colors.black.withValues(alpha: .65), child: const Icon(Icons.close_rounded, size: 18, color: Colors.white)))),
                              ]),
                            ),
                        ]),
                      ),
                    if (_photos.length < 6) Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: _addPhotos, icon: const Icon(Icons.add_photo_alternate_outlined), label: const Text('Fotoğraf ekle'))),
                  ],
                  if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 16))),
                  const SizedBox(height: 18),
                  FilledButton(onPressed: _busy ? null : _send, child: Text(switch (kind) { 'event' => 'Etkinliği aç', 'poll' => 'Anketi aç', _ => 'Paylaş' })),
                ]),
              ),
            ]),
          ),
        ),
      );
}
