import '../../services/free_sports_api.dart';

/// Maç verisini Türkçeye çeviren ve ev sahibi/deplasman olarak ayıran saf kod.
/// Ekranlarda ev sahibi her zaman solda ya da üsttedir.

class MatchStat {
  const MatchStat(this.label, this.home, this.away, this.homeValue, this.awayValue);
  final String label, home, away;
  final double homeValue, awayValue;

  /// Çubukta ev sahibinin payı.
  double get homeShare {
    final t = homeValue + awayValue;
    return t <= 0 ? .5 : homeValue / t;
  }
}

enum MatchEventKind { goal, ownGoal, penalty, missedPenalty, yellow, red, substitution, video, info }

class MatchMoment {
  const MatchMoment({required this.minute, required this.kind, required this.title, this.detail = '', this.home, this.score = ''});
  final String minute, title, detail, score;
  final MatchEventKind kind;

  /// true ev sahibi, false deplasman, null iki takıma da ait değil.
  final bool? home;
}

class Player {
  const Player({required this.name, required this.number, required this.position, required this.starter, this.captain = false, this.out = '', this.goals = 0, this.yellow = false, this.red = false});
  final String name, number, position, out;
  final bool starter, captain, yellow, red;
  final int goals;
}

class Lineup {
  const Lineup({required this.team, required this.formation, required this.players});
  final String team, formation;
  final List<Player> players;
}

class StandingRow {
  const StandingRow({required this.rank, required this.team, required this.logo, required this.played, required this.wins, required this.draws, required this.losses, required this.diff, required this.points});
  final int rank;
  final String team, logo, played, wins, draws, losses, diff, points;
}

class StandingGroup {
  const StandingGroup(this.name, this.rows);
  final String name;
  final List<StandingRow> rows;
}

String _s(Object? v) => (v ?? '').toString().trim();
Map<String, dynamic> _m(Object? v) => v is Map ? Map<String, dynamic>.from(v) : const {};
List<Map<String, dynamic>> _l(Object? v) => v is List ? [for (final x in v) if (x is Map) Map<String, dynamic>.from(x)] : const [];

/// Büyük/küçük harf, işaret ve Türkçe harf farkını yok sayar: "Beşiktaş" ile "Besiktas" aynıdır.
String teamKey(String v) {
  const from = 'çğıöşüâîûéèáàãñôíóúäëï', to = 'cgiosuaiueeaaanoiouaei';
  final b = StringBuffer();
  for (final ch in v.replaceAll('İ', 'i').toLowerCase().split('')) {
    final i = from.indexOf(ch);
    b.write(i < 0 ? ch : to[i]);
  }
  return b.toString().replaceAll(RegExp('[^a-z0-9]'), '');
}

// ---------------------------------------------------------------- İstatistik

/// Futbolda gösterilecek satırlar ve sırası. Anahtar: kaynağın adı ya da etiketi.
const _soccer = <(String, List<String>)>[
  ('Topa sahip olma', ['possessionpct', 'possession']),
  ('Toplam şut', ['totalshots', 'shots']),
  ('İsabetli şut', ['shotsontarget', 'ongoal']),
  ('Engellenen şut', ['blockedshots']),
  ('Korner', ['woncorners', 'cornerkicks']),
  ('Ofsayt', ['offsides']),
  ('Toplam pas', ['totalpasses', 'passes']),
  ('İsabetli pas', ['accuratepasses']),
  ('Pas isabeti', []),
  ('İsabetli orta', ['accuratecrosses']),
  ('İsabetli uzun top', ['accuratelongballs']),
  ('Kazanılan ikili mücadele', ['effectivetackles']),
  ('Top kapma', ['interceptions']),
  ('Uzaklaştırma', ['totalclearance', 'clearances']),
  ('Kurtarış', ['saves']),
  ('Faul', ['foulscommitted', 'fouls']),
  ('Sarı kart', ['yellowcards']),
  ('Kırmızı kart', ['redcards']),
];

