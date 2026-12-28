import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/session/user_prefs.dart';
import '../auth/data/account_switcher.dart';
import '../profile/data/game_repository.dart';
import '../shop/shop.dart' show shopProvider;
import 'models.dart';

/// Kullanıcının metrik sayaçları (başarım + günlük görev ilerlemesi).
/// Kullanıcıya özel saklanır; hesap değişince otomatik ayrışır.
class GamificationState {
  const GamificationState({
    this.counters = const {},
    this.unlockedAchievements = const {},
    this.completedQuests = const {},
    this.questDay = '',
  });

  final Map<String, int> counters;
  final Set<String> unlockedAchievements;
  final Set<String> completedQuests;
  final String questDay;

  GamificationState copyWith({
    Map<String, int>? counters,
    Set<String>? unlockedAchievements,
    Set<String>? completedQuests,
    String? questDay,
  }) =>
      GamificationState(
        counters: counters ?? this.counters,
        unlockedAchievements: unlockedAchievements ?? this.unlockedAchievements,
        completedQuests: completedQuests ?? this.completedQuests,
        questDay: questDay ?? this.questDay,
      );
}

String _today() => DateTime.now().toIso8601String().substring(0, 10);

class GamificationNotifier extends StateNotifier<GamificationState> {
  GamificationNotifier() : super(const GamificationState()) {
    _load();
  }

  Future<void> _load() async {
    final raw = await UserPrefs.getString('gamification_v1');
    final today = _today();
    if (raw == null) {
      if (mounted) state = GamificationState(questDay: today);
      return;
    }
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      var s = GamificationState(
        counters: Map<String, int>.from(data['counters'] ?? const {}),
        unlockedAchievements:
            Set<String>.from(data['achievements'] ?? const []),
        completedQuests: Set<String>.from(data['quests'] ?? const []),
        questDay: (data['quest_day'] ?? today).toString(),
      );
      // Yeni gün: günlük görev ilerlemesi sıfırlanır.
      if (s.questDay != today) {
        final counters = Map<String, int>.from(s.counters)
          ..removeWhere((k, _) => k.startsWith('daily_'));
        s = s.copyWith(
          counters: counters,
          completedQuests: {},
          questDay: today,
        );
      }
      if (mounted) state = s;
    } catch (_) {
      if (mounted) state = GamificationState(questDay: today);
    }
  }

  Future<void> _persist() async {
    await UserPrefs.setString(
      'gamification_v1',
      jsonEncode({
        'counters': state.counters,
        'achievements': state.unlockedAchievements.toList(),
        'quests': state.completedQuests.toList(),
        'quest_day': state.questDay,
      }),
    );
  }

  /// Bir metrik sayacını artırır; başarım ve görev tamamlanmasını kontrol eder.
  Future<void> track(String metric, [int amount = 1]) async {
    final counters = Map<String, int>.from(state.counters);
    counters[metric] = (counters[metric] ?? 0) + amount;

    final unlocked = Set<String>.from(state.unlockedAchievements);
    for (final a in achievementsCatalog) {
      if (!unlocked.contains(a.id) &&
          (counters[a.metric] ?? 0) >= a.threshold) {
        unlocked.add(a.id);
      }
    }

    final completed = Set<String>.from(state.completedQuests);
    for (final q in dailyQuestPool) {
      if (!completed.contains(q.id) && (counters[q.metric] ?? 0) >= q.target) {
        completed.add(q.id);
      }
    }

    state = state.copyWith(
      counters: counters,
      unlockedAchievements: unlocked,
      completedQuests: completed,
    );
    await _persist();
  }
}

final gamificationProvider =
    StateNotifierProvider<GamificationNotifier, GamificationState>((ref) {
  ref.watch(authScopeProvider);
  return GamificationNotifier();
});

/// Bugünün günlük görevleri — tarihe göre deterministik 4 görev.
final dailyQuestsProvider = Provider<List<DailyQuest>>((ref) {
  final day = DateTime.now();
  final seed = day.year * 10000 + day.month * 100 + day.day;
  final pool = List<DailyQuest>.from(dailyQuestPool)..shuffle(Random(seed));
  return pool.take(4).toList();
});


/// Başarım ekranındaki sayaçların gerçek backend karşılığı.
/// Yerel event sayaçları korunur ama DB'de daha yüksek bir değer varsa DB kazanır.
final achievementCountersProvider = FutureProvider<Map<String, int>>((ref) async {
  ref.watch(authScopeProvider);
  final uid = Supabase.instance.client.auth.currentUser?.id;
  if (uid == null) return const {};
  final c = Supabase.instance.client;
  final local = ref.read(gamificationProvider).counters;

  Future<int> count(String table, String userColumn, {Map<String, dynamic> equals = const {}}) async {
    try {
      var q = c.from(table).select('id').eq(userColumn, uid);
      for (final e in equals.entries) {
        q = q.eq(e.key, e.value);
      }
      final rows = await q;
      return (rows as List).length;
    } catch (_) {
      return 0;
    }
  }

  final game = await ref.read(gameRepositoryProvider).get();
  final inventory = await ref.read(shopProvider.future).then((x) => [for (final i in x.items) if (i.owned && i.full > 0) i.code]);
  final result = <String, int>{...local};

  void put(String key, int value) {
    if (value > (result[key] ?? 0)) result[key] = value;
  }

  put('posts', await count('posts', 'user_id'));
  put('comments', await count('comments', 'user_id'));
  put('likes', await count('post_likes', 'user_id'));
  put('followers', await count('follows', 'following_id'));
  put('stories', await count('stories', 'user_id'));
  put('reels', await count('posts', 'user_id', equals: const {'media_type': 'video'}));
  put('communities', await count('community_members', 'user_id'));
  put('communities_created', await count('communities', 'created_by'));
  put('highlights', await count('story_highlights', 'user_id'));
  put('sports_following', await count('followed_entities', 'user_id', equals: const {'entity_type': 'sport'}));
  put('inventory', inventory.length);
  put('streak', game.streak);
  put('level', game.level);
  put('quiz_played', game.gamesPlayed);
  put('match_rooms', await count('match_room_messages', 'user_id'));
  put('correct_predictions', await count('predictions', 'user_id', equals: const {'is_correct': true}));
  return result;
});
