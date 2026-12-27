import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../gamification/gamification_providers.dart';
import '../../auth/data/account_switcher.dart';

final postLikesProvider =
    StateNotifierProvider<PostLikesNotifier, Map<String, int>>((ref) {
      ref.watch(authScopeProvider);
      return PostLikesNotifier(const {});
    });

final postLikedProvider = StateNotifierProvider<PostLikedNotifier, Set<String>>(
  (ref) {
    ref.watch(authScopeProvider);
    return PostLikedNotifier(ref);
  },
);

final postBookmarksProvider =
    StateNotifierProvider<PostBookmarksNotifier, Set<String>>(
      (ref) {
        ref.watch(authScopeProvider);
        return PostBookmarksNotifier();
      },
    );

final postCommentsProvider =
    StateNotifierProvider<PostCommentsNotifier, Map<String, List<String>>>(
      (ref) {
        ref.watch(authScopeProvider);
        return PostCommentsNotifier(ref);
      },
    );

class PostLikesNotifier extends StateNotifier<Map<String, int>> {
  PostLikesNotifier(super.initialLikes);

  void initializePost(String postId, int count) {
    // No-op: likes are initialized from feed items by provider, avoiding build-time state changes.
  }

  void updateLike(String postId, int count) {
    state = {...state, postId: count};
  }
}

class PostLikedNotifier extends StateNotifier<Set<String>> {
  PostLikedNotifier(this._ref) : super({});

  final Ref _ref;

  void toggle(String postId) {
    final newState = Set<String>.from(state);
    if (newState.contains(postId)) {
      newState.remove(postId);
    } else {
      newState.add(postId);
      _ref.read(gamificationProvider.notifier).track('daily_likes');
      _ref.read(gamificationProvider.notifier).track('likes');
    }
    state = newState;
  }
}

class PostBookmarksNotifier extends StateNotifier<Set<String>> {
  PostBookmarksNotifier() : super({});

  void toggle(String postId) {
    final newState = Set<String>.from(state);
    if (newState.contains(postId)) {
      newState.remove(postId);
    } else {
      newState.add(postId);
    }
    state = newState;
  }
}

class PostCommentsNotifier extends StateNotifier<Map<String, List<String>>> {
  PostCommentsNotifier(this._ref) : super({});

  final Ref _ref;

  void addComment(String postId, String comment) {
    final comments = [...?state[postId]];
    comments.add(comment);
    state = {...state, postId: comments};
    _ref.read(gamificationProvider.notifier).track('daily_comments');
    _ref.read(gamificationProvider.notifier).track('comments');
  }
}