const _other = <(String, List<String>)>[
  // Basketbol
  ('Saha içi isabet', ['fieldgoalsmadefieldgoalsattempted', 'fg']),
  ('Saha içi yüzdesi', ['fieldgoalpct', 'fieldgoal']),
  ('Üç sayı isabeti', ['threepointfieldgoalsmadethreepointfieldgoalsattempted', '3pt']),
  ('Üç sayı yüzdesi', ['threepointfieldgoalpct', 'threepoint']),
  ('Serbest atış', ['freethrowsmadefreethrowsattempted', 'ft']),
  ('Ribaund', ['totalrebounds', 'rebounds']),
  ('Hücum ribaundu', ['offensiverebounds']),
  ('Asist', ['assists']),
  ('Top çalma', ['steals']),
  ('Blok', ['blocks']),
  ('Top kaybı', ['totalturnovers', 'turnovers']),
  ('Boyalı alan sayısı', ['pointsinpaint']),
  ('Hızlı hücum sayısı', ['fastbreakpoints']),
  ('En büyük fark', ['largestlead']),
  // Beyzbol
  ('Vuruş', ['hits']),
  ('Sayı', ['runs']),
  ('Tam tur vuruşu', ['homeruns']),
  ('Sayı getiren vuruş', ['rbis']),
  ('Vuruş ortalaması', ['avg']),
  ('Üç vuruşla eleme', ['strikeouts']),
  ('Yürüyüş', ['walks']),
  ('Hata', ['errors']),
  // Amerikan futbolu ve hokey
  ('İlk hak', ['firstdowns']),
  ('Toplam yarda', ['totalyards']),
  ('Pas yardası', ['netpassingyards']),
  ('Koşu yardası', ['rushingyards']),
  ('Topla oynama süresi', ['possessiontime']),
  ('Şut', ['shotstotal']),
  ('Engellenen şut', ['blockedshots']),
  ('Vücut teması', ['hitstotal']),
  ('Güç oyunu golü', ['powerplaygoals']),
  ('Başlama vuruşu yüzdesi', ['faceoffpercent']),
  ('Faul', ['fouls']),
];

String _statKey(String v) => v.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

double _num(String v) {
  final head = v.contains('-') && !v.startsWith('-') ? v.split('-').first : v;
  final parts = head.split(':');
  if (parts.length == 2) return (double.tryParse(parts[0]) ?? 0) * 60 + (double.tryParse(parts[1]) ?? 0);
  return double.tryParse(head.replaceAll('%', '').replaceAll(',', '.').trim()) ?? 0;
}

/// Takım istatistikleri. Kaynaktaki sıra değil, takımın ev/deplasman kaydı esas alınır.
List<MatchStat> parseStats(Map<String, dynamic> data, EspnEvent event, {required String sport}) {
  final teams = _l(_m(data['boxscore'])['teams']);
  if (teams.length < 2) return const [];
  final side = _sides(data, event);
  Map<String, String>? home, away;
  for (final t in teams) {
    final values = <String, String>{};
    void read(Map<String, dynamic> x) {
      final v = _s(x['displayValue'] ?? x['value']);
      if (v.isEmpty) return;
      for (final k in [x['name'], x['label'], x['displayName'], x['abbreviation']]) {
        final key = _statKey(_s(k));
        if (key.isNotEmpty) values.putIfAbsent(key, () => v);
      }
    }

    for (final x in _l(t['statistics'])) {
      final nested = _l(x['stats']);
      nested.isEmpty ? read(x) : nested.forEach(read);
    }
    final declared = _s(t['homeAway']).toLowerCase();
    final isHome = declared == 'home' ? true : declared == 'away' ? false : side(_m(t['team']), _s(t['id']));
    if (isHome == true) home = values;
    if (isHome == false) away = values;
  }
  if (home == null || away == null) return const [];

  String? pick(Map<String, String> v, List<String> keys) {
    for (final k in keys) {
      if (v[k] != null) return v[k];
    }
    return null;
  }

  String pct(double v) => '%${v.round()}';
  final out = <MatchStat>[];
  for (final (label, keys) in sport == 'soccer' ? _soccer : _other) {
    if (out.any((x) => x.label == label)) continue;
    if (label == 'Pas isabeti') {
      // Kaynak yüzdeyi 0,8 gibi yuvarlıyor; gerçek oran pas sayılarından çıkar.
      double? rate(Map<String, String> v) {
        final all = _num(v['totalpasses'] ?? v['passes'] ?? ''), ok = _num(v['accuratepasses'] ?? '');
        return all > 0 && ok <= all ? ok / all * 100 : null;
      }

      final h = rate(home), a = rate(away);
      if (h != null && a != null) out.add(MatchStat(label, pct(h), pct(a), h, a));
      continue;
    }
    final h = pick(home, keys), a = pick(away, keys);
    if (h == null || a == null) continue;
    final hv = _num(h), av = _num(a);
    if (label == 'Topa sahip olma' || label.endsWith('yüzdesi')) {
      out.add(MatchStat(label, pct(hv), pct(av), hv, av));
    } else {
      out.add(MatchStat(label, h.replaceAll('-', '/'), a.replaceAll('-', '/'), hv, av));
    }
  }
  return out;
}

