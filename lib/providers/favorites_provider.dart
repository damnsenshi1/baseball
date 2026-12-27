import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/session/user_prefs.dart';
import '../features/auth/data/account_switcher.dart';

final favoritesProvider = StateNotifierProvider<FavoritesNotifier, Set<String>>(
  (ref) {
    ref.watch(authScopeProvider);
    return FavoritesNotifier();
  },
);

class FavoritesNotifier extends StateNotifier<Set<String>> {
  FavoritesNotifier() : super({}) {
    _loadFavorites();
  }

  Future<void> _loadFavorites() async {
    final favorites = await UserPrefs.getStringList('favorites') ?? [];
    if (!mounted) return;
    state = favorites.toSet();
  }

  Future<void> toggleFavorite(String matchId) async {
    final newState = Set<String>.from(state);

    if (newState.contains(matchId)) {
      newState.remove(matchId);
    } else {
      newState.add(matchId);
    }

    await UserPrefs.setStringList('favorites', newState.toList());
    if (!mounted) return;
    state = newState;
  }

  bool isFavorite(String matchId) => state.contains(matchId);
}
