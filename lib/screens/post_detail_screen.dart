import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import '../features/feed/models/feed_item.dart';
import '../features/feed/providers/feed_providers.dart';
import '../features/feed/data/posts_repository.dart';
import '../features/social/data/social_repository.dart';
import '../features/moderation/moderation_screen.dart';
import '../core/media/post_media_view.dart';
import '../core/social/mention_text_field.dart';

class PostDetailScreen extends ConsumerStatefulWidget {
  const PostDetailScreen({super.key, required this.postId});
  final String postId;

  @override
  ConsumerState<PostDetailScreen> createState() => _PostDetailState();
}

class _PostDetailState extends ConsumerState<PostDetailScreen> {
  final ctrl = TextEditingController();
  final focus = FocusNode();
  CommentItem? replyingTo;
  XFile? attachment; String attachmentType='image';
  static const emojis=['😀','😂','😍','🥳','😎','🔥','❤️','👏','🤝','🏆','⚽','🏀','👀','💯'];

  @override
  void dispose() {
    ctrl.dispose();
    focus.dispose();
    super.dispose();
  }

  String _ago(DateTime? date) {
    if (date == null) {
      return '';
    }
    final diff = DateTime.now().difference(date.toLocal());
    if (diff.inMinutes < 1) {
      return 'şimdi';
    }
    if (diff.inHours < 1) return '${diff.inMinutes} dk';
    if (diff.inDays < 1) return '${diff.inHours} sa';
    return '${diff.inDays} g';
  }

  void _reply(CommentItem comment) {
    setState(() => replyingTo = comment);
    if (comment.username.isNotEmpty &&
        !ctrl.text.contains('@${comment.username}')) {
      ctrl.text = '@${comment.username} ';
    }
    ctrl.selection = TextSelection.collapsed(offset: ctrl.text.length);
    focus.requestFocus();
  }

  Future<void> _edit(CommentItem comment) async {
    final editController = TextEditingController(text: comment.body);
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Yorumu düzenle'),
        content: TextField(
          controller: editController,
          maxLines: 5,
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, editController.text),
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    editController.dispose();
    if (value != null && value.trim().isNotEmpty) {
      await ref.read(socialRepositoryProvider).updateComment(comment.id, value);
      ref.invalidate(commentsProvider(widget.postId));
    }
  }