/// Takımın ev sahibi olup olmadığını kimliğinden, olmazsa adından bulur.
bool? Function(Map<String, dynamic> team, String id) _sides(Map<String, dynamic> data, EspnEvent event) {
  final ids = <String, bool>{};
  final comps = _l(_m(data['header'])['competitions']);
  for (final c in comps.isEmpty ? const <Map<String, dynamic>>[] : _l(comps.first['competitors'])) {
    final home = _s(c['homeAway']).toLowerCase();
    if (home != 'home' && home != 'away') continue;
    for (final id in [c['id'], _m(c['team'])['id']]) {
      if (_s(id).isNotEmpty) ids[_s(id)] = home == 'home';
    }
  }
  return (team, id) {
    for (final x in [_s(team['id']), id]) {
      if (ids.containsKey(x)) return ids[x];
    }
    final names = {for (final n in ['displayName', 'shortDisplayName', 'name']) teamKey(_s(team[n]))}..remove('');
    if (names.contains(teamKey(event.home))) return true;
    if (names.contains(teamKey(event.away))) return false;
    return null;
  };
}

// ---------------------------------------------------------------- Olaylar

/// Maçın önemli anları; en yenisi önce.
List<MatchMoment> parseMoments(Map<String, dynamic> data, EspnEvent event) {
  final side = _sides(data, event);
  final comps = _l(_m(data['header'])['competitions']);
  final raw = _l(data['keyEvents']).isNotEmpty
      ? _l(data['keyEvents'])
      : _l(data['scoringPlays']).isNotEmpty
          ? _l(data['scoringPlays'])
          : comps.isEmpty
              ? const <Map<String, dynamic>>[]
              : _l(comps.first['details']);
  final out = <MatchMoment>[];
  final seen = <String>{};
  var h = 0, a = 0;
  for (final x in raw) {
    final type = _m(x['type']);
    final slug = '${_s(type['type'])} ${_s(type['text'])}'.toLowerCase();
    final text = _s(x['text']);
    final clock = _m(x['clock']);
    final minute = _s(clock['displayValue']);
    final team = _m(x['team']);
    final home = team.isEmpty ? null : side(team, '');
    final people = [for (final p in [..._l(x['participants']), ..._l(x['athletesInvolved'])]) _s(_m(p['athlete'])['displayName']).isNotEmpty ? _s(_m(p['athlete'])['displayName']) : _s(p['displayName'])]..removeWhere((e) => e.isEmpty);
    String first(RegExp r) => _s(r.firstMatch(text)?.group(1));

    MatchEventKind kind;
    String title, detail = '', score = '';
    final own = slug.contains('own') && slug.contains('goal');
    final scored = own || x['scoringPlay'] == true || (slug.contains('goal') && !slug.contains('goalkeeper') && !slug.contains('kick') && !slug.contains('no goal')) || (slug.contains('penalty') && slug.contains('scored'));
    if (scored) {
      final who = people.isNotEmpty ? people.first : first(RegExp(r'\.\s+([^.(]+?)\s*\('));
      final hs = _s(x['homeScore']), as = _s(x['awayScore']);
      if (hs.isNotEmpty && as.isNotEmpty) {
        h = int.tryParse(hs) ?? h;
        a = int.tryParse(as) ?? a;
      } else if (home != null) {
        // Kendi kalesine golde kaynak, golü yazılan takımı bildirir.
        home ? h++ : a++;
      }
      score = '$h–$a';
      kind = own ? MatchEventKind.ownGoal : slug.contains('penalty') ? MatchEventKind.penalty : MatchEventKind.goal;
      title = who.isEmpty ? 'Gol' : who;
      final assist = !own && people.length > 1 ? people[1] : first(RegExp(r'Assisted by ([^.]+?)(?: with| following|\.)'));
      detail = own ? 'Kendi kalesine' : slug.contains('penalty') ? 'Penaltıdan gol' : slug.contains('header') ? 'Kafa golü${assist.isEmpty ? '' : ', asist: $assist'}' : assist.isEmpty ? 'Gol' : 'Gol, asist: $assist';
    } else if (slug.contains('penalty') && (slug.contains('miss') || slug.contains('saved'))) {
      kind = MatchEventKind.missedPenalty;
      title = people.isNotEmpty ? people.first : 'Penaltı kaçtı';
      detail = slug.contains('saved') ? 'Penaltıyı kaleci kurtardı' : 'Penaltı kaçtı';
    } else if (slug.contains('yellow') && slug.contains('card') || slug.contains('red') && slug.contains('card')) {
      final red = slug.contains('red');
      kind = red ? MatchEventKind.red : MatchEventKind.yellow;
      title = people.isNotEmpty ? people.first : first(RegExp(r'^([^(]+?)\s*\('));
      detail = red ? (slug.contains('second') || slug.contains('yellow') ? 'İkinci sarıdan kırmızı kart' : 'Kırmızı kart') : 'Sarı kart';
      if (title.isEmpty) title = detail;
    } else if (slug.contains('substitution')) {
      kind = MatchEventKind.substitution;
      final m = RegExp(r'\.\s*(.+?) replaces (.+?)(?: because.*)?\.').firstMatch(text);
      final inn = m != null ? _s(m.group(1)) : people.isNotEmpty ? people.first : '';
      final out0 = m != null ? _s(m.group(2)) : people.length > 1 ? people[1] : '';
      title = inn.isEmpty ? 'Oyuncu değişikliği' : inn;
      detail = out0.isEmpty ? 'Oyuna girdi' : 'Çıkan: $out0';
    } else if (slug.contains('var')) {
      kind = MatchEventKind.video;
      title = 'Video hakem incelemesi';
    } else {
      final info = _phase(slug);
      if (info.isEmpty) continue;
      kind = MatchEventKind.info;
      title = info;
    }
    if (!seen.add('$minute|$kind|$title|$detail|$score')) continue;
    out.add(MatchMoment(minute: minute, kind: kind, title: title, detail: detail, home: home, score: score));
  }
  return out.reversed.toList();
}

