import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/design/bb.dart';
import '../../../core/social/collection_picker.dart';
import '../../../core/social/share_sheet.dart';
import '../../moderation/report_dialog.dart';
import '../../news/news_share_bus.dart';
import '../../shared/models/sport_category.dart';
import '../../social/data/social_repository.dart';
import '../../social/providers/follow_providers.dart';
import '../../v23/v23_social_repository.dart';
import '../data/posts_repository.dart';
import '../models/feed_item.dart';
import '../providers/feed_providers.dart';

/// Eski kayıtlarda metnin başına eklenen teknik bilgileri ayıklar.
String cleanPostText(String raw) {
  final v = raw.trim();
  if (NewsShareDraft.decode(v) != null) return NewsShareDraft.comment(v).trim();
  if (!v.contains('|||')) return v;
  final parts = v.split('|||').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
  return parts.isEmpty ? v : parts.last;
}

const visibilityLabels = {'public': 'Herkese açık', 'followers': 'Takipçiler', 'close_friends': 'Yakın arkadaşlar', 'only_me': 'Sadece ben'};
const visibilityIcons = {'public': Icons.public_rounded, 'followers': Icons.people_outline_rounded, 'close_friends': Icons.star_outline_rounded, 'only_me': Icons.lock_outline_rounded};

const _offline = 'Kaydedilemedi. Bağlantını kontrol edip tekrar dene.';

/// Etkileşim düğmeleri: her ekranda aynı davranış.
class PostActions {
  PostActions(this.context, this.ref, this.item);
  final BuildContext context;
  final WidgetRef ref;
  final FeedItem item;

  PostStateNotifier get _s => ref.read(postStateProvider.notifier);
  void _failed(bool ok) {
    if (!ok && context.mounted) showMessage(context, _offline);
  }

  Future<void> like({bool only = false}) async {
    HapticFeedback.lightImpact();
    _failed(await _s.like(item, only: only));
  }

  Future<void> repost() async {
    if (item.visibility != 'public' && !_s.of(item).reposted) {
      showMessage(context, 'Yalnızca herkese açık gönderiler yeniden paylaşılabilir.');
      return;
    }
    HapticFeedback.lightImpact();
    final was = _s.of(item).reposted;
    final ok = await _s.repost(item);
    if (!context.mounted) return;
    showMessage(context, !ok ? _offline : was ? 'Yeniden paylaşım kaldırıldı.' : 'Yeniden paylaştın.');
  }

  Future<void> save() async {
    HapticFeedback.lightImpact();
    final was = _s.of(item).saved;
    final ok = await _s.save(item);
    if (!context.mounted) return;
    if (!ok) return showMessage(context, _offline);
    if (!was) showMessage(context, 'Kaydedildi.', action: 'Koleksiyona ekle', onAction: collect);
  }

  Future<void> share() => showPostShareSheet(context, postId: item.id, author: item.author, text: cleanPostText(item.body));

  Future<void> collect() async {
    if (!context.mounted) return;
    try {
      final picked = await pickCollection(context, ref);
      if (picked == null) return;
      await ref.read(v23SocialRepositoryProvider).addUniversalCollectionItem(
        collectionId: picked['id'].toString(),
        itemType: item.isVideo ? 'reel' : 'post',
        sourceId: item.id,
        metadata: {'author': item.author, 'body': cleanPostText(item.body), 'media_url': item.isVideo ? item.coverUrl : item.imageUrl},
      );
      ref.invalidate(collectionsProvider);
      if (context.mounted) showMessage(context, '${picked['name']} koleksiyonuna eklendi.');
    } catch (_) {
      if (context.mounted) showMessage(context, _offline);
    }
  }

  void _dropFromFeeds() {
    for (final p in [feedItemsProvider, sportFeedProvider, followingFeedProvider, videoFeedProvider]) {
      if (ref.exists(p)) ref.read(p.notifier).remove(item.id);
    }
    ref.invalidate(myPostsProvider);
    ref.invalidate(profileStatsProvider);
  }

