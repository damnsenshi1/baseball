import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/data/account_switcher.dart';
import '../../shared/models/sport_category.dart';
import '../../social/data/social_repository.dart';
import '../data/posts_repository.dart';
import '../models/feed_item.dart';

enum FeedTab { forYou, following, news }

final selectedFeedTabProvider = StateProvider<FeedTab>((ref) => FeedTab.forYou);
final selectedSportProvider = StateProvider<SportCategory>((ref) => SportCategory.all);

/// Sayfa sayfa yüklenen akış. Sona yaklaşınca [loadMore] çağrılır.
class FeedNotifier extends AsyncNotifier<List<FeedItem>> {
  FeedNotifier({this.followingOnly = false, this.videosOnly = false, this.bySport = false});
  final bool followingOnly, videosOnly, bySport;

  bool _busy = false, _end = false;
  bool get atEnd => _end;

  Future<List<FeedItem>> _page([DateTime? before]) =>
      ref.read(postsRepositoryProvider).getFeed(before: before, followingOnly: followingOnly, videosOnly: videosOnly, sport: bySport ? ref.read(selectedSportProvider) : SportCategory.all);

  @override
  Future<List<FeedItem>> build() async {
    ref.watch(authScopeProvider);
    if (bySport) ref.watch(selectedSportProvider);
    _busy = false;
    final items = await _page();
    _end = items.length < PostsRepository.pageSize;
    ref.read(postStateProvider.notifier).adopt(items);
    return items;
  }

  Future<void> loadMore() async {
    final items = state.valueOrNull;
    final last = items == null || items.isEmpty ? null : items.last.createdAt;
    if (_busy || _end || last == null) return;
    _busy = true;
    try {
      final next = await _page(last);
      _end = next.length < PostsRepository.pageSize;
      ref.read(postStateProvider.notifier).adopt(next);
      final seen = {for (final i in items!) i.id};
      state = AsyncData([...items, for (final n in next) if (seen.add(n.id)) n]);
    } catch (_) {
      // Sonraki kaydırmada yeniden denenir; eldeki akış yerinde kalır.
    } finally {
      _busy = false;
    }
  }

  /// Gönderi yerinde değişir, akış baştan yüklenmez.
  void replace(FeedItem item) {
    final items = state.valueOrNull;
    if (items != null) state = AsyncData([for (final i in items) i.id == item.id ? item : i]);
  }

  void remove(String id) {
    final items = state.valueOrNull;
    if (items != null) state = AsyncData([for (final i in items) if (i.id != id) i]);
  }

  void removeAuthor(String userId) {
    final items = state.valueOrNull;
    if (items != null) state = AsyncData([for (final i in items) if (i.userId != userId) i]);
  }
}

final feedItemsProvider = AsyncNotifierProvider<FeedNotifier, List<FeedItem>>(FeedNotifier.new);
final followingFeedProvider = AsyncNotifierProvider<FeedNotifier, List<FeedItem>>(() => FeedNotifier(followingOnly: true));
/// Ana sayfada seçilen spor dalının gönderileri.
final sportFeedProvider = AsyncNotifierProvider<FeedNotifier, List<FeedItem>>(() => FeedNotifier(bySport: true));
final videoFeedProvider = AsyncNotifierProvider<FeedNotifier, List<FeedItem>>(() => FeedNotifier(videosOnly: true));

/// Takip edilenlerin videoları.
final followingVideosProvider = AsyncNotifierProvider<FeedNotifier, List<FeedItem>>(() => FeedNotifier(followingOnly: true, videosOnly: true));
final feedProviders = [feedItemsProvider, sportFeedProvider, followingFeedProvider, videoFeedProvider, followingVideosProvider];

final postByIdProvider = FutureProvider.family<FeedItem?, String>((ref, id) async {
  ref.watch(authScopeProvider);
  final item = await ref.read(postsRepositoryProvider).getPostById(id);
  if (item != null) ref.read(postStateProvider.notifier).adopt([item]);
  return item;
});

/// Bir gönderinin etkileşimleri. Akış, gönderi sayfası, profil ve video aynı
/// kaydı okur; bir yerde beğenilince her yerde aynı anda değişir.
class PostState {
  const PostState({this.liked = false, this.likes = 0, this.reposted = false, this.reposts = 0, this.saved = false, this.comments = 0, this.vote = -1, this.votes = const []});
  final bool liked, reposted, saved;
  final int likes, reposts, comments, vote;
  final List<int> votes;