String _phase(String slug) {
  if (slug.contains('kickoff')) return 'Maç başladı';
  if (slug.contains('halftime')) return 'İlk yarı bitti';
  if (slug.contains('start-2nd') || slug.contains('second half')) return 'İkinci yarı başladı';
  if (slug.contains('end-regular') || slug.contains('full-time') || slug.contains('full time')) return 'Maç bitti';
  if (slug.contains('extra-time') || slug.contains('extra time')) return slug.contains('end') ? 'Uzatmalar bitti' : 'Uzatmalar başladı';
  if (slug.contains('shootout')) return 'Seri penaltılar';
  return '';
}

// ---------------------------------------------------------------- Kadrolar

/// [0] ev sahibi, [1] deplasman.
List<Lineup> parseLineups(Map<String, dynamic> data, EspnEvent event) {
  final side = _sides(data, event);
  Lineup? home, away;
  for (final r in _l(data['rosters'])) {
    final team = _m(r['team']);
    final players = [
      for (final p in _l(r['roster']))
        Player(
          name: _s(_m(p['athlete'])['displayName']),
          number: _s(p['jersey']),
          position: trPosition(_s(_m(p['position'])['name']), _s(_m(p['position'])['abbreviation'])),
          starter: p['starter'] == true,
          out: _s(_m(_m(p['subbedOutFor'])['athlete'])['displayName']),
          goals: _l(p['plays']).where((x) => x['scoringPlay'] == true && x['ownGoal'] != true).length,
          yellow: _l(p['plays']).any((x) => x['yellowCard'] == true),
          red: _l(p['plays']).any((x) => x['redCard'] == true),
        ),
    ]..removeWhere((p) => p.name.isEmpty);
    if (players.isEmpty) continue;
    final l = Lineup(team: _s(team['displayName']), formation: _s(r['formation']), players: players);
    final declared = _s(r['homeAway']).toLowerCase();
    final isHome = declared.isEmpty ? side(team, '') : declared == 'home';
    if (isHome == true) home = l;
    if (isHome == false) away = l;
  }
  return [if (home != null) home, if (away != null) away];
}

