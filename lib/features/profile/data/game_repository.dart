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
    _ => raw.trim().isEmpty ? 'night_stand' : raw.trim(),
  };

  static String normalizeFrame(String raw) => switch (raw.trim()) {
    'Klasik' || 'classic' => 'classic',
    'Streak' || 'streak_frame' => 'streak_frame',
    'Şampiyon' || 'Şampiyon Çerçeve' || 'champ_frame' => 'champ_frame',
    'Ateş Serisi' || 'fire_frame' => 'fire_frame',
    'fb_frame' => 'fb_frame',
    'gs_frame' => 'gs_frame',
    'bjk_frame' => 'bjk_frame',
    'basket_frame' => 'basket_frame',
    _ => raw.trim().isEmpty ? 'classic' : raw.trim(),
  };

  static String themeLabel(String raw) => switch (normalizeTheme(raw)) {
    'stadium_lights' => 'Saha Işıkları',
    'fb_theme' => 'Fenerbahçe Matchday',
    'gs_theme' => 'Galatasaray Matchday',
    'bjk_theme' => 'Beşiktaş Matchday',
    'pulse_bg' => 'Fan Pulse',
    _ => 'Gece Tribünü',
  };

  static String frameLabel(String raw) => switch (normalizeFrame(raw)) {
    'streak_frame' => 'Streak',
    'champ_frame' => 'Şampiyon',
    'fire_frame' => 'Ateş Serisi',
    'fb_frame' => 'Lacivert-Sarı',
    'gs_frame' => 'Kırmızı-Sarı',
    'bjk_frame' => 'Siyah-Beyaz',
    'basket_frame' => 'Potanın Ateşi',
    _ => 'Klasik',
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
  Future<void> recordQuiz(int score) async {
    await _c.rpc(
      'record_game_result',
      params: {'game_name': 'quiz', 'score_value': score},
    );
  }

  Future<void> recordReaction(int ms) async {
    await _c.rpc(
      'record_game_result',
      params: {'game_name': 'reaction', 'score_value': ms},
    );
  }

  Future<Set<String>> claimedMissions() async {try{final today=DateTime.now().toIso8601String().substring(0,10);final rows=await _c.from('mission_claims').select('mission_id').eq('user_id',uid).eq('claim_day',today);return (rows as List).map((e)=>e['mission_id'].toString()).toSet();}catch(_){return <String>{};}}

  Future<Map<String,int>> missionProgress() async {
    final since=DateTime.now().toUtc().subtract(const Duration(days:7)).toIso8601String();
    Future<int> count(String table,String userCol) async {try{final rows=await _c.from(table).select(userCol).eq(userCol,uid).gte('created_at',since);return (rows as List).length;}catch(_){return 0;}}
    return {
      'posts':await count('posts','user_id'),
      'comments':await count('comments','user_id'),
      'likes':await count('post_likes','user_id'),
      'follows':await count('follows','follower_id'),
      'poll_votes':await count('post_poll_votes','user_id'),
      'fan_match':await count('fan_match_actions','user_id'),
    };
  }

  Future<void> claimMission(String missionId) async {
    try { await _c.rpc('claim_mission_reward', params: {'mission_id': missionId}); }
    on PostgrestException catch (e) { if (e.code != '23505') rethrow; }
  }
  Future<void> claimMissions(Iterable<String> ids) async { for (final id in ids) { await claimMission(id); } }

  static final RegExp _uuidPattern = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-5][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$');

  Future<void> purchaseStoreItem(String itemId) async {
    final code = itemId.trim();
    if (code.isEmpty) throw Exception('Mağaza öğesi bulunamadı.');
    try {
      await _c.rpc('purchase_store_item_code', params: {'p_item_code': code});
      return;
    } on PostgrestException catch (e) {
      final missingNewRpc = e.code == 'PGRST202' ||
          e.message.toLowerCase().contains('purchase_store_item_code') &&
              (e.message.toLowerCase().contains('not found') || e.message.toLowerCase().contains('schema cache'));
      if (!missingNewRpc) rethrow;
    }

    // Compatibility fallback for older installations that kept UUID store rows.
    String? resolvedId;
    if (_uuidPattern.hasMatch(code)) {
      resolvedId = code;
    } else {
      for (final column in const ['code', 'slug', 'item_key']) {
        try {
          final row = await _c.from('store_items').select('id').eq(column, code).maybeSingle();
          final id = (row?['id'] ?? '').toString();
          if (_uuidPattern.hasMatch(id)) { resolvedId = id; break; }
        } catch (_) {}
      }
    }
    if (resolvedId != null) {
      await _c.rpc('purchase_store_item', params: {'item_id': resolvedId});
      return;
    }
    throw Exception('Mağaza backend RPC eksik. supabase/FINAL_V24_5_BACKEND.sql dosyasını Supabase SQL Editor’de bir kez çalıştır.');
  }

  Future<List<String>> inventory() async {
    // V24.2 uses stable text item codes and therefore does not depend on the
    // legacy user_inventory.item_id column type (UUID on some deployments).
    try {
      final rows = await _c.rpc('list_store_inventory_codes');
      return (rows as List)
          .map((e) => e is Map ? (e['item_code'] ?? '').toString() : e.toString())
          .where((x) => x.isNotEmpty)
          .toSet()
          .toList();
    } on PostgrestException catch (e) {
      final missingRpc = e.code == 'PGRST202' ||
          (e.message.toLowerCase().contains('list_store_inventory_codes') &&
              (e.message.toLowerCase().contains('not found') || e.message.toLowerCase().contains('schema cache')));
      if (!missingRpc) rethrow;
    }

    // Read-only legacy fallback so existing installs still open before the
    // final SQL migration is run. Purchasing text-code items is handled by the
    // compatibility logic in purchaseStoreItem().
    try {
      final rows = await _c.from('user_inventory').select('item_id').eq('user_id', uid);
      return (rows as List).map((e) => e['item_id'].toString()).toList();
    } catch (_) {
      return const <String>[];
    }
  }

  Future<void> saveStyle(String theme,String frame,{String? teamBadge,String? featuredCard}) async {
    final normalizedTheme=normalizeTheme(theme), normalizedFrame=normalizeFrame(frame);
    final game=<String,dynamic>{'user_id':uid,'profile_theme':normalizedTheme,'avatar_frame':normalizedFrame};
    final profile=<String,dynamic>{'profile_theme':normalizedTheme,'avatar_frame':normalizedFrame};
    if(teamBadge!=null){game['team_badge']=teamBadge;profile['team_badge']=teamBadge;}
    if(featuredCard!=null){game['featured_player_card']=featuredCard;profile['featured_player_card']=featuredCard;}
    await _c.from('user_game_stats').upsert(game,onConflict:'user_id');
    await _c.from('profiles').update(profile).eq('id',uid);
  }

  Future<void> equipTeamBadge(String itemCode) async {
    final stats=await get();
    await saveStyle(stats.theme,stats.frame,teamBadge:itemCode.trim());
  }

  Future<void> equipFeaturedCard(String itemCode) async {
    final stats=await get();
    await saveStyle(stats.theme,stats.frame,featuredCard:itemCode.trim());
  }
}

final gameStatsProvider=FutureProvider<GameStats>((ref){ref.watch(authScopeProvider);return ref.read(gameRepositoryProvider).get();});

final inventoryProvider=FutureProvider<List<String>>((ref){ref.watch(authScopeProvider);return ref.read(gameRepositoryProvider).inventory();});

final claimedMissionsProvider=FutureProvider<Set<String>>((ref){ref.watch(authScopeProvider);return ref.read(gameRepositoryProvider).claimedMissions();});