  Future<void> _mentionPicker() async {
    final query = TextEditingController();
    var users = <SocialUser>[];
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            16 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SizedBox(
            height: 440,
            child: Column(
              children: [
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Birinden bahset',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: query,
                  autofocus: true,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search_rounded),
                    hintText: 'Kullanıcı ara',
                  ),
                  onChanged: (value) async {
                    if (value.trim().length < 2) {
                      setSheetState(() => users = <SocialUser>[]);
                      return;
                    }
                    final result = await ref
                        .read(socialRepositoryProvider)
                        .searchUsers(value);
                    if (context.mounted) {
                      setSheetState(() => users = result);
                    }
                  },
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.builder(
                    itemCount: users.length,
                    itemBuilder: (_, index) {
                      final user = users[index];
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundImage: user.avatarUrl.isEmpty
                              ? null
                              : NetworkImage(user.avatarUrl),
                          child: user.avatarUrl.isEmpty
                              ? Text(user.displayName.isEmpty
                                  ? '?'
                                  : user.displayName[0])
                              : null,
                        ),
                        title: Text(
                          user.displayName,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        subtitle: Text('@${user.username}'),
                        onTap: () {
                          final separator = ctrl.text.isEmpty ? '' : ' ';
                          ctrl.text = '${ctrl.text}$separator@${user.username} ';
                          ctrl.selection =
                              TextSelection.collapsed(offset: ctrl.text.length);
                          Navigator.pop(sheetContext);
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    query.dispose();
  }

  Widget _rich(String text) {
    final spans = <InlineSpan>[];
    final regex = RegExp(r'@([A-Za-z0-9_.]{2,30})');
    var last = 0;
    for (final match in regex.allMatches(text)) {
      if (match.start > last) {
        spans.add(TextSpan(text: text.substring(last, match.start)));
      }
      final username = match.group(1)!;
      spans.add(
        TextSpan(
          text: '@$username',
          style: TextStyle(
            color: Theme.of(context).colorScheme.primary,
            fontWeight: FontWeight.w800,
          ),
          recognizer: TapGestureRecognizer()
            ..onTap = () async {
              final users = await ref
                  .read(socialRepositoryProvider)
                  .searchUsers(username);
              final exact = users
                  .where((u) =>
                      u.username.toLowerCase() == username.toLowerCase())
                  .toList();
              if (exact.isNotEmpty && mounted) {
                context.push('/user/${exact.first.id}');
              }
            },
        ),
      );
      last = match.end;
    }
    if (last < text.length) {
      spans.add(TextSpan(text: text.substring(last)));
    }
    return RichText(
      text: TextSpan(
        style: Theme.of(context).textTheme.bodyLarge!.copyWith(
          color: Theme.of(context).colorScheme.onSurface,
          fontSize: 16,
          height: 1.4,
          decoration: TextDecoration.none,
          decorationColor: Colors.transparent,
        ),
        children: spans,
      ),
    );
  }

  Future<void> _commentMenu(CommentItem comment) async {
    final mine = comment.userId == Supabase.instance.client.auth.currentUser?.id;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.reply_rounded),
              title: const Text('Yanıtla'),
              onTap: () => Navigator.pop(sheetContext, 'reply'),
            ),
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: const Text('Metni kopyala'),
              onTap: () => Navigator.pop(sheetContext, 'copy'),
            ),
            if (mine) ...[
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Düzenle'),
                onTap: () => Navigator.pop(sheetContext, 'edit'),
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded),
                title: const Text('Sil'),
                onTap: () => Navigator.pop(sheetContext, 'delete'),
              ),
            ] else
              ListTile(
                leading: const Icon(Icons.flag_outlined),
                title: const Text('Şikayet et'),
                onTap: () => Navigator.pop(sheetContext, 'report'),
              ),
          ],
        ),
      ),
    );

    if (!mounted) {
      return;
    }
    if (action == 'reply') {
      _reply(comment);
    } else if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: comment.body));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Yorum kopyalandı.')),
        );
      }
    } else if (action == 'edit') {
      await _edit(comment);
    } else if (action == 'delete') {
      await ref.read(socialRepositoryProvider).deleteComment(comment.id);
      ref.invalidate(commentsProvider(widget.postId));
      ref.invalidate(feedItemsProvider);
    } else if (action == 'report') {
      final reason = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (sheet) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const ListTile(title: Text('Yorumu neden şikayet ediyorsun?', style: TextStyle(fontWeight: FontWeight.w900))),
            for (final r in const ['Spam veya yanıltıcı', 'Taciz / hakaret', 'Nefret söylemi', 'Uygunsuz içerik', 'Diğer'])
              ListTile(title: Text(r), onTap: () => Navigator.pop(sheet, r)),
            const SizedBox(height: 8),
          ]),
        ),
      );
      if (reason != null) {
        final ok = await ref.read(socialRepositoryProvider).reportComment(comment.id, reason: reason);
        ref.invalidate(moderationReportsProvider);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(ok ? 'Şikâyetin alındı. Durumunu Destek & Taleplerim ekranından takip edebilirsin.' : 'Şikâyet şu anda gönderilemedi. Lütfen tekrar dene.')),
          );
        }
      }
    }
  }

  Widget _commentCard(CommentItem comment, {bool reply = false}) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(left: reply ? 48 : 0, bottom: 8),
      child: Material(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 11, 8, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: () => context.push('/user/${comment.userId}'),
                child: CircleAvatar(
                  radius: reply ? 17 : 20,
                  backgroundImage: comment.avatarUrl.isEmpty
                      ? null
                      : NetworkImage(comment.avatarUrl),
                  child: comment.avatarUrl.isEmpty
                      ? Text(comment.author.isEmpty ? '?' : comment.author[0])
                      : null,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            comment.author,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w900),
                          ),
                        ),
                        if (comment.username.isNotEmpty) ...[
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              '@${comment.username}',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                        const Spacer(),
                        Text(
                          _ago(comment.createdAt),
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    if(comment.body.isNotEmpty)_rich(comment.body),
                    if(comment.mediaUrl.isNotEmpty)...[const SizedBox(height:8),(comment.mediaType=='video'||looksLikeVideoUrl(comment.mediaUrl))?Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(borderRadius:BorderRadius.circular(14),color:colors.surfaceContainerHighest),child:const Row(mainAxisSize:MainAxisSize.min,children:[Icon(Icons.videocam_rounded),SizedBox(width:8),Text('Video eki')])):ClipRRect(borderRadius:BorderRadius.circular(14),child:Image.network(comment.mediaUrl,height:180,width:260,fit:BoxFit.cover))],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: () async {
                            await ref
                                .read(socialRepositoryProvider)
                                .toggleCommentLike(
                                  comment.id,
                                  comment.likedByMe,
                                );
                            ref.invalidate(commentsProvider(widget.postId));
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 4,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  comment.likedByMe
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  size: 16,
                                  color: comment.likedByMe
                                      ? Colors.redAccent
                                      : colors.onSurfaceVariant,
                                ),
                                if (comment.likeCount > 0) ...[
                                  const SizedBox(width: 4),
                                  Text(
                                    '${comment.likeCount}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () => _reply(comment),
                          icon: const Icon(Icons.reply_rounded, size: 16),
                          label: const Text('Yanıtla'),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => _commentMenu(comment),
                icon: const Icon(Icons.more_horiz_rounded, size: 19),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickCommentMedia(String type) async {
    final picker=ImagePicker();
    final XFile? file=type=='video'?await picker.pickVideo(source:ImageSource.gallery,maxDuration:const Duration(minutes:2)):await picker.pickImage(source:ImageSource.gallery,imageQuality:85,maxWidth:1920);
    if(file!=null&&mounted)setState((){attachment=file;attachmentType=type;});
  }
  Future<void> _emojiPicker() async {
    final e=await showModalBottomSheet<String>(context:context,showDragHandle:true,builder:(c)=>SafeArea(child:Padding(padding:const EdgeInsets.all(16),child:Wrap(spacing:14,runSpacing:14,children:emojis.map((x)=>InkWell(onTap:()=>Navigator.pop(c,x),child:Text(x,style:const TextStyle(fontSize:28)))).toList()))));
    if(e!=null){ctrl.text+=e;ctrl.selection=TextSelection.collapsed(offset:ctrl.text.length);focus.requestFocus();}
  }

  Future<void> _send() async {
    final text = ctrl.text.trim();
    if (text.isEmpty && attachment==null) {
      return;
    }
    final currentReply = replyingTo;
    final parentId = currentReply == null
        ? ''
        : currentReply.parentId.isNotEmpty
            ? currentReply.parentId
            : currentReply.id;
    await ref
        .read(socialRepositoryProvider)
        .addComment(widget.postId, text, parentId: parentId,media:attachment==null?null:await attachment!.readAsBytes(),mediaExt:attachment?.name.split('.').last??'jpg',mediaType:attachmentType);
    ctrl.clear();
    if (mounted) setState(() {replyingTo = null;attachment=null;});
    ref.invalidate(commentsProvider(widget.postId));
    ref.invalidate(feedItemsProvider);
  }

  Future<void> _togglePostLike(FeedItem item, {bool forceLike = false}) async {
    if (forceLike && item.isLikedByMe) return;
    try {
      await ref.read(postsRepositoryProvider).toggleLike(item.id, item.isLikedByMe);
      ref.invalidate(postByIdProvider(item.id));
      ref.invalidate(feedItemsProvider);
      ref.invalidate(myLikedPostsProvider);
      if (forceLike && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Gönderi beğenildi.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Beğeni kaydedilemedi. Tekrar dene.')),
        );
      }
    }
  }

  Future<void> _togglePostBookmark(FeedItem item, bool bookmarked) async {
    try {
      await ref.read(socialRepositoryProvider).toggleBookmark(item.id, bookmarked);
      ref.invalidate(bookmarksProvider);
      ref.invalidate(myBookmarkedPostsProvider);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Kaydetme işlemi başarısız.')),
        );
      }
    }
  }

  Future<void> _sharePost(FeedItem item) async {
    final link = '${Uri.base.origin}/#/post/${item.id}';
    await Share.share('${item.author}: ${item.body}\n$link');
  }

  @override
  Widget build(BuildContext context) {
    final post = ref.watch(postByIdProvider(widget.postId));
    if (post.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (post.hasError) {
      return Scaffold(
        appBar: AppBar(title: const Text('Gönderi')),
        body: Center(child: Text('Gönderi yüklenemedi: ${post.error}')),
      );
    }
    final item = post.valueOrNull;
    if (item == null) {
      return const Scaffold(
        body: Center(child: Text('Bu gönderi artık kullanılamıyor.')),
      );
    }

    final comments = ref.watch(commentsProvider(widget.postId));
    final bookmarked = ref.watch(bookmarksProvider).valueOrNull?.contains(item.id) ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('Gönderi')),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              children: [
                _PostHero(
                  item: item,
                  rich: _rich,
                  onMediaDoubleTap: () => _togglePostLike(item, forceLike: true),
                ),
                const SizedBox(height: 8),
                Material(
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(18),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: item.isLikedByMe ? 'Beğeniyi kaldır' : 'Beğen',
                          onPressed: () => _togglePostLike(item),
                          icon: Icon(
                            item.isLikedByMe ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                            color: item.isLikedByMe ? Colors.redAccent : null,
                          ),
                        ),
                        Text('${item.likeCount}', style: const TextStyle(fontWeight: FontWeight.w800)),
                        const SizedBox(width: 10),
                        IconButton(
                          tooltip: 'Yorum yap',
                          onPressed: () => focus.requestFocus(),
                          icon: const Icon(Icons.chat_bubble_outline_rounded),
                        ),
                        Text('${item.commentCount}', style: const TextStyle(fontWeight: FontWeight.w800)),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Paylaş',
                          onPressed: () => _sharePost(item),
                          icon: const Icon(Icons.ios_share_rounded),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: bookmarked ? 'Kaydedilenlerden çıkar' : 'Kaydet',
                          onPressed: () => _togglePostBookmark(item, bookmarked),
                          icon: Icon(bookmarked ? Icons.bookmark_rounded : Icons.bookmark_border_rounded),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    const Text(
                      'Yorumlar',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                    ),
                    const Spacer(),
                    if (comments.valueOrNull != null)
                      Text(
                        '${comments.valueOrNull!.length}',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                comments.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.all(28),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                  error: (error, _) => Text('Yorumlar yüklenemedi: $error'),
                  data: (items) {
                    final roots =
                        items.where((comment) => comment.parentId.isEmpty).toList();
                    return Column(
                      children: [
                        for (final root in roots) ...[
                          _commentCard(root),
                          for (final reply in items.where(
                            (comment) => comment.parentId == root.id,
                          ))
                            _commentCard(reply, reply: true),
                        ],
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          if(item.allowComments)
            _Composer(
              controller: ctrl,
              focus: focus,
              replyingTo: replyingTo,
              onCancelReply: () => setState(() => replyingTo = null),
              onMention: _mentionPicker,
              onEmoji: _emojiPicker,
              onImage: ()=>_pickCommentMedia('image'),
              onVideo: ()=>_pickCommentMedia('video'),
              attachmentName: attachment?.name,
              onClearAttachment: ()=>setState(()=>attachment=null),
              onSend: _send,
            )
          else
            SafeArea(top:false,child:Container(width:double.infinity,padding:const EdgeInsets.all(16),color:Theme.of(context).colorScheme.surfaceContainerLow,child:const Row(mainAxisAlignment:MainAxisAlignment.center,children:[Icon(Icons.comments_disabled_outlined),SizedBox(width:8),Text('Bu gönderide yorumlar kapalı.',style:TextStyle(fontWeight:FontWeight.w800))]))),
        ],
      ),
    );
  }
}

class _PostHero extends StatelessWidget {
  const _PostHero({required this.item, required this.rich, this.onMediaDoubleTap});
  final FeedItem item;
  final Widget Function(String) rich;
  final VoidCallback? onMediaDoubleTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(22),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: item.userId.isEmpty
                  ? null
                  : () => context.push('/user/${item.userId}'),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundImage: item.authorAvatarUrl.isEmpty
                        ? null
                        : NetworkImage(item.authorAvatarUrl),
                    child: item.authorAvatarUrl.isEmpty
                        ? Text(item.author.isEmpty ? '?' : item.author[0])
                        : null,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.author,
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                        Text(
                          '${item.authorUsername.isEmpty ? '' : '@${item.authorUsername} • '}${item.timeLabel}',
                          style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            rich(item.body),
            if (item.imageUrl.isNotEmpty) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: PostMediaView(
                  url: item.imageUrl,
                  mediaType: item.type == FeedItemType.video ? 'video' : 'auto',
                  maxHeight: 460,
                  onDoubleTap: onMediaDoubleTap,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.focus,
    required this.replyingTo,
    required this.onCancelReply,
    required this.onMention,
    required this.onEmoji,
    required this.onImage,
    required this.onVideo,
    required this.attachmentName,
    required this.onClearAttachment,
    required this.onSend,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final CommentItem? replyingTo;
  final VoidCallback onCancelReply;
  final VoidCallback onMention,onEmoji,onImage,onVideo,onClearAttachment;
  final String? attachmentName;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(
          color: colors.surface,
          border: Border(
            top: BorderSide(color: colors.outlineVariant.withValues(alpha: .5)),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (replyingTo != null)
              Row(
                children: [
                  Icon(Icons.reply_rounded, size: 17, color: colors.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${replyingTo!.author} kullanıcısına yanıt veriyorsun',
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: onCancelReply,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            if(attachmentName!=null) Container(margin:const EdgeInsets.only(bottom:6),padding:const EdgeInsets.symmetric(horizontal:10,vertical:6),decoration:BoxDecoration(color:colors.surfaceContainerHighest,borderRadius:BorderRadius.circular(12)),child:Row(children:[const Icon(Icons.attach_file_rounded,size:18),const SizedBox(width:6),Expanded(child:Text(attachmentName!,maxLines:1,overflow:TextOverflow.ellipsis)),IconButton(onPressed:onClearAttachment,icon:const Icon(Icons.close_rounded,size:18))])),
            Row(
              children: [
                IconButton(tooltip:'Emoji',onPressed:onEmoji,icon:const Icon(Icons.emoji_emotions_outlined)),
                PopupMenuButton<String>(tooltip:'Medya ekle',icon:const Icon(Icons.add_photo_alternate_outlined),onSelected:(v){if(v=='image'){onImage();}else{onVideo();}},itemBuilder:(_)=>const [PopupMenuItem(value:'image',child:Text('📷 Fotoğraf')),PopupMenuItem(value:'video',child:Text('🎥 Video'))]),
                IconButton(
                  tooltip: 'Bahset',
                  onPressed: onMention,
                  icon: const Icon(Icons.alternate_email_rounded),
                ),
                Expanded(
                  child: MentionTextField(
                    controller: controller,
                    focusNode: focus,
                    minLines: 1,
                    maxLines: 5,
                    textInputAction: TextInputAction.newline,
                    hintText: replyingTo == null ? 'Yorumunu yaz…' : 'Yanıtını yaz…',
                    decoration: InputDecoration(
                      hintText: replyingTo == null ? 'Yorumunu yaz…' : 'Yanıtını yaz…',
                      filled: true,
                      fillColor: colors.surfaceContainerHigh,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filled(
                  onPressed: onSend,
                  icon: const Icon(Icons.arrow_upward_rounded),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