  factory PostState.of(FeedItem i) => PostState(
        liked: i.isLikedByMe,
        likes: i.likeCount,
        reposted: i.isReposted,
        reposts: i.repostCount,
        saved: i.isSaved,
        comments: i.commentCount,
        vote: i.pollMyChoice,
        votes: i.pollVotes,
      );

  PostState copyWith({bool? liked, int? likes, bool? reposted, int? reposts, bool? saved, int? comments, int? vote, List<int>? votes}) => PostState(
        liked: liked ?? this.liked,
        likes: likes ?? this.likes,
        reposted: reposted ?? this.reposted,
        reposts: reposts ?? this.reposts,
        saved: saved ?? this.saved,
        comments: comments ?? this.comments,
        vote: vote ?? this.vote,
        votes: votes ?? this.votes,
      );
}

class PostStateNotifier extends StateNotifier<Map<String, PostState>> {
  PostStateNotifier(this._ref) : super(const {});
  final Ref _ref;
  final _pending = <String>{};

  PostState of(FeedItem i) => state[i.id] ?? PostState.of(i);
  void _put(String id, PostState s) {
    if (mounted) state = {...state, id: s};
  }

  /// Sunucudan gelen taze sayılar; o anda süren bir işlemi ezmez.
  void adopt(List<FeedItem> items) {
    if (!mounted || items.isEmpty) return;
    state = {
      ...state,
      for (final i in items)
        if (!_pending.any((p) => p.endsWith(i.id))) i.id: PostState.of(i),
    };
  }

  /// Önce ekranda değişir, sunucu kabul etmezse geri alınır.
  Future<bool> _change(FeedItem item, String kind, PostState Function(PostState) next, Future<void> Function() send) async {
    final key = '$kind:${item.id}';
    if (!_pending.add(key)) return true;
    final before = of(item);
    _put(item.id, next(before));
    try {
      await send();
      return true;
    } catch (_) {
      _put(item.id, before);
      return false;
    } finally {
      _pending.remove(key);
    }
  }

  Future<bool> like(FeedItem i, {bool only = false}) {
    final s = of(i);
    if (only && s.liked) return Future.value(true);
    return _change(i, 'like', (x) => x.copyWith(liked: !s.liked, likes: (x.likes + (s.liked ? -1 : 1)).clamp(0, 1 << 30)), () async {
      await _ref.read(postsRepositoryProvider).toggleLike(i.id, s.liked);
      _ref.invalidate(myLikedPostsProvider);
    });
  }

  Future<bool> repost(FeedItem i) {
    final s = of(i);
    return _change(i, 'repost', (x) => x.copyWith(reposted: !s.reposted, reposts: (x.reposts + (s.reposted ? -1 : 1)).clamp(0, 1 << 30)), () async {
      await _ref.read(postsRepositoryProvider).toggleRepost(i.id);
      _ref.invalidate(myRepostsProvider);
    });
  }

  Future<bool> save(FeedItem i) {
    final s = of(i);
    return _change(i, 'save', (x) => x.copyWith(saved: !s.saved), () async {
      await _ref.read(socialRepositoryProvider).toggleBookmark(i.id, s.saved);
      _ref.invalidate(bookmarksProvider);
      _ref.invalidate(myBookmarkedPostsProvider);
    });
  }

  Future<bool> vote(FeedItem i, int option) {
    final s = of(i);
    if (s.vote >= 0) return Future.value(true);
    final votes = [for (var k = 0; k < i.pollOptions.length; k++) (k < s.votes.length ? s.votes[k] : 0) + (k == option ? 1 : 0)];
    return _change(i, 'vote', (x) => x.copyWith(vote: option, votes: votes), () => _ref.read(postsRepositoryProvider).votePoll(i.id, option));
  }

  void comments(String id, int count) {
    final s = state[id];
    if (s != null) _put(id, s.copyWith(comments: count));
  }
}

final postStateProvider = StateNotifierProvider<PostStateNotifier, Map<String, PostState>>((ref) {
  ref.watch(authScopeProvider);
  return PostStateNotifier(ref);
});
