import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/design/bb.dart';
import '../../services/free_sports_api.dart';
import '../auth/data/account_switcher.dart';
import '../feed/data/posts_repository.dart';
import '../feed/models/feed_item.dart';
import '../feed/providers/feed_providers.dart';
import '../live_scores/match_data.dart';
import '../shared/models/sports_catalog.dart';

typedef League = ({String sport, String slug, String title, String kind});

/// Takımları logosuyla gelen ligler.
const teamLeagues = <League>[
  (sport: 'soccer', slug: 'tur.1', title: 'Süper Lig', kind: 'Futbol'),
  (sport: 'soccer', slug: 'eng.1', title: 'Premier League', kind: 'Futbol'),
  (sport: 'soccer', slug: 'esp.1', title: 'La Liga', kind: 'Futbol'),
  (sport: 'soccer', slug: 'ita.1', title: 'Serie A', kind: 'Futbol'),
  (sport: 'soccer', slug: 'ger.1', title: 'Bundesliga', kind: 'Futbol'),
  (sport: 'soccer', slug: 'fra.1', title: 'Ligue 1', kind: 'Futbol'),
  (sport: 'basketball', slug: 'nba', title: 'NBA', kind: 'Basketbol'),
  (sport: 'baseball', slug: 'mlb', title: 'MLB', kind: 'Beyzbol'),
  (sport: 'football', slug: 'nfl', title: 'NFL', kind: 'Amerikan futbolu'),
  (sport: 'hockey', slug: 'nhl', title: 'NHL', kind: 'Buz hokeyi'),
];

class Team {
  const Team({required this.name, this.logo = '', this.color, this.id = '', this.sport = '', this.league = '', this.leagueTitle = ''});
  final String name, logo, id, sport, league, leagueTitle;
  final Color? color;
  String get key => teamKey(name);

  /// Üstüne açık yazı gelebilen zemin; beyaz ya da sarı takım renginde lacivert kullanılır.
  Color get band => color == null || color!.computeLuminance() > .3 || color == const Color(0xFF000000) ? Palet.navy : color!;
}

final leagueTeamsProvider = FutureProvider.family<List<Team>, League>((ref, l) async {
  final rows = await FreeSportsApi.leagueTeams(l.sport, l.slug);
  return [
    for (final t in rows)
      Team(
        name: '${t['displayName'] ?? t['name'] ?? ''}',
        logo: '${(t['logos'] as List?)?.firstOrNull?['href'] ?? t['logo'] ?? ''}',
        color: switch (int.tryParse('${t['color'] ?? ''}', radix: 16)) { final int c => Color(0xFF000000 | c), _ => null },
        id: '${t['id'] ?? ''}', sport: l.sport, league: l.slug, leagueTitle: l.title, //
      ),
  ]..sort((a, b) => a.key.compareTo(b.key));
});

/// Logosu gelmeyen dallar (EuroLeague, voleybol, Formula 1).
final List<Team> plainTeams = [
  for (final l in sportsCatalog)
    if (const {'EuroLeague', 'Türkiye', 'Formula 1'}.contains(l.league))
      for (final t in l.teams) Team(name: t, leagueTitle: l.league == 'Türkiye' ? 'Voleybol' : l.league),
];

/// Bütün ligler; açılamayan lig ötekileri engellemez.
final allTeamsProvider = FutureProvider<List<Team>>((ref) async {
  final parts = await Future.wait([for (final l in teamLeagues) ref.watch(leagueTeamsProvider(l).future).then((x) => x, onError: (_) => const <Team>[])]);
  return [...parts.expand((x) => x), ...plainTeams];
});

Team? findTeam(Iterable<Team> all, String name) {
  final k = teamKey(name);
  return all.where((t) => t.key == k).firstOrNull;
}

typedef TeamRef = ({String sport, String league, String id});
final teamScheduleProvider = FutureProvider.autoDispose.family<List<EspnEvent>, TeamRef>((ref, t) => FreeSportsApi.teamSchedule(t.sport, t.league, t.id));

typedef TeamFace = ({String id, String name, String avatar});
List<TeamFace> facesOf(Object? v) => [for (final x in (v as List?) ?? const []) (id: '${x['id'] ?? ''}', name: '${x['name'] ?? 'Üye'}', avatar: '${x['avatar'] ?? ''}')];

final teamFansProvider = FutureProvider.autoDispose.family<({int count, List<TeamFace> faces}), String>((ref, name) async {
  ref.watch(authScopeProvider);
  final r = Map<String, dynamic>.from(await Supabase.instance.client.rpc('team_fans', params: {'p_names': [name]}) as Map);
  return (count: (r['count'] as num?)?.toInt() ?? 0, faces: facesOf(r['faces']));
});

final teamPostsProvider = FutureProvider.autoDispose.family<List<FeedItem>, String>((ref, name) async {
  ref.watch(authScopeProvider);
  final list = await ref.read(postsRepositoryProvider).teamPosts(name);
  ref.read(postStateProvider.notifier).adopt(list);
  return list;
});