  Future<void> menu({VoidCallback? onRemoved}) async {
    final uid = Supabase.instance.client.auth.currentUser?.id;
    final mine = uid == item.userId;
    final follow = ref.read(followsProvider)[item.userId] ?? (item.isFollowing ? Follow.following : Follow.none);
    final red = Theme.of(context).colorScheme.error;
    final v = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) {
        Widget row(String value, IconData icon, String label, {bool danger = false}) => ListTile(
              leading: Icon(icon, color: danger ? red : null),
              title: Text(label, style: danger ? TextStyle(color: red) : null),
              onTap: () => Navigator.pop(sheet, value),
            );
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              row('collection', Icons.bookmarks_outlined, 'Koleksiyona ekle'),
              row('share', Icons.send_outlined, 'Paylaş'),
              if (mine) ...[
                row('pin', item.isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined, item.isPinned ? 'Sabitlemeyi kaldır' : 'Profile sabitle'),
                row('edit', Icons.edit_outlined, 'Düzenle'),
                row('hide', Icons.visibility_off_outlined, 'Gizle'),
                row('delete', Icons.delete_outline_rounded, 'Sil', danger: true),
              ] else ...[
                if (follow == Follow.following) row('unfollow', Icons.person_remove_outlined, '${item.author} takibini bırak'),
                row('hide', Icons.not_interested_rounded, 'İlgilenmiyorum'),
                row('mute', Icons.volume_off_outlined, '${item.author} gönderilerini gösterme'),
                row('block', Icons.block_rounded, 'Engelle', danger: true),
                row('report', Icons.flag_outlined, 'Şikâyet et', danger: true),
              ],
              const SizedBox(height: 8),
            ]),
          ),
        );
      },
    );
    if (v == null || !context.mounted) return;
    final posts = ref.read(postsRepositoryProvider);
    try {
      switch (v) {
        case 'collection':
          await collect();
        case 'share':
          await share();
        case 'pin':
          await posts.setPinned(item.id, !item.isPinned);
          ref.invalidate(myPostsProvider);
          ref.invalidate(feedItemsProvider);
    ref.invalidate(sportFeedProvider);
          if (context.mounted) showMessage(context, item.isPinned ? 'Sabitleme kaldırıldı.' : 'Profilinin en üstüne sabitlendi.');
        case 'edit':
          await _edit();
        case 'hide':
          await posts.hidePost(item.id);
          _dropFromFeeds();
          if (context.mounted) showMessage(context, mine ? 'Gönderi akışından gizlendi.' : 'Bu gönderi bir daha gösterilmeyecek.');
          onRemoved?.call();
        case 'unfollow':
          _failed(await ref.read(followsProvider.notifier).toggle(item.userId, Follow.following));
        case 'mute':
          await ref.read(v23SocialRepositoryProvider).setUserMuted(item.userId, true);
          _dropAuthor();
          if (context.mounted) showMessage(context, '${item.author} artık akışında görünmeyecek.');
          onRemoved?.call();
        case 'block':
          final yes = await _confirm('${item.author} engellensin mi?', 'Birbirinizin gönderilerini göremez, mesajlaşamazsınız. Takip de biter.', 'Engelle');
          if (!yes) return;
          await Supabase.instance.client.from('blocks').upsert({'blocker_id': uid, 'blocked_id': item.userId}, onConflict: 'blocker_id,blocked_id', ignoreDuplicates: true);
          ref.read(followsProvider.notifier).set(item.userId, Follow.none);
          _dropAuthor();
          if (context.mounted) showMessage(context, '${item.author} engellendi.');
          onRemoved?.call();
        case 'report':
          final input = await showReportDialog(context, target: 'Gönderi', reasons: const ['İstenmeyen içerik', 'Taciz ya da nefret', 'Uygunsuz içerik', 'Başkasını taklit ediyor', 'Diğer']);
          if (input == null) return;
          final ok = await posts.reportPost(item.id, input.reason, details: input.details);
          if (context.mounted) showMessage(context, ok ? 'Şikâyetin alındı. Destek bölümünden takip edebilirsin.' : 'Şikâyet gönderilemedi. Tekrar dene.');
        case 'delete':
          if (!await _confirm('Gönderi silinsin mi?', 'Beğenileri ve yorumlarıyla birlikte kalıcı olarak silinir.', 'Sil')) return;
          await posts.deletePost(item.id);
          _dropFromFeeds();
          if (context.mounted) showMessage(context, 'Gönderi silindi.');
          onRemoved?.call();
      }
    } catch (_) {
      if (context.mounted) showMessage(context, _offline);
    }
  }

  void _dropAuthor() {
    for (final p in [feedItemsProvider, sportFeedProvider, followingFeedProvider, videoFeedProvider]) {
      if (ref.exists(p)) ref.read(p.notifier).removeAuthor(item.userId);
    }
  }

  Future<bool> _confirm(String title, String text, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Vazgeç')),
            TextButton(style: TextButton.styleFrom(foregroundColor: Theme.of(d).colorScheme.error), onPressed: () => Navigator.pop(d, true), child: Text(action)),
          ],
        ),
      ) ??
      false;

  Future<void> _edit() async {
    final r = await showModalBottomSheet<({String text, String location, String visibility, SportCategory sport, bool comments})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _EditSheet(item: item),
    );
    if (r == null) return;
    final news = NewsShareDraft.decode(item.body);
    await ref.read(postsRepositoryProvider).updatePost(
          item.id,
          news == null ? r.text : news.encode(comment: r.text),
          sport: r.sport,
          visibility: r.visibility,
          locationLabel: r.location,
          allowComments: r.comments,
        );
    ref.invalidate(feedItemsProvider);
    ref.invalidate(sportFeedProvider);
    ref.invalidate(followingFeedProvider);
    ref.invalidate(myPostsProvider);
    ref.invalidate(postByIdProvider(item.id));
    if (context.mounted) showMessage(context, 'Gönderi güncellendi.');
  }

  void openLikers() => showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => LikersSheet(postId: item.id));
  void openAuthor() => context.push('/user/${item.userId}');
}

