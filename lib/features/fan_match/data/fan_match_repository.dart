import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/data/account_switcher.dart';

final fanMatchRepositoryProvider = Provider<FanMatchRepository>(
  (ref) => FanMatchRepository(),
);
final fanMatchCandidatesProvider = FutureProvider<List<FanMatchCandidate>>((ref) {
  ref.watch(authScopeProvider);
  return ref.read(fanMatchRepositoryProvider).candidates();
});
final fanMatchesProvider = FutureProvider<List<FanMatchCandidate>>((ref) {
  ref.watch(authScopeProvider);
  return ref.read(fanMatchRepositoryProvider).matches();
});

class FanMatchCandidate {
  final String id, username, displayName, avatarUrl, bio;
  final List<String> sports, teams, leagues;
  final int compatibility;
  final bool matched;
  const FanMatchCandidate({
    required this.id,
    required this.username,
    required this.displayName,
    required this.avatarUrl,
    required this.bio,
    required this.sports,
    required this.teams,
    required this.leagues,
    required this.compatibility,
    this.matched = false,
  });
}

class FanMatchRepository {
  final _c = Supabase.instance.client;
  String get uid => _c.auth.currentUser!.id;

  Future<List<FanMatchCandidate>> candidates() async {
    final mySports = await _values('user_interests','sport',uid);
    final myTeams = await _values('user_favorite_teams','team',uid);
    final myLeagues = await _values('user_favorite_leagues','league',uid);
    final acted = await _c.from('fan_match_actions').select('target_user_id').eq('user_id', uid);
    final excluded = <String>{uid,...(acted as List).map((e)=>e['target_user_id'].toString())};
    final rows = await _c.from('profiles').select('id,username,display_name,avatar_url,bio').neq('id',uid).limit(50);
    final out=<FanMatchCandidate>[];
    for(final p in List<Map<String,dynamic>>.from(rows as List)){
      final id=p['id'].toString(); if(excluded.contains(id))continue;
      final sports=await _values('user_interests','sport',id);
      final teams=await _values('user_favorite_teams','team',id);
      final leagues=await _values('user_favorite_leagues','league',id);
      final score=(25+_common(mySports,sports)*15+_common(myTeams,teams)*22+_common(myLeagues,leagues)*12).clamp(25,99);
      out.add(FanMatchCandidate(id:id,username:(p['username']??'').toString(),displayName:(p['display_name']??p['username']??'Taraftar').toString(),avatarUrl:(p['avatar_url']??'').toString(),bio:(p['bio']??'').toString(),sports:sports,teams:teams,leagues:leagues,compatibility:score));
    }
    out.sort((a,b)=>b.compatibility.compareTo(a.compatibility)); return out.take(30).toList();
  }

  Future<List<String>> _values(String table,String column,String userId) async {
    final rows=await _c.from(table).select(column).eq('user_id',userId);
    return (rows as List).map((e)=>(e[column]??'').toString()).where((e)=>e.isNotEmpty).toList();
  }

  Future<bool> react(String target, bool liked) async {
    await _c.from('fan_match_actions').upsert({
      'user_id': uid,
      'target_user_id': target,
      'action': liked ? 'like' : 'pass',
    }, onConflict: 'user_id,target_user_id');
    if (!liked) return false;
    final reciprocal = await _c
        .from('fan_match_actions')
        .select('id')
        .eq('user_id', target)
        .eq('target_user_id', uid)
        .eq('action', 'like')
        .maybeSingle();
    if (reciprocal == null) return false;
    final ids = [uid, target]..sort();
    await _c.from('fan_matches').upsert({
      'user_a': ids[0],
      'user_b': ids[1],
    }, onConflict: 'user_a,user_b');
    try{await _c.from('notifications').insert({'user_id':target,'actor_id':uid,'type':'fan_match','message':'seninle Fan Match oldu'});}catch(_){}
    return true;
  }

  Future<List<FanMatchCandidate>> matches() async {
    final rows = await _c
        .from('fan_matches')
        .select('user_a,user_b')
        .or('user_a.eq.$uid,user_b.eq.$uid')
        .order('created_at', ascending: false);
    final ids = (rows as List)
        .map(
          (e) => e['user_a'] == uid
              ? e['user_b'].toString()
              : e['user_a'].toString(),
        )
        .toList();
    if (ids.isEmpty) return [];
    final ps = await _c
        .from('profiles')
        .select(
          'id,username,display_name,avatar_url,bio',
        )
        .inFilter('id', ids);
    return List<Map<String, dynamic>>.from(ps as List)
        .map(
          (p) => FanMatchCandidate(
            id: p['id'].toString(),
            username: (p['username'] ?? '').toString(),
            displayName: (p['display_name'] ?? p['username'] ?? 'Taraftar')
                .toString(),
            avatarUrl: (p['avatar_url'] ?? '').toString(),
            bio: (p['bio'] ?? '').toString(),
            sports: const [],
            teams: const [],
            leagues: const [],
            compatibility: 100,
            matched: true,
          ),
        )
        .toList();
  }

  static int _common(List<String> a, List<String> b) =>
      a.toSet().intersection(b.toSet()).length;
}
