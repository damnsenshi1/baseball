import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sport_hub/features/live_scores/match_data.dart';
import 'package:sport_hub/services/free_sports_api.dart';

EspnEvent ev({bool live = false, bool done = false, String status = '', String detail = '', String league = 'eng.1'}) =>
    EspnEvent(id: '1', name: '', shortName: '', home: 'Aston Villa', away: 'Leeds United', homeScore: '2', awayScore: '0', status: status, statusDetail: detail, live: live, completed: done, league: league, date: DateTime.utc(2026, 12, 27, 16, 30));

Map<String, dynamic> team(String id, String name, String? side, Map<String, String> stats) => {
      if (side != null) 'homeAway': side,
      'team': {'id': id, 'displayName': name},
      'statistics': [for (final e in stats.entries) {'name': e.key, 'label': e.key, 'displayValue': e.value}],
    };

void main() {
  // Sayılar ESPN'in 401878737 numaralı gerçek maçından.
  const villa = {'Fouls': '9', 'Yellow Cards': '3', 'Corner Kicks': '5', 'Possession': '58.9', 'SHOTS': '19', 'ON GOAL': '6', 'Accurate Passes': '499', 'Passes': '570', 'Pass Completion %': '0.9'};
  const leeds = {'Fouls': '13', 'Yellow Cards': '2', 'Corner Kicks': '5', 'Possession': '41.1', 'SHOTS': '9', 'ON GOAL': '4', 'Accurate Passes': '330', 'Passes': '394', 'Pass Completion %': '0.8'};
  final header = {
    'competitions': [
      {
        'competitors': [
          {'homeAway': 'home', 'id': '10', 'score': '2', 'team': {'id': '10', 'displayName': 'Aston Villa'}},
          {'homeAway': 'away', 'id': '20', 'score': '0', 'team': {'id': '20', 'displayName': 'Leeds United'}},
        ],
      },
    ],
  };

  test('liste ve maç sayfası aynı anı gösterir', () {
    final page = ev(live: true, detail: "53'"), list = ev(live: true, detail: "47'");
    FreeSportsApi.remember([page]);
    FreeSportsApi.remember([list]);
    expect(matchClock(FreeSportsApi.latest(list)), '53. dk');
    FreeSportsApi.remember([ev(live: true, detail: "54'")]);
    expect(matchClock(FreeSportsApi.latest(page)), '54. dk');
    FreeSportsApi.remember([ev(done: true, detail: 'FT')]);
    expect(matchClock(FreeSportsApi.latest(page)), 'Bitti');
  });

  test('elle girilen maç: saat, dakika ve bitiş', () {
    Map<String, dynamic> m(String phase, int min) => {'id': 'x$phase$min', 'competition': 'Süper Kupa', 'home': 'Trabzonspor', 'away': 'Fenerbahçe', 'starts_at': '2027-01-05T17:30:00Z', 'phase': phase, 'phase_at': DateTime.now().toUtc().subtract(Duration(minutes: min)).toIso8601String(), 'home_score': 1, 'away_score': 0};
    String at(String phase, [int min = 0]) => matchClock(FreeSportsApi.extraEvent(m(phase, min)));
    expect(at('pre'), '20:30');
    expect(at('h1', 11), '12. dk');
    expect(at('h1', 46), '45+2. dk');
    expect(at('ht'), 'Devre');
    expect(at('h2', 0), '46. dk');
    expect(at('post'), 'Bitti');
    expect(at('off'), 'Ertelendi');
    final e = FreeSportsApi.extraEvent(m('h1', 3), {'fenerbahce': 'logo'});
    expect((e.live, e.awayLogo, e.homeScore), (true, 'logo', '1'));
  });

  test('sıradaki maçlar ligin takviminden bulunur', () async {
    final eski = FreeSportsApi.fetch;
    addTearDown(() => FreeSportsApi.fetch = eski);
    final istenen = <String>[];
    Map<String, dynamic> mac(String id, String gun) => {'id': id, 'date': '${gun}T17:00Z', 'status': {'type': {'state': 'pre'}}, 'competitions': [{'competitors': [{'homeAway': 'home', 'team': {'displayName': 'Fenerbahce'}}, {'homeAway': 'away', 'team': {'displayName': 'Amed SFK'}}]}]};
    FreeSportsApi.fetch = (u) async {
      istenen.add(u.query);
      if (u.query.contains('-')) return http.Response('{}', 400);
      final gun = u.queryParameters['dates'];
      return http.Response(jsonEncode({
        'leagues': [{'calendar': ['2026-12-21T08:00Z', '2027-01-15T08:00Z', '2027-01-16T08:00Z', '2027-03-01T08:00Z']}],
        'events': [if (gun == null) mac('eski', '2026-12-21') else mac(gun, '${gun.substring(0, 4)}-${gun.substring(4, 6)}-${gun.substring(6)}')],
      }), 200, headers: {'content-type': 'application/json; charset=utf-8'});
    };
    final list = await FreeSportsApi.scoreboardRange('soccer', 'tur.1', from: DateTime(2026, 12, 27), to: DateTime(2027, 1, 26));
    expect([for (final e in list) e.id], ['20270115', '20270116']);
    expect(istenen, hasLength(3));
  });

  test('iptal maçın skoru yazılmaz', () {
    expect(ev(done: true, status: 'Canceled').started, isFalse);
    expect(matchClock(ev(done: true, status: 'Canceled')), 'İptal');
  });

  test('istatistikler doğru takıma yazılır, kaynak sırası ters olsa bile', () {
    for (final teams in [
      [team('10', 'Aston Villa', 'home', villa), team('20', 'Leeds United', 'away', leeds)],
      [team('20', 'Leeds United', null, leeds), team('10', 'Aston Villa', null, villa)],
    ]) {
      final s = {for (final x in parseStats({'boxscore': {'teams': teams}, 'header': header}, ev(), sport: 'soccer')) x.label: x};
      expect((s['Topa sahip olma']!.home, s['Topa sahip olma']!.away), ('%59', '%41'));
      expect((s['Toplam şut']!.home, s['Toplam şut']!.away), ('19', '9'));
      expect((s['İsabetli şut']!.home, s['İsabetli şut']!.away), ('6', '4'));
      expect((s['Toplam pas']!.home, s['İsabetli pas']!.home, s['Pas isabeti']!.home), ('570', '499', '%88'));
      expect(s['Pas isabeti']!.away, '%84');
      expect(s['Toplam şut']!.homeShare, closeTo(19 / 28, .001));
    }
  });

  test('istatistik adlarında İngilizce kalmaz', () {
    final s = parseStats({'boxscore': {'teams': [team('10', 'Aston Villa', 'home', {...villa, 'Something New': '4'}), team('20', 'Leeds United', 'away', {...leeds, 'Something New': '4'})]}}, ev(), sport: 'soccer');
    expect(s.map((x) => x.label), isNot(contains('Something New')));
  });

  test('olaylar Türkçe, skor ilerler, en yenisi önce', () {
    Map<String, dynamic> e(String type, String min, String text, String team, [List<String> who = const []]) => {
          'type': {'type': type, 'text': type},
          'clock': {'displayValue': min},
          'text': text,
          'team': {'id': team},
          'scoringPlay': type.startsWith('goal'),
          'participants': [for (final w in who) {'athlete': {'displayName': w}}],
        };
    final m = parseMoments({
      'header': header,
      'keyEvents': [
        {'type': {'type': 'kickoff', 'text': 'Kickoff'}, 'clock': {'displayValue': ''}, 'text': 'First Half begins.'},
        e('goal', "12'", 'Goal! Aston Villa 1, Leeds United 0.', '10', ['Ollie Watkins', 'Morgan Rogers']),
        e('yellow-card', "20'", 'Melvin Bard (Leeds United) is shown the yellow card for a bad foul.', '20'),
        e('substitution', "60'", 'Substitution, Leeds United. Noah Okafor replaces Ilia Gruev.', '20'),
        e('goal---header', "70'", 'Goal!', '10', ['Ezri Konsa']),
        {'type': {'type': 'weird-thing', 'text': 'Weird'}, 'text': 'Some English sentence.'},
      ],
    }, ev());
    expect(m.map((x) => x.title), ['Ezri Konsa', 'Noah Okafor', 'Melvin Bard', 'Ollie Watkins', 'Maç başladı']);
    expect(m.first.score, '2–0');
    expect(m[1].detail, 'Çıkan: Ilia Gruev');
    expect(m[2].home, isFalse);
    expect(m[3].detail, 'Gol, asist: Morgan Rogers');
  });

  test('maç anı Türkçe', () {
    expect(matchClock(ev()), '19:30');
    expect(matchClock(ev(live: true, detail: "64'")), '64. dk');
    expect(matchClock(ev(live: true, detail: "90'+4'")), '90+4. dk');
    expect(matchClock(ev(live: true, status: 'Halftime', detail: 'HT'), long: true), 'Devre arası');
    expect(matchClock(ev(done: true, status: 'Full Time', detail: 'FT')), 'Bitti');
    expect(matchClock(ev(done: true, status: 'Final Score - After Penalties', detail: 'FT-Pens'), long: true), 'Penaltılarla bitti');
    expect(matchClock(ev(live: true, detail: '5:21 - 3rd', league: 'nba'), long: true), '3. çeyrek, 5:21');
    expect(matchClock(ev(live: true, detail: 'Top 7th', league: 'mlb'), long: true), '7. vuruş hakkı üst');
    expect(matchClock(ev(live: true, detail: 'In Progress')), 'Canlı');
    expect(matchClock(ev(status: 'Postponed', done: true)), 'Ertelendi');
  });

  test('tur adı ya Türkçedir ya da gösterilmez', () {
    expect(trRound('Round of 16 - 1st Leg'), 'Son 16 - ilk maç');
    expect(trRound('18'), '18. hafta');
    expect(trRound('Quarterfinals'), 'Çeyrek final');
    expect(trRound('Leeds lead 2-1 on aggregate'), '');
  });

  test('puan durumu okunur', () {
    final g = parseStandings({
      'children': [
        {'name': 'Premier League', 'standings': {'entries': [
          {'team': {'displayName': 'Arsenal'}, 'stats': [{'name': 'rank', 'displayValue': '1'}, {'name': 'points', 'displayValue': '37'}, {'name': 'pointDifferential', 'displayValue': '+14'}]},
        ]}},
      ],
    });
    expect((g.single.rows.single.team, g.single.rows.single.points, g.single.rows.single.diff), ('Arsenal', '37', '+14'));
  });
}
