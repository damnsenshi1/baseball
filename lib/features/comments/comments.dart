import 'dart:async';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../stories/story_widgets.dart';
import '../../core/design/bb.dart';
import '../../core/social/mention_text_field.dart';
import '../../core/social/rich_body.dart';
import '../auth/data/account_switcher.dart';
import '../feed/models/feed_item.dart';
import '../feed/providers/feed_providers.dart';
import '../feed/widgets/post_media.dart';
import '../gamification/gamification_providers.dart';
import '../moderation/report_dialog.dart';
import '../moderation/sanction_guard.dart';
import '../social/data/social_repository.dart';

/// Bir gönderinin yorumları. Yazma, beğenme ve silme önce ekranda olur.
class CommentsNotifier extends FamilyAsyncNotifier<List<CommentItem>, String> {
  SocialRepository get _repo => ref.read(socialRepositoryProvider);

  @override
  Future<List<CommentItem>> build(String arg) async {
    ref.watch(authScopeProvider);
    final list = await _repo.getComments(arg);
    ref.read(postStateProvider.notifier).comments(arg, list.length);
    return list;
  }

  void _set(List<CommentItem> v) {
    state = AsyncData(v);
    ref.read(postStateProvider.notifier).comments(arg, v.length);
  }

  Future<void> reload() async => _set(await _repo.getComments(arg));

  Future<void> add(String text, {String parentId = '', Uint8List? photo, String ext = 'jpg'}) async {
    await _repo.addComment(arg, text, parentId: parentId, media: photo, mediaExt: ext);
    await reload();
  }

  Future<bool> like(CommentItem c) async {
    void put(bool liked, int count) => _set([
          for (final x in state.valueOrNull ?? const <CommentItem>[]) x.id == c.id ? x.withLike(liked, count) : x,
        ]);
    put(!c.likedByMe, (c.likeCount + (c.likedByMe ? -1 : 1)).clamp(0, 1 << 30));
    try {
      await _repo.toggleCommentLike(c.id, c.likedByMe);
      return true;
    } catch (_) {
      put(c.likedByMe, c.likeCount);
      return false;
    }
  }

  Future<bool> remove(CommentItem c) async {
    final before = state.valueOrNull ?? const <CommentItem>[];
    _set([for (final x in before) if (x.id != c.id && x.parentId != c.id) x]);
    try {
      await _repo.deleteComment(c.id);
      return true;
    } catch (_) {
      _set(before);
      return false;
    }
  }
}

final commentsProvider = AsyncNotifierProvider.family<CommentsNotifier, List<CommentItem>, String>(CommentsNotifier.new);

/// Yorumları alttan açılan sayfada gösterir (akış ve kısa video).
Future<void> showComments(BuildContext context, FeedItem item) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: .68,
          minChildSize: .4,
          maxChildSize: 1,
          snap: true,
          snapSizes: const [.68],
          builder: (_, scroll) => CommentsView(
            item: item,
            controller: scroll,
            header: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 6, 4),
                  child: Row(children: [
                    Expanded(child: Text('Yorumlar', style: Theme.of(sheet).textTheme.titleLarge)),
                    IconButton(tooltip: 'Kapat', onPressed: () => Navigator.pop(sheet), icon: const Icon(Icons.close_rounded)),
                  ]),
                ),
              ),
            ],
          ),
        ),
      ),
    );

class CommentsView extends ConsumerStatefulWidget {
  const CommentsView({super.key, required this.item, this.header = const [], this.controller, this.focusNode, this.onRefresh});
  final FeedItem item;
  final List<Widget> header;
  final ScrollController? controller;
  final FocusNode? focusNode;
  final Future<void> Function()? onRefresh;

  @override
  ConsumerState<CommentsView> createState() => _CommentsViewState();
}

class _CommentsViewState extends ConsumerState<CommentsView> {
  final _text = TextEditingController();
  late final _focus = widget.focusNode ?? FocusNode();
  final _open = <String>{};
  CommentItem? _reply;
  XFile? _photo;
  Uint8List? _photoBytes;
  bool _sending = false;

