import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/music/music_picker.dart';
import '../../../core/design/bb.dart';
import '../../../core/social/rich_body.dart';
import '../../comments/comments.dart';
import '../../live_scores/match_card.dart';
import '../../news/news_share_bus.dart';
import '../../shared/models/sport_category.dart';
import '../../social/providers/follow_providers.dart';
import '../../shop/shop_art.dart';
import '../models/feed_item.dart';
import '../providers/feed_providers.dart';
import 'post_actions.dart';
import 'post_media.dart';

/// Akıştaki gönderi. [detail] gönderi sayfasında kullanılır: yazı kısalmaz,
/// yorum düğmesi alttaki yazma alanına gider.
class FeedItemCard extends ConsumerWidget {
  const FeedItemCard({super.key, required this.item, this.detail = false, this.onComment, this.onRemoved});
  final FeedItem item;
  final bool detail;
  final VoidCallback? onComment, onRemoved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final s = ref.watch(postStateProvider.select((m) => m[item.id])) ?? PostState.of(item);
    final a = PostActions(context, ref, item);
    final news = NewsShareDraft.decode(item.body);
    final text = cleanPostText(item.body);
    final hasMedia = item.mediaUrls.isNotEmpty;
    void open() => context.push('/post/${item.id}');
    void comment() => onComment != null ? onComment!() : showComments(context, item);

    final under = [
      if (item.locationLabel.isNotEmpty) item.locationLabel,
      if (item.locationLabel.isEmpty && item.sport != SportCategory.all) item.sport.title,
      item.timeLabel,
      if (item.edited) 'düzenlendi',
    ].where((x) => x.isNotEmpty).join(', ');

    return Container(
      decoration: detail ? null : BoxDecoration(border: Border(bottom: BorderSide(color: c.outlineVariant))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 10),
          child: Row(children: [
            if (FramedAvatar.has(item.authorFrame)) FramedAvatar(frame: item.authorFrame, size: 38, animate: false, child: Avatar(name: item.author, url: item.authorAvatarUrl, size: 38, onTap: a.openAuthor)) else Avatar(name: item.author, url: item.authorAvatarUrl, size: 44, onTap: a.openAuthor),
            const SizedBox(width: 10),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: a.openAuthor,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(item.collaboratorNames.isEmpty ? item.author : '${item.author} ve ${item.collaboratorNames.join(', ')}', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium?.copyWith(height: 1.2)),
                  const SizedBox(height: 2),
                  Row(children: [
                    if (item.visibility != 'public') ...[Icon(visibilityIcons[item.visibility], size: 14, color: c.onSurfaceVariant), const SizedBox(width: 4)],
                    if (item.isPinned) ...[Icon(Icons.push_pin_rounded, size: 14, color: c.onSurfaceVariant), const SizedBox(width: 4)],
                    Flexible(child: Text(under, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall?.copyWith(height: 1.2))),
                  ]),
                ]),
              ),
            ),
            const SizedBox(width: 8),
            FollowButton(userId: item.userId, name: item.author, initial: item.isFollowing ? Follow.following : Follow.none, hideWhenFollowing: true),
            IconButton(tooltip: 'Gönderi seçenekleri', onPressed: () => a.menu(onRemoved: onRemoved), icon: const Icon(Icons.more_horiz_rounded)),
          ]),
        ),
        // Fotoğrafsız gönderide yazı asıl içeriktir; X'teki gibi üstte ve büyük.
        if (!hasMedia && text.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: RichBody(text, style: const TextStyle(fontSize: 18, height: 1.42), collapsedLines: detail ? null : 8, onTap: detail ? null : open),
          ),
        if (news != null) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 10), child: NewsCard(news: news)),
        if (item.match != null) Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, hasMedia ? 12 : 8), child: MatchCard(match: item.match!)),
        if (hasMedia) PostMedia(item: item, detail: detail, onLike: () => a.like(only: true), onOpenVideo: () => context.push('/reels?post=${item.id}')),
        if (item.audioTitle.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: InkWell(onTap: item.song == null ? null : () => showSong(context, item.song!), child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [
              Icon(Icons.music_note_rounded, size: 16, color: c.onSurfaceVariant),
              const SizedBox(width: 6),
              Flexible(child: Text(item.audioArtist.isEmpty ? item.audioTitle : '${item.audioTitle}, ${item.audioArtist}', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall)),
            ]))),
          ),
        if (item.pollQuestion.isNotEmpty && item.pollOptions.isNotEmpty) PollView(item: item, state: s),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
          child: Row(children: [
            _Act(icon: s.liked ? Icons.favorite_rounded : Icons.favorite_border_rounded, color: s.liked ? c.tertiary : null, count: hasMedia || item.likesHidden ? 0 : s.likes, label: s.liked ? 'Beğeniyi kaldır' : 'Beğen', onTap: a.like),
            _Act(icon: item.commentsOpen ? Icons.mode_comment_outlined : Icons.comments_disabled_outlined, count: s.comments, label: item.commentsOpen ? 'Yorumlar' : 'Yorumlar kapalı', onTap: comment),
            _Act(icon: Icons.repeat_rounded, color: s.reposted ? const Color(0xFF1F7A3D) : null, count: s.reposts, label: s.reposted ? 'Yeniden paylaşımı kaldır' : 'Yeniden paylaş', onTap: a.repost),
            _Act(icon: Icons.send_outlined, count: 0, label: 'Gönder', onTap: a.share),
            const Spacer(),
            _Act(icon: s.saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded, count: 0, label: s.saved ? 'Kaydedilenlerden çıkar' : 'Kaydet', onTap: a.save),
          ]),
        ),
        if (hasMedia || (detail && s.likes > 0 && !item.likesHidden))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (s.likes > 0 && !item.likesHidden)
                InkWell(
                  onTap: a.openLikers,
                  child: Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text('${compactCount(s.likes)} beğeni', style: t.titleSmall)),
                ),
              if (hasMedia && text.isNotEmpty) RichBody(text, lead: item.author, onLeadTap: a.openAuthor, collapsedLines: detail ? null : 2),
            ]),
          ),
        if (!detail && s.comments > 0)
          InkWell(
            onTap: comment,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 5, 16, 5),
              child: Text(s.comments == 1 ? '1 yorumu gör' : '${compactCount(s.comments)} yorumun tümünü gör', style: t.bodyMedium?.copyWith(color: c.onSurfaceVariant)),
            ),
          ),
        const SizedBox(height: 10),
      ]),
    );
  }
}

