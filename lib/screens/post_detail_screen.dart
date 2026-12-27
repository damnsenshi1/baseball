import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/design/bb.dart';
import '../features/comments/comments.dart';
import '../features/feed/providers/feed_providers.dart';
import '../features/feed/widgets/feed_item_card.dart';

/// Gönderi ve altında yorumları.
class PostDetailScreen extends ConsumerStatefulWidget {
  const PostDetailScreen({super.key, required this.postId});
  final String postId;
  @override
  ConsumerState<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends ConsumerState<PostDetailScreen> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final post = ref.watch(postByIdProvider(widget.postId));
    return Scaffold(
      appBar: const PageHeader(title: 'Gönderi'),
      body: post.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => EmptyNote(text: 'Gönderi yüklenemedi. Bağlantını kontrol et.', action: 'Tekrar dene', onAction: () => ref.invalidate(postByIdProvider(widget.postId))),
        data: (item) => item == null
            ? const EmptyNote(text: 'Bu gönderi silinmiş ya da artık sana görünmüyor.')
            : CommentsView(
                item: item,
                focusNode: _focus,
                onRefresh: () async {
                  ref.invalidate(postByIdProvider(widget.postId));
                  await ref.read(commentsProvider(widget.postId).notifier).reload();
                },
                header: [
                  SliverToBoxAdapter(child: FeedItemCard(item: item, detail: true, onComment: _focus.requestFocus, onRemoved: () => Navigator.maybePop(context))),
                  const SliverToBoxAdapter(child: Divider()),
                ],
              ),
      ),
    );
  }
}
