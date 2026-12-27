import 'dart:convert';
import 'dart:io';
import '../models/match.dart';
import '../models/content.dart';

class MlbApi {
  static Future<dynamic> _json(String path, Map<String, String> query) async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(
        Uri.https('statsapi.mlb.com', path, query),
      );
      req.headers.set('accept', 'application/json');
      final res = await req.close();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('MLB API ${res.statusCode}');
      }
      return jsonDecode(await res.transform(utf8.decoder).join());
    } finally {
      client.close(force: true);
    }
  }

  static Future<List<Match>> schedule() async {
    final now = DateTime.now();
    String d(DateTime x) =>
        '${x.month.toString().padLeft(2, '0')}/${x.day.toString().padLeft(2, '0')}/${x.year}';
    final j = await _json('/api/v1/schedule', {
      'sportId': '1',
      'startDate': d(now.subtract(const Duration(days: 1))),
      'endDate': d(now.add(const Duration(days: 2))),
      'hydrate': 'linescore,team',
    });
    final out = <Match>[];
    for (final day in (j['dates'] ?? [])) {
      for (final g in (day['games'] ?? [])) {
        final st = (g['status']?['abstractGameState'] ?? 'Preview').toString();
        final detailed = (g['status']?['detailedState'] ?? '').toString();
        final ls = g['linescore'];
        final inning = (ls?['currentInning'] ?? 0) as int;
        final half = (ls?['inningHalf'] ?? 'Top').toString();
        final offense = ls?['offense'];
        final bases = <bool>[
          offense?['first'] != null,
          offense?['second'] != null,
          offense?['third'] != null,
        ];
        String status = st == 'Live'
            ? 'live'
            : st == 'Final'
            ? 'finished'
            : 'upcoming';
        final home = g['teams']?['home'];
        final away = g['teams']?['away'];
        final ht = (home?['team']?['name'] ?? 'Home').toString(),
            at = (away?['team']?['name'] ?? 'Away').toString();
        String abbr(String s) {
          final p = s.split(' ').where((e) => e.isNotEmpty).toList();
          final a = p.length > 1 ? p.map((e) => e[0]).join() : s;
          return a.substring(0, a.length.clamp(1, 3)).toUpperCase();
        }

        out.add(
          Match(
            id: '${g['gamePk']}',
            homeTeam: ht,
            awayTeam: at,
            homeTeamLogo: abbr(ht),
            awayTeamLogo: abbr(at),
            homeScore: (home?['score'] ?? 0) as int,
            awayScore: (away?['score'] ?? 0) as int,
            status: status,
            dateTime: DateTime.tryParse(g['gameDate'] ?? '')?.toLocal() ?? now,
            league: 'MLB',
            inning: inning,
            outs: (ls?['outs'] ?? 0) as int,
            topInning: half.toLowerCase().contains('top'),
            bases: bases,
            pitcher: (ls?['defense']?['pitcher']?['fullName'] ?? '').toString(),
            batter: (ls?['offense']?['batter']?['fullName'] ?? '').toString(),
            detail: detailed,
          ),
        );
      }
    }
    out.sort((a, b) => a.dateTime.compareTo(b.dateTime));
    return out;
  }

  static Future<List<StandingRow>> standings() async {
    final j = await _json('/api/v1/standings', {
      'leagueId': '103,104',
      'season': '${DateTime.now().year}',
      'standingsTypes': 'regularSeason',
      'hydrate': 'team',
    });
    final out = <StandingRow>[];
    for (final r in (j['records'] ?? [])) {
      for (final t in (r['teamRecords'] ?? [])) {
        out.add(
          StandingRow(
            team: (t['team']?['name'] ?? '').toString(),
            wins: t['wins'] ?? 0,
            losses: t['losses'] ?? 0,
            pct: (t['winningPercentage'] ?? '').toString(),
            division: (r['division']?['name'] ?? 'MLB').toString(),
          ),
        );
      }
    }
    return out;
  }

  static Future<List<NewsArticle>> news() async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(
        Uri.parse('https://www.mlb.com/feeds/news/rss.xml'),
      );
      final res = await req.close();
      if (res.statusCode != 200) throw HttpException('News ${res.statusCode}');
      final xml = await res.transform(utf8.decoder).join();
      String clean(String s) => s
          .replaceAll(RegExp(r'<!\[CDATA\[|\]\]>'), '')
          .replaceAll(RegExp(r'<[^>]+>'), '')
          .replaceAll('&amp;', '&')
          .replaceAll('&#39;', "'")
          .trim();
      final items = RegExp(
        r'<item>(.*?)</item>',
        dotAll: true,
      ).allMatches(xml).take(20);
      String tag(String x, String name) =>
          RegExp(
            '<$name[^>]*>(.*?)</$name>',
            dotAll: true,
          ).firstMatch(x)?.group(1) ??
          '';
      return items
          .map((m) {
            final x = m.group(1)!;
            return NewsArticle(
              id: clean(tag(x, 'guid')).isEmpty
                  ? clean(tag(x, 'link'))
                  : clean(tag(x, 'guid')),
              category: 'MLB',
              title: clean(tag(x, 'title')),
              summary: clean(tag(x, 'description')),
              region: 'ABD',
              publishedAt:
                  DateTime.tryParse(clean(tag(x, 'pubDate')))?.toLocal() ??
                  DateTime.now(),
              url: clean(tag(x, 'link')),
            );
          })
          .where((n) => n.title.isNotEmpty)
          .toList();
    } finally {
      client.close(force: true);
    }
  }
}