class _EditSheet extends StatefulWidget {
  const _EditSheet({required this.item});
  final FeedItem item;
  @override
  State<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends State<_EditSheet> {
  late final _text = TextEditingController(text: cleanPostText(widget.item.body));
  late final _place = TextEditingController(text: widget.item.locationLabel);
  late var _visibility = widget.item.visibility;
  late var _sport = widget.item.sport;
  late var _comments = widget.item.allowComments;

  @override
  void dispose() {
    _text.dispose();
    _place.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Gönderiyi düzenle', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 14),
            TextField(controller: _text, minLines: 3, maxLines: 7, maxLength: 2000, decoration: const InputDecoration(labelText: 'Yazı', alignLabelWithHint: true)),
            const SizedBox(height: 8),
            TextField(controller: _place, maxLength: 120, decoration: const InputDecoration(labelText: 'Konum', counterText: '')),
            const SizedBox(height: 14),
            DropdownButtonFormField<SportCategory>(
              initialValue: _sport,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Spor'),
              items: [for (final x in SportCategory.values) DropdownMenuItem(value: x, child: Text(x == SportCategory.all ? 'Seçilmedi' : x.title))],
              onChanged: (v) => _sport = v ?? SportCategory.all,
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: visibilityLabels.containsKey(_visibility) ? _visibility : 'public',
              decoration: const InputDecoration(labelText: 'Kimler görsün'),
              items: [for (final e in visibilityLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => _visibility = v ?? 'public',
            ),
            SwitchListTile(contentPadding: EdgeInsets.zero, value: _comments, onChanged: (v) => setState(() => _comments = v), title: const Text('Yorumlara izin ver')),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () {
                if (_text.text.trim().isEmpty && widget.item.imageUrl.isEmpty) return;
                Navigator.pop(context, (text: _text.text.trim(), location: _place.text.trim(), visibility: _visibility, sport: _sport, comments: _comments));
              },
              child: const Text('Kaydet'),
            ),
          ]),
        ),
      );
}

/// Beğenenler listesi.
class LikersSheet extends ConsumerWidget {
  const LikersSheet({super.key, required this.postId});
  final String postId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .6,
          child: Column(children: [
            Text('Beğenenler', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Expanded(
              child: ref.watch(_likersProvider(postId)).when(
                    loading: () => const Center(child: CircularProgressIndicator()),
                    error: (_, __) => Center(child: TextButton(onPressed: () => ref.invalidate(_likersProvider(postId)), child: const Text('Yüklenemedi. Tekrar dene'))),
                    data: (people) => people.isEmpty
                        ? const Center(child: Text('Henüz beğeni yok.'))
                        : ListView.builder(
                            itemCount: people.length,
                            itemBuilder: (_, i) {
                              final p = people[i];
                              final id = p['id'].toString(), user = (p['username'] ?? '').toString();
                              final name = (p['display_name'] ?? '').toString().trim().isEmpty ? user : p['display_name'].toString();
                              return ListTile(
                                leading: Avatar(name: name, url: (p['avatar_url'] ?? '').toString(), size: 46),
                                title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                subtitle: user.isEmpty ? null : Text('@$user', maxLines: 1, overflow: TextOverflow.ellipsis),
                                onTap: () => context.push('/user/$id'),
                              );
                            },
                          ),
                  ),
            ),
          ]),
        ),
      );
}

final _likersProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, id) => ref.read(postsRepositoryProvider).likers(id));