String trPosition(String name, String abbr) {
  final v = name.toLowerCase(), k = abbr.toUpperCase();
  if (v.contains('goalkeeper') || k == 'G') return 'Kaleci';
  if (v.contains('substitute') || k == 'SUB') return 'Yedek';
  final wing = v.contains('left') ? 'Sol ' : v.contains('right') ? 'Sağ ' : '';
  if (v.contains('back')) return wing.isEmpty ? 'Stoper' : v.contains('center') ? '${wing.trim()} stoper' : '${wing.trim()} bek';
  if (v.contains('defender')) return v.contains('center') || wing.isEmpty ? 'Stoper' : '${wing.trim()} bek';
  if (v.contains('attacking midfielder')) return 'Ofansif orta saha';
  if (v.contains('defensive midfielder')) return 'Ön libero';
  if (v.contains('midfielder')) return 'Orta saha';
  if (v.contains('winger')) return '${wing}kanat'.trim();
  if (v.contains('forward') || v.contains('striker')) return wing.isEmpty || v.contains('center') ? 'Forvet' : '${wing}kanat'.trim();
  return '';
}

// ---------------------------------------------------------------- Puan durumu

List<StandingGroup> parseStandings(Map<String, dynamic> data) {
  final out = <StandingGroup>[];
  void scan(Map<String, dynamic> node) {
    final entries = _l(_m(node['standings'])['entries']);
    if (entries.isNotEmpty) {
      final rows = <StandingRow>[];
      for (final e in entries) {
        final team = _m(e['team']);
        final logos = _l(team['logos']);
        String stat(String n) => _s(_l(e['stats']).where((s) => _s(s['name']) == n).firstOrNull?['displayValue']);
        final name = _s(team['displayName']);
        if (name.isEmpty) continue;
        rows.add(StandingRow(
          rank: int.tryParse(stat('rank')) ?? rows.length + 1,
          team: name,
          logo: logos.isEmpty ? '' : _s(logos.first['href']),
          played: stat('gamesPlayed'),
          wins: stat('wins'),
          draws: stat('ties'),
          losses: stat('losses'),
          diff: stat('pointDifferential'),
          points: stat('points'),
        ));
      }
      rows.sort((a, b) => a.rank.compareTo(b.rank));
      if (rows.isNotEmpty) out.add(StandingGroup(_s(node['name']).replaceAll('Group', 'Grup'), rows));
    }
    _l(node['children']).forEach(scan);
  }

  scan(data);
  return out;
}

// ---------------------------------------------------------------- Durum yazıları

DateTime? turkeyTime(DateTime? d) => d?.toUtc().add(const Duration(hours: 3));

String clockLabel(DateTime? d) {
  final t = turkeyTime(d);
  return t == null ? '' : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

const months = ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'];
const monthsShort = ['Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz', 'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara'];
const daysShort = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];

String fullDate(DateTime? d) {
  final t = turkeyTime(d);
  return t == null ? 'Tarih bekleniyor' : '${t.day} ${months[t.month - 1]} ${clockLabel(d)}';
}

String dayLabel(DateTime? d) {
  final t = turkeyTime(d);
  return t == null ? 'Tarih bekleniyor' : '${t.day} ${months[t.month - 1]}';
}

/// Maçın anı: "64. dk", "Devre arası", "Bitti", "19:30". Kaynağın İngilizcesi ekrana çıkmaz.
String matchClock(EspnEvent e, {bool long = false}) {
  final all = '${e.status} ${e.statusDetail}'.toLowerCase();
  if (all.contains('postpon')) return 'Ertelendi';
  if (all.contains('cancel')) return 'İptal';
  if (all.contains('abandon') || all.contains('suspend')) return 'Yarıda kaldı';
  if (all.contains('delay')) return 'Gecikti';
  if (e.completed) {
    if (all.contains('pen')) return long ? 'Penaltılarla bitti' : 'Pen.';
    if (all.contains('aet') || all.contains('extra') || RegExp(r'\bot\b|/\d*ot').hasMatch(all)) return long ? 'Uzatmada bitti' : 'Uzt.';
    return 'Bitti';
  }
  if (!e.live) return clockLabel(e.date);
  if (all.contains('halftime') || RegExp(r'\bht\b').hasMatch(all)) return long ? 'Devre arası' : 'Devre';
  final min = RegExp(r"(\d{1,3})'(?:\s*\+\s*(\d{1,2}))?").firstMatch(e.statusDetail);
  if (min != null) return '${min[1]}${min[2] == null ? '' : '+${min[2]}'}. ${long ? 'dakika' : 'dk'}';
  final inning = RegExp(r'(top|bottom|bot|mid|middle|end)\s+(\d+)').firstMatch(all);
  if (inning != null) {
    final half = switch (inning[1]) { 'top' => 'üst', 'bottom' || 'bot' => 'alt', 'end' => 'sonu', _ => 'ortası' };
    return '${inning[2]}. vuruş hakkı $half'.replaceFirst(' vuruş hakkı', long ? ' vuruş hakkı' : '');
  }
  final quarter = RegExp(r'(?:(\d{1,2}:\d{2}|\d{1,2}\.\d)\s*-\s*)?(\d)(?:st|nd|rd|th)').firstMatch(all);
  if (quarter != null) {
    final unit = e.league == 'nhl' ? 'periyot' : e.league.contains('volley') || e.league.contains('tennis') ? 'set' : 'çeyrek';
    final end = all.contains('end of');
    return end ? '${quarter[2]}. $unit bitti' : long && quarter[1] != null ? '${quarter[2]}. $unit, ${quarter[1]}' : '${quarter[2]}. $unit';
  }
  final set = RegExp(r'set\s*(\d)').firstMatch(all);
  if (set != null) return '${set[1]}. set';
  if (all.contains('shootout')) return 'Penaltılar';
  return 'Canlı';
}