  static const _quick = ['❤️', '🔥', '👏', '💪', '⚽', '🏆', '😂', '😮'];
  String get _id => widget.item.id;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_changed);
    _text.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focus.removeListener(_changed);
    if (widget.focusNode == null) _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _replyTo(CommentItem c) {
    setState(() => _reply = c);
    if (c.username.isNotEmpty && c.userId != Supabase.instance.client.auth.currentUser?.id && !_text.text.contains('@${c.username}')) {
      _text.text = '@${c.username} ${_text.text}';
      _text.selection = TextSelection.collapsed(offset: _text.text.length);
    }
    _focus.requestFocus();
  }

  Future<void> _pick() async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 1600);
    if (f == null) return;
    final b = await f.readAsBytes();
    if (mounted) {
      setState(() {
        _photo = f;
        _photoBytes = b;
      });
    }
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (_sending || (text.isEmpty && _photoBytes == null)) return;
    setState(() => _sending = true);
    final r = _reply;
    final parent = r == null ? '' : (r.parentId.isNotEmpty ? r.parentId : r.id);
    try {
      await ref.read(commentsProvider(_id).notifier).add(text, parentId: parent, photo: _photoBytes, ext: _photo?.name.split('.').last ?? 'jpg');
      ref.read(gamificationProvider.notifier).track('daily_comments');
      ref.read(gamificationProvider.notifier).track('comments');
      if (!mounted) return;
      _text.clear();
      _focus.unfocus();
      setState(() {
        if (parent.isNotEmpty) _open.add(parent);
        _reply = null;
        _photo = null;
        _photoBytes = null;
      });
    } catch (e) {
      if (mounted) showMessage(context, e is SanctionWriteException ? e.message : 'Yorum gönderilemedi. Yazın duruyor, tekrar dene.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _menu(CommentItem c) async {
    final me = Supabase.instance.client.auth.currentUser?.id;
    final mine = c.userId == me;
    final red = Theme.of(context).colorScheme.error;
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (c.body.isNotEmpty) ListTile(leading: const Icon(Icons.copy_rounded), title: const Text('Kopyala'), onTap: () => Navigator.pop(s, 'copy')),
          if (c.hidden && !mine) ListTile(leading: const Icon(Icons.visibility_outlined), title: const Text('Yorumu herkese göster'), onTap: () => Navigator.pop(s, 'approve')),
          if (mine) ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Düzenle'), onTap: () => Navigator.pop(s, 'edit')),
          if (!mine) ListTile(leading: Icon(Icons.flag_outlined, color: red), title: Text('Şikâyet et', style: TextStyle(color: red)), onTap: () => Navigator.pop(s, 'report')),
          if (mine || widget.item.userId == me) ListTile(leading: Icon(Icons.delete_outline_rounded, color: red), title: Text('Sil', style: TextStyle(color: red)), onTap: () => Navigator.pop(s, 'delete')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (v == null || !mounted) return;
    final n = ref.read(commentsProvider(_id).notifier);
    switch (v) {
      case 'copy':
        await Clipboard.setData(ClipboardData(text: c.body));
        if (mounted) showMessage(context, 'Yorum kopyalandı.');
      case 'approve':
        try {
          await ref.read(socialRepositoryProvider).approveComment(c.id);
          await n.reload();
        } catch (_) {
          if (mounted) showMessage(context, 'Yorum gösterilemedi. Tekrar dene.');
        }
      case 'delete':
        if (!await n.remove(c) && mounted) showMessage(context, 'Yorum silinemedi. Tekrar dene.');
      case 'edit':
        final text = await showModalBottomSheet<String>(context: context, isScrollControlled: true, builder: (_) => _EditComment(text: c.body));
        if (text == null || text.trim().isEmpty) return;
        try {
          await ref.read(socialRepositoryProvider).updateComment(c.id, text);
          await n.reload();
        } catch (_) {
          if (mounted) showMessage(context, 'Yorum güncellenemedi. Tekrar dene.');
        }
      case 'report':
        final r = await showReportDialog(context, target: 'Yorum', reasons: const ['İstenmeyen içerik', 'Taciz ya da hakaret', 'Nefret söylemi', 'Uygunsuz içerik', 'Diğer']);
        if (r == null) return;
        final ok = await ref.read(socialRepositoryProvider).reportComment(c.id, reason: r.reason, details: r.details);
        if (mounted) showMessage(context, ok ? 'Şikâyetin alındı. Destek bölümünden takip edebilirsin.' : 'Şikâyet gönderilemedi. Tekrar dene.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final comments = ref.watch(commentsProvider(_id));
    final list = CustomScrollView(
      controller: widget.controller,
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        ...widget.header,
        ...comments.when(
          skipError: true,
          loading: () => const [SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())))],
          error: (_, __) => [
            SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(24), child: Center(child: TextButton(onPressed: () => ref.invalidate(commentsProvider(_id)), child: const Text('Yorumlar yüklenemedi. Tekrar dene'))))),
          ],
          data: (all) {
            if (all.isEmpty) {
              return [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(32, 36, 32, 36),
                    child: Text(widget.item.commentsLocked ? 'Yorumlar yönetim tarafından kapatıldı.' : widget.item.allowComments ? 'Henüz yorum yok. İlk yorumu sen yaz.' : 'Bu gönderide yorumlar kapalı.', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                  ),
                ),
              ];
            }
            final me = Supabase.instance.client.auth.currentUser?.id;
            // Yazan kişi yorumunun gizlendiğini bilmez; gönderi sahibi ayrı bölümde görür.
            final held = [for (final x in all) if (x.hidden && x.userId != me) x];
            final roots = [for (final x in all) if (x.parentId.isEmpty && !held.contains(x)) x]..sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
            final replies = <String, List<CommentItem>>{};
            for (final x in all) {
              if (x.parentId.isNotEmpty && !held.contains(x)) (replies[x.parentId] ??= []).add(x);
            }
            return [
              if (held.isNotEmpty)
                SliverToBoxAdapter(
                  child: ExpansionTile(
                    leading: const Icon(Icons.visibility_off_outlined),
                    title: Text('Gizlenen yorumlar (${held.length})'),
                    subtitle: const Text('Bunları yalnızca sen görüyorsun.'),
                    children: [for (final x in held) _tile(x)],
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.only(top: 6, bottom: 16),
                sliver: SliverList.builder(
                  itemCount: roots.length,
                  itemBuilder: (_, i) {
                    final r = roots[i];
                    final sub = replies[r.id] ?? const <CommentItem>[];
                    final open = sub.length == 1 || _open.contains(r.id);
                    return Column(key: ValueKey(r.id), crossAxisAlignment: CrossAxisAlignment.start, children: [
                      _tile(r),
                      if (open) for (final x in sub) _tile(x, reply: true),
                      if (sub.length > 1)
                        Padding(
                          padding: const EdgeInsets.only(left: 60),
                          child: TextButton(onPressed: () => setState(() => open ? _open.remove(r.id) : _open.add(r.id)), child: Text(open ? 'Yanıtları gizle' : '${sub.length} yanıtı gör')),
                        ),
                    ]);
                  },
                ),
              ),
            ];
          },
        ),
      ],
    );
    return Column(children: [
      Expanded(child: widget.onRefresh == null ? list : RefreshIndicator(onRefresh: widget.onRefresh!, child: list)),
      if (!widget.item.commentsLocked && (widget.item.allowComments || widget.item.userId == Supabase.instance.client.auth.currentUser?.id)) _composer(context) else if (comments.valueOrNull?.isNotEmpty ?? false) SafeArea(top: false, child: Padding(padding: const EdgeInsets.all(14), child: Text('Bu gönderi yeni yorumlara kapalı.', style: Theme.of(context).textTheme.bodyMedium))),
    ]);
  }

  Widget _tile(CommentItem c, {bool reply = false}) {
    final s = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    void profile() => context.push('/user/${c.userId}');
    return InkWell(
      onLongPress: () => _menu(c),
      child: Padding(
        padding: EdgeInsets.fromLTRB(reply ? 68 : 16, 8, 6, 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          StoryAvatar(userId: c.userId, name: c.author, url: c.avatarUrl, size: reply ? 32 : 40, onTap: profile),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: GestureDetector(onTap: profile, child: Text(c.author, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall))),
                const SizedBox(width: 6),
                Text(shortAgo(c.createdAt), style: t.bodySmall),
              ]),
              if (c.body.isNotEmpty) RichBody(c.body, collapsedLines: 6),
              if (c.mediaUrl.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: GestureDetector(
                    onTap: () => showPhotoViewer(context, [c.mediaUrl]),
                    child: ClipRRect(borderRadius: BorderRadius.circular(12), child: CachedNetworkImage(imageUrl: c.mediaUrl, width: 170, height: 170, fit: BoxFit.cover, memCacheWidth: 510, errorWidget: (_, __, ___) => const SizedBox(width: 170, height: 60, child: Center(child: Text('Fotoğraf açılamadı'))))),
                  ),
                ),
              Row(children: [
                InkWell(
                  onTap: () => _replyTo(c),
                  child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text('Yanıtla', style: t.labelMedium?.copyWith(color: s.onSurfaceVariant))),
                ),
                const SizedBox(width: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _menu(c),
                  child: Padding(padding: const EdgeInsets.all(8), child: Icon(Icons.more_horiz_rounded, size: 18, color: s.onSurfaceVariant, semanticLabel: 'Yorum seçenekleri')),
                ),
              ]),
            ]),
          ),
          Semantics(
            button: true,
            label: c.likedByMe ? 'Yorum beğenisini kaldır' : 'Yorumu beğen',
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: () async {
                HapticFeedback.lightImpact();
                final ok = await ref.read(commentsProvider(_id).notifier).like(c);
                if (!ok && mounted) showMessage(context, 'Beğeni kaydedilemedi.');
              },
              child: SizedBox(
                width: 44,
                height: 50,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(c.likedByMe ? Icons.favorite_rounded : Icons.favorite_border_rounded, size: 20, color: c.likedByMe ? s.tertiary : s.onSurfaceVariant),
                  if (c.likeCount > 0) Text(compactCount(c.likeCount), style: t.labelSmall?.copyWith(height: 1.3)),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _composer(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final empty = _text.text.trim().isEmpty && _photoBytes == null;
    final target = _reply?.author ?? '';
    final hint = target.isEmpty ? 'Yorum yaz' : '$target için yanıt yaz';
    return Material(
      color: s.surface,
      child: Container(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: s.outlineVariant))),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (_focus.hasFocus)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                child: Row(children: [
                  for (final e in _quick)
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          final sel = _text.selection;
                          final at = sel.isValid ? sel.start : _text.text.length;
                          _text.value = TextEditingValue(text: _text.text.replaceRange(at, sel.isValid ? sel.end : at, e), selection: TextSelection.collapsed(offset: at + e.length));
                        },
                        child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(e, textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, height: 1.2))),
                      ),
                    ),
                ]),
              ),
            if (_reply != null)
              Padding(
                padding: const EdgeInsets.only(left: 16),
                child: Row(children: [
                  Expanded(child: Text('$target kişisine yanıt', maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall)),
                  IconButton(tooltip: 'Yanıttan vazgeç', onPressed: () => setState(() => _reply = null), icon: const Icon(Icons.close_rounded, size: 20)),
                ]),
              ),
            if (_photoBytes != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Row(children: [
                  ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(_photoBytes!, width: 64, height: 64, fit: BoxFit.cover)),
                  const Spacer(),
                  TextButton(onPressed: () => setState(() => _photo = _photoBytes = null), child: const Text('Fotoğrafı kaldır')),
                ]),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 10, 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                IconButton(tooltip: 'Fotoğraf ekle', onPressed: _sending ? null : _pick, icon: const Icon(Icons.image_outlined)),
                Expanded(
                  child: MentionTextField(
                    controller: _text,
                    focusNode: _focus,
                    maxLines: 5,
                    maxLength: 1000,
                    hintText: hint,
                    decoration: InputDecoration(
                      hintText: hint,
                      hintMaxLines: 1,
                      counterText: '',
                      isDense: true,
                      filled: true,
                      fillColor: s.surfaceContainerLow,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide(color: s.primary, width: 1.5)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'Yorumu gönder',
                  onPressed: empty || _sending ? null : _send,
                  style: IconButton.styleFrom(backgroundColor: s.primary, foregroundColor: s.onPrimary),
                  icon: _sending ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: s.primary)) : const Icon(Icons.arrow_upward_rounded),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _EditComment extends StatefulWidget {
  const _EditComment({required this.text});
  final String text;
  @override
  State<_EditComment> createState() => _EditCommentState();
}

class _EditCommentState extends State<_EditComment> {
  late final _c = TextEditingController(text: widget.text);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Yorumu düzenle', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            TextField(controller: _c, autofocus: true, minLines: 2, maxLines: 6, maxLength: 1000),
            const SizedBox(height: 8),
            FilledButton(onPressed: () => Navigator.pop(context, _c.text), child: const Text('Kaydet')),
          ]),
        ),
      );
}
