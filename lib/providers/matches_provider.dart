import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/match.dart';
import '../services/mlb_api.dart';

final matchesProvider = StateNotifierProvider<MatchesNotifier, List<Match>>(
  (ref) => MatchesNotifier(),
);

class MatchesNotifier extends StateNotifier<List<Match>> {
  MatchesNotifier() : super([]) {
    refresh();
  }
  bool loading = true;
  String? error;
  Future<void> refresh() async {
    loading = true;
    error = null;
    try {
      state = await MlbApi.schedule();
    } catch (e) {
      error = e.toString();
    } finally {
      loading = false;
      state = [...state];
    }
  }
}

final liveMatchesProvider = Provider(
  (ref) => ref.watch(matchesProvider).where((m) => m.status == 'live').toList(),
);
final upcomingMatchesProvider = Provider(
  (ref) =>
      ref.watch(matchesProvider).where((m) => m.status == 'upcoming').toList(),
);
final finishedMatchesProvider = Provider(
  (ref) =>
      ref.watch(matchesProvider).where((m) => m.status == 'finished').toList(),
);