String trRound(String v) {
  var x = v.trim();
  final week = RegExp(r'^\d+$').hasMatch(x);
  if (week) return '$x. hafta';
  const map = {
    r'1st leg|first leg': 'ilk maç',
    r'2nd leg|second leg': 'rövanş',
    r'round of 16': 'son 16',
    r'round of 32': 'son 32',
    r'quarter-?finals?': 'çeyrek final',
    r'semi-?finals?': 'yarı final',
    r'final': 'final',
    r'group stage': 'grup aşaması',
    r'league phase': 'lig aşaması',
    r'group ([a-h])': 'grup',
    r'play-?offs?': 'play-off',
    r'qualifying': 'eleme',
    r'regular season': '',
    r'standard|std': '',
    r'round': 'tur',
  };
  for (final e in map.entries) {
    x = x.replaceAll(RegExp(e.key, caseSensitive: false), e.value);
  }
  x = x.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  // Tanınmayan İngilizce bir ibare kaldıysa göstermemek daha doğru.
  final known = {...map.values.expand((s) => s.split(' ')), 'ilk', 'son'};
  final words = x.toLowerCase().split(RegExp(r'[^a-zçğıöşü\-]+')).where((w) => w.length > 2);
  if (words.any((w) => !known.contains(w))) return '';
  return x.isEmpty ? '' : x[0].replaceAll('i', 'İ').toUpperCase() + x.substring(1);
}

/// Özet yanıtından maçın güncel hâli (skor, dakika, takımlar).
EspnEvent refreshEvent(Map<String, dynamic> data, EspnEvent old) {
  final comps = _l(_m(data['header'])['competitions']);
  if (comps.isEmpty) return old;
  final c = comps.first;
  Map<String, dynamic> side(String v) => _l(c['competitors']).where((x) => _s(x['homeAway']) == v).firstOrNull ?? const {};
  final h = side('home'), a = side('away');
  if (h.isEmpty || a.isEmpty) return old;
  String or(String v, String d) => v.isEmpty ? d : v;
  String logo(Map<String, dynamic> t) => _s(t['logo']).isNotEmpty ? _s(t['logo']) : _s(_l(t['logos']).firstOrNull?['href']);
  final st = _m(c['status']), type = _m(st['type']);
  final state = _s(type['state']);
  final ht = _m(h['team']), at = _m(a['team']);
  return EspnEvent(
    id: old.id,
    name: old.name,
    shortName: old.shortName,
    home: or(_s(ht['displayName']), old.home),
    away: or(_s(at['displayName']), old.away),
    homeLogo: or(old.homeLogo, logo(ht)),
    awayLogo: or(old.awayLogo, logo(at)),
    homeScore: or(_s(h['score']), old.homeScore),
    awayScore: or(_s(a['score']), old.awayScore),
    status: or(_s(type['description']), old.status),
    statusDetail: or(_s(type['shortDetail']), or(_s(st['displayClock']), old.statusDetail)),
    live: state.isEmpty ? old.live : state == 'in',
    completed: state.isEmpty ? old.completed : state == 'post',
    date: DateTime.tryParse(_s(c['date'])) ?? old.date,
    league: old.league,
    competition: old.competition,
    region: old.region,
    round: old.round,
    venue: or(old.venue, _s(_m(_m(data['gameInfo'])['venue'])['fullName'])),
  );
}
