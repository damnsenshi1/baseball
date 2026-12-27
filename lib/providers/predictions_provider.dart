import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/gamification/gamification_providers.dart';
import '../features/auth/data/account_switcher.dart';

final predictionsProvider =
    StateNotifierProvider<PredictionsNotifier, Map<String, String>>((ref) {
      ref.watch(authScopeProvider);
      return PredictionsNotifier(ref);
    });

class PredictionsNotifier extends StateNotifier<Map<String, String>> {
  PredictionsNotifier(this._ref) : super({});

  final Ref _ref;

  void predict(String matchId, String winner) {
    final isNew = !state.containsKey(matchId);
    state = {...state, matchId: winner};
    if (isNew) {
      _ref.read(gamificationProvider.notifier).track('daily_predictions');
      _ref.read(gamificationProvider.notifier).track('predictions');
    }
  }

  String? getPrediction(String matchId) => state[matchId];
}

// Mock community predictions
final communityPredictionsProvider = Provider.family<Map<String, int>, String>((
  ref,
  matchId,
) {
  // Simulate community votes
  return {'home': 1234, 'away': 987};
});