class _Act extends StatelessWidget {
  const _Act({required this.icon, required this.count, required this.label, required this.onTap, this.color});
  final IconData icon;
  final int count;
  final String label;
  final Color? color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: count > 0 ? '$label, $count' : label,
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 46, minHeight: 46),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 26, color: color ?? Theme.of(context).colorScheme.onSurface),
                if (count > 0) ...[const SizedBox(width: 5), Text(compactCount(count), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: color))],
              ]),
            ),
          ),
        ),
      );
}

/// Anket: oy verilince çubuklar açılır.
class PollView extends ConsumerWidget {
  const PollView({super.key, required this.item, required this.state});
  final FeedItem item;
  final PostState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Theme.of(context).colorScheme;
    final total = state.votes.fold<int>(0, (a, b) => a + b);
    final voted = state.vote >= 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(item.pollQuestion, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        for (var i = 0; i < item.pollOptions.length; i++)
          Builder(builder: (context) {
            final n = i < state.votes.length ? state.votes[i] : 0;
            final share = total == 0 ? 0.0 : n / total;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: c.surface,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: state.vote == i ? c.primary : c.outline, width: 1.5)),
                child: InkWell(
                  onTap: voted
                      ? null
                      : () async {
                          final ok = await ref.read(postStateProvider.notifier).vote(item, i);
                          if (!ok && context.mounted) showMessage(context, 'Oyun kaydedilemedi. Tekrar dene.');
                        },
                  child: Stack(children: [
                    if (voted) Positioned.fill(child: Align(alignment: Alignment.centerLeft, child: AnimatedFractionallySizedBox(duration: const Duration(milliseconds: 350), widthFactor: share, heightFactor: 1, child: ColoredBox(color: c.primaryContainer)))),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      child: Row(children: [
                        Expanded(child: Text(item.pollOptions[i], style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
                        if (state.vote == i) Padding(padding: const EdgeInsets.only(right: 8), child: Icon(Icons.check_circle_rounded, size: 18, color: c.primary)),
                        if (voted) Text('%${(share * 100).round()}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  ]),
                ),
              ),
            );
          }),
        Text('$total oy', style: Theme.of(context).textTheme.bodySmall),
      ]),
    );
  }
}

/// Paylaşılan haber.
class NewsCard extends StatelessWidget {
  const NewsCard({super.key, required this.news, this.onRemove});
  final NewsShareDraft news;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Card(
      child: InkWell(
        onTap: onRemove != null
            ? null
            : () {
                final uri = Uri.tryParse(news.url);
                if (uri != null) launchUrl(uri, mode: LaunchMode.externalApplication);
              },
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (news.imageUrl.isNotEmpty) AspectRatio(aspectRatio: 1.91, child: CachedNetworkImage(imageUrl: news.imageUrl, fit: BoxFit.cover, errorWidget: (_, __, ___) => ColoredBox(color: c.surfaceContainerLow))),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(news.source, style: t.bodySmall),
                  const SizedBox(height: 2),
                  Text(news.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: t.titleMedium?.copyWith(height: 1.25)),
                ]),
              ),
              if (onRemove != null) IconButton(tooltip: 'Haberi kaldır', onPressed: onRemove, icon: const Icon(Icons.close_rounded)),
            ]),
          ),
        ]),
      ),
    );
  }
}
