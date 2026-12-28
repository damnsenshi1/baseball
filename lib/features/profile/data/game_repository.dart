import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../auth/data/account_switcher.dart';

final gameRepositoryProvider = Provider<GameRepository>(
  (ref) => GameRepository(),
);

class GameStats {
  final int xp, bp, streak, bestReaction, quizBest, gamesPlayed;
  final String theme, frame, teamBadge, featuredCard;
  const GameStats({
    this.xp = 0,
    this.bp = 0,
    this.streak = 0,
    this.bestReaction = 0,
    this.quizBest = 0,
    this.gamesPlayed = 0,
    this.theme = 'night_stand',
    this.frame = 'classic',
    this.teamBadge = '',
    this.featuredCard = '',
  });
  int get level => 1 + (xp ~/ 500);
  int get levelXp => xp % 500;
  int get nextLevelXp => 500 - levelXp;
  double get progress => levelXp / 500;
}

typedef Mission = ({String id, String title, bool weekly, int now, int goal, int reward, bool taken});
typedef GameReward = ({int bp, int xp, int best, bool record});
typedef QuizQuestion = ({String text, List<String> options, bool fresh, bool today});

class GameRepository {
  final _c = Supabase.instance.client;
  String get uid => _c.auth.currentUser!.id;

  static String normalizeTheme(String raw) => switch (raw.trim()) {
    'Mor Gece' || 'Gece Tribünü' || 'night_stand' => 'night_stand',
    'Stadyum' || 'Saha Işıkları' || 'stadium_lights' => 'stadium_lights',
    'Fenerbahçe' || 'fb_theme' => 'fb_theme',
    'Galatasaray' || 'gs_theme' => 'gs_theme',
    'Beşiktaş' || 'bjk_theme' => 'bjk_theme',
    'Fan Pulse' || 'pulse_bg' => 'pulse_bg',
    'Enerji Dalgası' => 'pulse_bg',
    _ => raw.trim().isEmpty ? 'night_stand' : raw.trim(),
  };

  static String normalizeFrame(String raw) => switch (raw.trim()) {
    'Klasik' || 'classic' || 'default' => 'classic',
    'Streak' || 'streak_frame' => 'streak_frame',
    'Şampiyon' || 'Şampiyon Çerçeve' || 'champ_frame' => 'champ_frame',
    'Ateş Serisi' || 'fire_frame' => 'fire_frame',
    'fb_frame' => 'fb_frame',
    'gs_frame' => 'gs_frame',
    'bjk_frame' => 'bjk_frame',
    'basket_frame' => 'basket_frame',
    _ => raw.trim().isEmpty ? 'classic' : raw.trim(),
  };

  Future<GameStats> get() async {
    final r = await _c
        .from('user_game_stats')
        .select()
        .eq('user_id', uid)
        .maybeSingle();
    if (r == null) {
      await _c.from('user_game_stats').insert({'user_id': uid});
      return const GameStats();
    }
    return GameStats(
      xp: (r['xp'] ?? 0) as int,
      bp: (r['bp'] ?? 0) as int,
      streak: (r['streak'] ?? 0) as int,
      bestReaction: (r['best_reaction_ms'] ?? 0) as int,
      quizBest: (r['quiz_best'] ?? 0) as int,
      gamesPlayed: (r['games_played'] ?? 0) as int,
      theme: normalizeTheme((r['profile_theme'] ?? 'night_stand').toString()),
      frame: normalizeFrame((r['avatar_frame'] ?? 'classic').toString()),
      teamBadge: (r['team_badge'] ?? '').toString(),
      featuredCard: (r['featured_player_card'] ?? '').toString(),
    );
  }

  Future<void> award(String activity, String eventKey) => _c.rpc(
    'award_activity',
    params: {'activity': activity, 'event_key': eventKey},
  );
  Future<String> startGame(String game, [int? level]) async => '${await _c.rpc('game_start', params: {'p_game': game, if (level != null) 'p_level': level})}';

  /// Yönetimin geçici olarak kapattığı oyunlar.
  Future<Set<String>> closedGames() async => {for (final x in await _c.from('closed_games').select('game')) '${x['game']}'};

  Future<GameReward> finishGame(String session, int score) async {
    final r = Map<String, dynamic>.from(await _c.rpc('game_finish', params: {'p_session': session, 'p_score': score}) as Map);
    int n(String k) => (r[k] as num?)?.toInt() ?? 0;
    return (bp: n('bp'), xp: n('xp'), best: n('best'), record: r['record'] == true);
  }

  Future<List<({int place, String id, String name, String avatar, int score, bool me})>> board(String game, {bool friends = false}) async {
    final rows = await _c.rpc('game_board', params: {'p_game': game, 'p_friends': friends}) as List? ?? const [];
    return [for (final r in rows) (place: (r['place'] as num).toInt(), id: '${r['user_id']}', name: '${r['name'] ?? ''}', avatar: '${r['avatar'] ?? ''}', score: (r['score'] as num).toInt(), me: r['is_me'] == true)];
  }

  Future<Map<String, int>> bests() async => {for (final r in (await _c.rpc('my_game_bests') as List? ?? const [])) '${r['game']}': (r['best'] as num?)?.toInt() ?? 0};

  /// Soruları ve cevabı sunucu bilir; telefon yalnızca seçimi yollar.
  Future<({String round, List<QuizQuestion> questions})> quizStart(String kind) async {
    final r = Map<String, dynamic>.from(await _c.rpc('quiz_start', params: {'p_kind': kind}) as Map);
    return (round: '${r['round'] ?? ''}', questions: [for (final q in (r['questions'] as List?) ?? const []) (text: '${q['q']}', options: [for (final o in q['options'] as List) '$o'], fresh: q['fresh'] == true, today: q['today'] == true)]);
  }

  Future<Map<String, dynamic>> quizAnswer(String round, int index, String choice) async =>
      Map<String, dynamic>.from(await _c.rpc('quiz_answer', params: {'p_round': round, 'p_index': index, 'p_choice': choice}) as Map);

  Future<List<Mission>> missions() async => [
        for (final r in (await _c.rpc('my_missions') as List? ?? const []))
          (id: '${r['id']}', title: '${r['title']}', weekly: r['weekly'] == true, now: (r['now'] as num).toInt(), goal: (r['goal'] as num).toInt(), reward: (r['reward'] as num).toInt(), taken: r['taken'] == true),
      ];

  /// Alınan toplam puan.
  Future<int> claimMissions(List<String> ids) async => ((await _c.rpc('claim_missions', params: {'p_ids': ids})) as num?)?.toInt() ?? 0;
}

final gameStatsProvider=FutureProvider<GameStats>((ref){ref.watch(authScopeProvider);return ref.read(gameRepositoryProvider).get();});

final missionsProvider = FutureProvider.autoDispose<List<Mission>>((ref) {
  ref.watch(authScopeProvider);
  return ref.read(gameRepositoryProvider).missions();
});
