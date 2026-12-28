import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import 'country_names.dart';

/// Modül 19 — Ücretsiz (API key gerektirmeyen) spor API'leri.
/// ESPN scoreboard, TheSportsDB, Jolpica (F1) ve Open-Meteo tamamen
/// ücretsizdir; key isteyenler `SportsApiConfig` üzerinden okunur.
class FreeSportsApi {
  FreeSportsApi._();

  static final Map<String,List<EspnEvent>> _scoreCache = {};
  static final Map<String,DateTime> _scoreCacheAt = {};
  static const Map<String,String> _sportsDbLeagueIds={
    'nba':'4387','mlb':'4424','nfl':'4391','nhl':'4380',
  };

  /// Liste ile maç sayfası kaynağın ayrı adreslerinden, farklı anlarda beslenir.
  /// Her maçın görülen en ileri hâli burada tutulur; bütün ekranlar onu gösterir.
  static final Map<String, (EspnEvent, DateTime)> _latest = {};
  static final _sportOf = <String, String>{};
  static DateTime _liveAt = DateTime(2000);
  static final latestChanged = ValueNotifier<int>(0);

  static double _progress(EspnEvent e) {
    if (e.completed) return 1000;
    if (!e.live) return -1;
    final text = '${e.status} ${e.statusDetail}'.toLowerCase();
    if (text.contains('halftime') || RegExp(r'\bht\b').hasMatch(text)) return 45.99;
    final m = RegExp(r"(\d{1,3})'(?:\s*\+\s*(\d{1,2}))?").firstMatch(e.statusDetail);
    return m == null ? 0 : int.parse(m[1]!) + (int.tryParse(m[2] ?? '') ?? 0) / 100;
  }

  static void remember(Iterable<EspnEvent> events) {
    var changed = false;
    final now = DateTime.now();
    for (final e in events) {
      if (e.id.isEmpty) continue;
      final old = _latest[e.id];
      // Eski yanıt yenisini geri almaz; on dakikadan eski kayıt ise söz sahibi değildir.
      if (old != null && now.difference(old.$2).inMinutes < 10 && _progress(old.$1) > _progress(e)) continue;
      changed |= old != null && (old.$1.homeScore != e.homeScore || old.$1.awayScore != e.awayScore || old.$1.statusDetail != e.statusDetail);
      _latest[e.id] = (e, now);
    }
    if (changed) latestChanged.value++;
  }

  /// Yalnızca şu an oynanan maçların liglerini tazeler; ekranlar kendiliğinden güncellenir.
  static Future<void> refreshLive() async {
    final now = DateTime.now();
    if (now.difference(_liveAt).inSeconds < 8) return;
    _liveAt = now;
    final leagues = <String>{};
    for (final (e, _) in _latest.values) {
      final d = e.date;
      final due = d != null && now.isAfter(d) && now.difference(d).inHours < 4;
      if (!e.off && !e.completed && (e.live || due)) leagues.add(e.league);
    }
    await Future.wait([
      for (final l in leagues)
        if (l == extraLeague)
          extraMatches(now.subtract(const Duration(hours: 8)), now.add(const Duration(hours: 1))).then<void>((_) {}, onError: (_) {})
        else if (_sportOf[l] != null)
          _json('https://site.api.espn.com/apis/site/v2/sports/${_sportOf[l]}/$l/scoreboard').then<void>((j) {
            _parseScoreboard(j, league: l);
          }, onError: (_) {}),
    ]);
  }

  /// Kaynaklarda bulunmayan, yönetimden girilen maçlar (ör. Süper Kupa).
  static const extraLeague = 'bb';

  static Future<List<EspnEvent>> extraMatches(DateTime from, DateTime to) async {
    final rows = await Supabase.instance.client.from('extra_matches').select().gte('starts_at', from.toUtc().toIso8601String()).lte('starts_at', to.toUtc().toIso8601String()).order('starts_at', ascending: true);
    final logos = rows.isEmpty ? const <String, String>{} : await turkishLogos();
    final out = [for (final r in rows) extraEvent(r, logos)];
    remember(out);
    return out;
  }

  static EspnEvent extraEvent(Map<String, dynamic> r, [Map<String, String> logos = const {}]) {
    final phase = '${r['phase']}', home = '${r['home']}', away = '${r['away']}';
    final since = DateTime.tryParse('${r['phase_at']}');
    final part = switch (phase) { 'h1' => (0, 45), 'h2' => (45, 90), 'et' => (90, 120), _ => null };
    var clock = '';
    if (part != null && since != null) {
      final at = part.$1 + DateTime.now().difference(since).inMinutes.clamp(0, 60) + 1;
      clock = at > part.$2 ? "${part.$2}'+${at - part.$2}'" : "$at'";
    }
    return EspnEvent(
      id: '$extraLeague-${r['id']}', name: '$home – $away', shortName: '', home: home, away: away,
      homeLogo: logos[_plain(home)] ?? '', awayLogo: logos[_plain(away)] ?? '',
      homeScore: '${r['home_score'] ?? 0}', awayScore: '${r['away_score'] ?? 0}',
      status: switch (phase) { 'pre' => 'Scheduled', 'ht' => 'Halftime', 'post' => 'Full Time', 'off' => 'Postponed', _ => 'In Progress' },
      statusDetail: switch (phase) { 'ht' => 'HT', 'pen' => "120'", 'post' => 'FT', _ => clock },
      live: const {'h1', 'ht', 'h2', 'et', 'pen'}.contains(phase), completed: phase == 'post',
      date: DateTime.tryParse('${r['starts_at']}')?.toUtc(), league: extraLeague,
      competition: '${r['competition']}', region: 'Türkiye', round: '${r['round'] ?? ''}', venue: '${r['venue'] ?? ''}', //
    );
  }

  static EspnEvent? known(String id) => _latest[id]?.$1;

  static String _plain(String v) {
    const from = 'çğıöşüâîû', to = 'cgiosuaiu';
    var x = v.replaceAll('İ', 'i').toLowerCase();
    for (var i = 0; i < from.length; i++) {
      x = x.replaceAll(from[i], to[i]);
    }
    return x.replaceAll(RegExp('[^a-z0-9]'), '');
  }

  static Map<String, String>? _logos;
  static Future<Map<String, String>> turkishLogos() async {
    if (_logos != null) return _logos!;
    try {
      final j = await _json('https://site.api.espn.com/apis/site/v2/sports/soccer/tur.1/teams');
      final teams = (j['sports'] as List?)?.firstOrNull?['leagues']?[0]?['teams'] as List? ?? const [];
      final out = <String, String>{
        for (final t in teams)
          for (final k in ['displayName', 'shortDisplayName', 'name'])
            if (t is Map && t['team']?[k] != null && t['team']?['logos']?[0]?['href'] != null) _plain('${t['team'][k]}'): '${t['team']['logos'][0]['href']}',
      };
      if (out.isNotEmpty) _logos = out;
      return out;
    } catch (_) {
      return const {};
    }
  }

  static bool turkish(EspnEvent e) => const {'tur.1', 'tur.cup', extraLeague}.contains(e.league);

  /// Bizim takımların sıradaki maçları (lig, kupa, Süper Kupa).
  static Future<List<EspnEvent>> nextTurkish(DateTime from) async {
    final to = from.add(const Duration(days: 30));
    final all = await Future.wait([
      scoreboardRange('soccer', 'tur.1', from: from, to: to, competitionLabel: 'Süper Lig'),
      extraMatches(from, to).catchError((_) => const <EspnEvent>[]),
      turkishCup().catchError((_) => const <EspnEvent>[]),
    ]);
    final rows = [for (final e in all.expand((x) => x)) if (!e.completed && !e.off && e.date != null && !_turkeyDateOnly(e.date!.toUtc()).isBefore(from)) e];
    return rows..sort((a, b) => a.date!.compareTo(b.date!));
  }

  /// Türkiye Kupası programı ikinci kaynaktan gelir.
  static Future<List<EspnEvent>> turkishCup([DateTime? day]) async {
    final d = day == null ? '' : '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
    final j = await _json('https://www.thesportsdb.com/api/v1/json/123/${day == null ? 'eventsnextleague.php?id=4960' : 'eventsday.php?d=$d&l=4960'}');
    return _sportsDbRows((j['events'] as List?) ?? const [], league: 'tur.cup', competitionLabel: 'Türkiye Kupası', day: d);
  }

  static EspnEvent latest(EspnEvent e) {
    final x = _latest[e.id];
    if (x == null || DateTime.now().difference(x.$2).inMinutes >= 10 || _progress(x.$1) < _progress(e)) return e;
    return e.withScore(x.$1);
  }

  static DateTime? scoreCacheTime(String sport,String league)=>_scoreCacheAt['$sport|$league'];

  static const footballCompetitions = <SportsCompetition>[
    SportsCompetition('tur.1','Süper Lig','Türkiye',priority: 0),
    SportsCompetition('tur.cup','Türkiye Kupası','Türkiye',priority: 0),
    SportsCompetition('uefa.champions_qual','Şampiyonlar Ligi elemeleri','Avrupa',priority: 1),
    SportsCompetition('uefa.europa_qual','Avrupa Ligi elemeleri','Avrupa',priority: 1),
    SportsCompetition('uefa.europa.conf_qual','Konferans Ligi elemeleri','Avrupa',priority: 1),
    SportsCompetition('uefa.champions','Şampiyonlar Ligi','Avrupa',priority: 2),
    SportsCompetition('uefa.europa','Avrupa Ligi','Avrupa',priority: 2),
    SportsCompetition('uefa.europa.conf','Konferans Ligi','Avrupa',priority: 2),
    SportsCompetition('eng.1','İngiltere Premier Lig','İngiltere'),
    SportsCompetition('esp.1','İspanya LaLiga','İspanya'),
    SportsCompetition('ita.1','İtalya Serie A','İtalya'),
    SportsCompetition('ger.1','Almanya Bundesliga','Almanya'),
    SportsCompetition('fra.1','Fransa Ligue 1','Fransa'),
    SportsCompetition('ned.1','Hollanda Ligi','Hollanda'),
    SportsCompetition('por.1','Portekiz Ligi','Portekiz'),
    SportsCompetition('uefa.super_cup','UEFA Süper Kupa','Avrupa',priority: 2),
    SportsCompetition('eng.fa','İngiltere FA Cup','İngiltere',priority: 6),
    SportsCompetition('eng.league_cup','İngiltere Lig Kupası','İngiltere',priority: 6),
    SportsCompetition('esp.copa_del_rey','İspanya Kral Kupası','İspanya',priority: 6),
    SportsCompetition('esp.super_cup','İspanya Süper Kupa','İspanya',priority: 6),
    SportsCompetition('ita.coppa_italia','İtalya Kupası','İtalya',priority: 6),
    SportsCompetition('ita.super_cup','İtalya Süper Kupa','İtalya',priority: 6),
    SportsCompetition('ger.dfb_pokal','Almanya Kupası','Almanya',priority: 6),
    SportsCompetition('fra.coupe_de_france','Fransa Kupası','Fransa',priority: 6),
    SportsCompetition('club.friendly','Hazırlık maçları','Dünya',priority: 8),
    SportsCompetition('fifa.friendly','Milli hazırlık maçları','Dünya',priority: 8),
    SportsCompetition('fifa.worldq.uefa','Dünya Kupası elemeleri','Milli',priority: 3),
    SportsCompetition('uefa.nations','UEFA Uluslar Ligi','Milli',priority: 3),
  ];

  /// Denemelerde sahte yanıt vermek için değiştirilir.
  static Future<http.Response> Function(Uri) fetch = http.get;

  static Future<Map<String, dynamic>> _json(String url) async {
    final r = await fetch(Uri.parse(url))
        .timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) {
      throw Exception('API ${r.statusCode}: $url');
    }
    return jsonDecode(utf8.decode(r.bodyBytes), reviver: (k, v) => k == 'displayName' || k == 'shortDisplayName' ? countryNames[v] ?? v : v) as Map<String, dynamic>;
  }

  /// ESPN canlı skorlar. [sport]/[league] örnekleri:
  /// soccer/tur.1, basketball/nba, baseball/mlb, football/nfl,
  /// hockey/nhl. Tarih seçiliyse o gün istenir.
  static Future<List<EspnEvent>> scoreboard(
      String sport, String league, {DateTime? date, String competitionLabel='', String region=''}) async {
    _sportOf[league]=sport;
    final day=date==null?'':_yyyymmdd(date);
    final key='$sport|$league|$day';
    try {
      final suffix=day.isEmpty?'':'?dates=$day&limit=100';
      final j=await _json('https://site.api.espn.com/apis/site/v2/sports/$sport/$league/scoreboard$suffix');
      final parsed=_parseScoreboard(j,league:league,competitionLabel:competitionLabel,region:region);
      // Bazı ESPN liglerinde bugünün dates filtresi boş dönerken default scoreboard
      // mevcut etkinlikleri döndürebiliyor. Yalnızca bugün için güvenli fallback.
      if(parsed.isEmpty && date!=null && _sameDay(_turkeyDateOnly(date),_turkeyDateOnly(DateTime.now().toUtc()))){
        try{
          final fallback=await _json('https://site.api.espn.com/apis/site/v2/sports/$sport/$league/scoreboard?limit=100');
          final rows=_parseScoreboard(fallback,league:league,competitionLabel:competitionLabel,region:region)
              .where((e){final d=e.date;if(d==null)return false;return _sameDay(_turkeyDateOnly(d.toUtc()),_turkeyDateOnly(date));}).toList();
          if(rows.isNotEmpty){_scoreCache[key]=rows;_scoreCacheAt[key]=DateTime.now();return rows;}
        }catch(_){}
      }
      if(parsed.isEmpty && date!=null && _sportsDbLeagueIds.containsKey(league)){
        final alt=await sportsDbUpcoming(league);
        final wanted=_turkeyDateOnly(date);
        final same=alt.where((e){final d=e.date;return d!=null&&_sameDay(_turkeyDateOnly(d),wanted);}).toList();
        if(same.isNotEmpty){_scoreCache[key]=same;_scoreCacheAt[key]=DateTime.now();return same;}
      }
      _scoreCache[key]=parsed;
      _scoreCacheAt[key]=DateTime.now();
      return parsed;
    } catch (_) {
      final cached=_scoreCache[key];
      if(cached!=null)return cached;
      rethrow;
    }
  }

  /// Seçilen günde maç yoksa boş sekme bırakmamak için yakın takvimi getirir.
  /// Bu liste ana gün filtresinin yerine geçmez; UI'da "Yaklaşan" olarak gösterilir.
  static Future<List<EspnEvent>> scoreboardRange(
      String sport,String league,{required DateTime from,required DateTime to,String competitionLabel=''}) async {
    try{
      // Kaynak tarih aralığı kabul etmiyor. Ligin takviminden maç olan ilk günler tek tek sorulur.
      final head=await _json('https://site.api.espn.com/apis/site/v2/sports/$sport/$league/scoreboard');
      final first=_turkeyDateOnly(from),last=_turkeyDateOnly(to);
      final days=[
        for(final v in ((head['leagues'] as List?)?.firstOrNull?['calendar'] as List?)??const[])
          if(DateTime.tryParse('$v') case final DateTime d) DateTime(d.year,d.month,d.day),
      ].where((d)=>!d.isBefore(first)&&!d.isAfter(last)).toSet().toList()..sort();
      final parts=await Future.wait([for(final d in days.take(3)) scoreboard(sport,league,date:d,competitionLabel:competitionLabel).catchError((_)=>const <EspnEvent>[])]);
      final seen=<String>{};
      var rows=[for(final e in [..._parseScoreboard(head,league:league,competitionLabel:competitionLabel),...parts.expand((x)=>x)]) if(seen.add(e.id)) e];
      if(rows.isEmpty&&_sportsDbLeagueIds.containsKey(league)){rows=await sportsDbUpcoming(league);}
      rows=rows.where((e){final d=e.date;if(d==null)return false;final day=_turkeyDateOnly(d);return !day.isBefore(_turkeyDateOnly(from))&&!day.isAfter(_turkeyDateOnly(to));}).toList();
      rows.sort((a,b)=>(a.date??DateTime(2100)).compareTo(b.date??DateTime(2100)));
      return rows;
    }catch(_){
      if(_sportsDbLeagueIds.containsKey(league)){try{return await sportsDbUpcoming(league);}catch(_){} }
      return const <EspnEvent>[];
    }
  }

  static List<EspnEvent> _parseScoreboard(Map<String,dynamic> j,{required String league,String competitionLabel='',String region=''}) {
    final events=(j['events'] as List?)??const[];
    final rows = events.whereType<Map>().map((raw){
      final e=Map<String,dynamic>.from(raw);
      final compRaw=(e['competitions'] as List?)?.firstOrNull;
      final comp=compRaw is Map?Map<String,dynamic>.from(compRaw):<String,dynamic>{};
      final competitors=((comp['competitors'] as List?)??const[]).whereType<Map>().map((x)=>Map<String,dynamic>.from(x)).toList();
      Map<String,dynamic> side(String value){
        for(final c in competitors){if((c['homeAway']??'').toString()==value)return c;}
        if(competitors.isEmpty)return <String,dynamic>{};
        return competitors[value=='home'?0:(competitors.length>1?1:0)];
      }
      String teamName(Map<String,dynamic> c)=>(c['team']?['displayName']??c['team']?['shortDisplayName']??'').toString();
      String logo(Map<String,dynamic> c)=>(c['team']?['logo']??'').toString();
      final home=side('home'),away=side('away');
      final status=(e['status'] is Map)?Map<String,dynamic>.from(e['status'] as Map):<String,dynamic>{};
      final type=(status['type'] is Map)?Map<String,dynamic>.from(status['type'] as Map):<String,dynamic>{};
      final venue=(comp['venue'] is Map)?Map<String,dynamic>.from(comp['venue'] as Map):<String,dynamic>{};
      return EspnEvent(
        id:(e['id']??'').toString(),
        name:(e['name']??'').toString(),
        shortName:(e['shortName']??'').toString(),
        home:teamName(home),away:teamName(away),homeLogo:logo(home),awayLogo:logo(away),
        homeScore:(home['score']??'').toString(),awayScore:(away['score']??'').toString(),
        status:(type['description']??'').toString(),
        statusDetail:(type['shortDetail']??type['detail']??status['displayClock']??'').toString(),
        live:type['state']=='in',completed:type['state']=='post'||type['completed']==true,
        date:DateTime.tryParse((e['date']??'').toString()),league:league,
        competition:competitionLabel,region:region,round:_roundLabel(comp,e),
        venue:(venue['fullName']??venue['address']?['city']??'').toString(),
      );
    }).toList();
    remember(rows);
    return rows;
  }

  /// Türkiye saatine göre belirli bir günün gerçek futbol programı. Avrupa
  /// eleme/play-off maçları dahil birden fazla ESPN yarışmasını birleştirir.
  static Future<List<EspnEvent>> footballForDate(DateTime turkeyDay) async {
    final requests=footballCompetitions.map((c) async {
      try {
        return await scoreboard('soccer', c.slug, date: turkeyDay, competitionLabel:c.label, region:c.region);
      } catch (_) {
        return <EspnEvent>[];
      }
    });
    final groups=await Future.wait([
      extraMatches(turkeyDay.subtract(const Duration(days:1)),turkeyDay.add(const Duration(days:2))).catchError((_)=>const <EspnEvent>[]),
      ...requests,
    ]);
    // Kupa ana kaynakta yoksa ikinci kaynağa bakılır.
    if(!groups.any((g)=>g.any((e)=>e.league=='tur.cup')))groups.add(await turkishCup(turkeyDay).catchError((_)=>const <EspnEvent>[]));
    final wanted=_turkeyDateOnly(turkeyDay);
    final seen=<String>{};
    final out=<EspnEvent>[];
    for(final group in groups){
      for(final e in group){
        final d=e.date;
        if(d==null)continue;
        final tr=_turkeyDateOnly(d.toUtc());
        if(!_sameDay(tr,wanted))continue;
        final k=e.id.isNotEmpty?e.id:'${e.league}|${e.home}|${e.away}|${e.date?.toUtc().toIso8601String()}';
        if(seen.add(k))out.add(e);
      }
    }
    int priority(EspnEvent e)=>e.league==extraLeague?0:footballCompetitions.where((c)=>c.slug==e.league).map((c)=>c.priority).firstOrNull??9;
    out.sort((a,b){
      if(a.live!=b.live)return a.live?-1:1;
      if(a.completed!=b.completed)return a.completed?1:-1;
      final p=priority(a).compareTo(priority(b)); if(p!=0)return p;
      return (a.date??DateTime(2100)).compareTo(b.date??DateTime(2100));
    });
    return out;
  }

  static String _yyyymmdd(DateTime d){
    final x=_turkeyDateOnly(d);
    return '${x.year.toString().padLeft(4,'0')}${x.month.toString().padLeft(2,'0')}${x.day.toString().padLeft(2,'0')}';
  }
  static DateTime _turkeyDateOnly(DateTime d){
    final x=d.isUtc?d.add(const Duration(hours:3)):d;
    return DateTime(x.year,x.month,x.day);
  }
  static bool _sameDay(DateTime a,DateTime b)=>a.year==b.year&&a.month==b.month&&a.day==b.day;
  static String _roundLabel(Map<String,dynamic> comp,Map<String,dynamic> event){
    final notes=(comp['notes'] as List?)??const[];
    for(final n in notes){if(n is Map && (n['headline']??'').toString().trim().isNotEmpty)return (n['headline']??'').toString().trim();}
    final type=comp['type'];
    if(type is Map && (type['text']??'').toString().trim().isNotEmpty)return (type['text']??'').toString().trim();
    final season=event['season'];
    if(season is Map){
      final st=season['type'];
      if(st is Map){
        for(final key in const ['name','description','abbreviation']){final v=(st[key]??'').toString().trim();if(v.isNotEmpty)return v;}
      }
    }
    return '';
  }

  /// Maç özeti/istatistik/kadro/olay verisi. UI gerektiğinde lazy-load eder.
  static Future<Map<String,dynamic>> eventSummary(String sport,String league,String eventId) =>
      _json('https://site.api.espn.com/apis/site/v2/sports/$sport/$league/summary?event=$eventId');

  /// Bir ligin takımları: ad, logo, renk.
  static Future<List<Map<String, dynamic>>> leagueTeams(String sport, String league) async {
    final j = await _json('https://site.api.espn.com/apis/site/v2/sports/$sport/$league/teams?limit=60');
    final rows = (j['sports'] as List?)?.firstOrNull?['leagues']?[0]?['teams'] as List? ?? const [];
    return [for (final r in rows) if (r is Map && r['team'] is Map) Map<String, dynamic>.from(r['team'] as Map)];
  }

  /// Takımın geçen ve gelecek maçları, tarih sırasıyla.
  static Future<List<EspnEvent>> teamSchedule(String sport, String league, String id) async {
    _sportOf[league] = sport;
    final base = 'https://site.api.espn.com/apis/site/v2/sports/$sport/$league/teams/$id/schedule';
    final parts = await Future.wait([_json(base), if (sport == 'soccer') _json('$base?fixture=true').catchError((_) => const <String, dynamic>{})]);
    final seen = <String>{}, out = <EspnEvent>[];
    for (final p in parts) {
      for (final raw in (p['events'] as List?) ?? const []) {
        final e = Map<String, dynamic>.from(raw as Map), comp = Map<String, dynamic>.from(((e['competitions'] as List?)?.firstOrNull as Map?) ?? const {});
        // Program sayfası skoru ve logoyu iç içe verir; canlı skor biçimine çevrilir.
        comp['competitors'] = [
          for (final c in (comp['competitors'] as List?) ?? const [])
            {...c as Map, 'score': c['score'] is Map ? c['score']['displayValue'] : c['score'], 'team': {...(c['team'] as Map? ?? const {}), 'logo': (c['team']?['logos'] as List?)?.firstOrNull?['href'] ?? ''}},
        ];
        final slug = '${e['league']?['slug'] ?? league}';
        final row = _parseScoreboard({'events': [{...e, 'status': comp['status'], 'competitions': [comp]}]}, league: slug, competitionLabel: footballCompetitions.where((c) => c.slug == slug).firstOrNull?.label ?? '').first;
        if (row.date != null && seen.add(row.id)) out.add(row);
      }
    }
    return out..sort((a, b) => a.date!.compareTo(b.date!));
  }

  /// Futbol puan durumu. ESPN'in /apis/v2/ yolu tablo/form bilgisini döndürür.
  static Future<Map<String,dynamic>> soccerStandings(String league) =>
      _json('https://site.api.espn.com/apis/v2/sports/soccer/$league/standings');

  /// ESPN spor haberleri (ücretsiz, key gerektirmez).
  static Future<List<EspnArticle>> news(
      {String sport = 'soccer', String league = 'tur.1'}) async {
    final j = await _json(
        'https://site.api.espn.com/apis/site/v2/sports/$sport/$league/news');
    final arts = (j['articles'] as List?) ?? [];
    return arts
        .map((a) => EspnArticle(
              headline: (a['headline'] ?? '').toString(),
              description: (a['description'] ?? '').toString(),
              imageUrl: ((a['images'] as List?)?.firstOrNull?['url'] ?? '')
                  .toString(),
              link: (a['links']?['web']?['href'] ?? '').toString(),
              published:
                  DateTime.tryParse((a['published'] ?? '').toString()),
            ))
        .toList();
  }

  /// ESPN boş dönerse Kuzey Amerika liglerinde ikinci ücretsiz kaynak.
  /// TheSportsDB yalnızca fallback; ESPN bulunduğunda ana kaynak değişmez.
  static Future<List<EspnEvent>> sportsDbUpcoming(String league) async {
    final id=_sportsDbLeagueIds[league];if(id==null)return const[];
    final rows=await upcomingByLeague(id);final out=<EspnEvent>[];
    for(final r in rows){
      final timestamp=(r['strTimestamp']??'').toString();
      DateTime? date=DateTime.tryParse(timestamp);
      date??=DateTime.tryParse('${r['dateEvent']??''}T${r['strTime']??'00:00:00'}Z');
      final status=(r['strStatus']??'').toString();
      final homeScore=(r['intHomeScore']??'').toString(),awayScore=(r['intAwayScore']??'').toString();
      final done=status.toLowerCase()=='ft'||status.toLowerCase().contains('final');
      out.add(EspnEvent(
        id:'tsdb-${r['idEvent']??''}',name:(r['strEvent']??'').toString(),shortName:(r['strEventAlternate']??'').toString(),
        home:(r['strHomeTeam']??'').toString(),away:(r['strAwayTeam']??'').toString(),homeLogo:(r['strHomeTeamBadge']??'').toString(),awayLogo:(r['strAwayTeamBadge']??'').toString(),
        homeScore:homeScore,awayScore:awayScore,status:status.isEmpty?'Scheduled':status,statusDetail:(r['strTimeLocal']??r['strTime']??'').toString(),live:false,completed:done,date:date,
        league:league,competition:league.toUpperCase(),region:'ABD/Kanada',round:(r['intRound']??'').toString(),venue:(r['strVenue']??'').toString(),
      ));
    }
    return out;
  }


  /// TheSportsDB ücretsiz V1 günlük programı. Voleybol/tenis gibi ESPN'in
  /// bu projede güvenilir site scoreboard'u olmayan dalları tamamlar.
  static Future<List<EspnEvent>> sportsDbDay(String sportName, DateTime date,{String competitionLabel=''}) async {
    final day='${date.year.toString().padLeft(4,'0')}-${date.month.toString().padLeft(2,'0')}-${date.day.toString().padLeft(2,'0')}';
    final j=await _json('https://www.thesportsdb.com/api/v1/json/123/eventsday.php?d=$day&s=${Uri.encodeQueryComponent(sportName)}');
    return _sportsDbRows((j['events'] as List?)??const[],league:'tsdb-${sportName.toLowerCase()}',competitionLabel:competitionLabel,day:day);
  }

  static List<EspnEvent> _sportsDbRows(List<dynamic> events,{required String league,required String competitionLabel,String day=''}) {
    final leagueKey=league;
    final out=<EspnEvent>[];
    for(final r in events.whereType<Map>()){
      final timestamp=(r['strTimestamp']??'').toString();
      DateTime? dt=DateTime.tryParse(timestamp);
      dt??=DateTime.tryParse('${r['dateEvent']??day}T${(r['strTime']??'00:00:00').toString().replaceAll('Z','')}Z');
      final raw=(r['strStatus']??'').toString(); final low=raw.toLowerCase();
      final done=low=='ft'||low.contains('final')||low.contains('finished')||low.contains('after');
      final live=low.contains('live')||low.contains('progress')||low.contains('set ')||low.contains('quarter');
      final label=leagueKey=='tur.cup'?competitionLabel:(r['strLeague']??competitionLabel).toString();
      out.add(EspnEvent(
        id:'tsdb-${r['idEvent']??''}',name:(r['strEvent']??'').toString(),shortName:(r['strEventAlternate']??'').toString(),
        home:(r['strHomeTeam']??'').toString(),away:(r['strAwayTeam']??'').toString(),
        homeLogo:(r['strHomeTeamBadge']??'').toString(),awayLogo:(r['strAwayTeamBadge']??'').toString(),
        homeScore:(r['intHomeScore']??'').toString(),awayScore:(r['intAwayScore']??'').toString(),
        status:raw.isEmpty?'Scheduled':raw,statusDetail:(r['strProgress']??r['strTimeLocal']??r['strTime']??'').toString(),
        live:live,completed:done,date:dt,league:leagueKey,
        competition:label.isEmpty?competitionLabel:label,region:(r['strCountry']??'').toString(),
        round:(r['intRound']??'').toString(),venue:(r['strVenue']??'').toString(),
      ));
    }
    out.sort((a,b)=>(a.date??DateTime(2100)).compareTo(b.date??DateTime(2100)));
    return out;
  }

  /// TheSportsDB: bir ligin sıradaki maçları (ücretsiz demo key: 123).
  static Future<List<Map<String, dynamic>>> upcomingByLeague(
      String leagueId) async {
    final j = await _json(
        'https://www.thesportsdb.com/api/v1/json/123/eventsnextleague.php?id=$leagueId');
    return List<Map<String, dynamic>>.from((j['events'] as List?) ?? []);
  }

  /// Jolpica (Ergast devamı) F1 takvimi — ücretsiz.
  static Future<List<Map<String, dynamic>>> f1Calendar() async {
    final j = await _json('https://api.jolpi.ca/ergast/f1/current.json');
    return List<Map<String, dynamic>>.from(
        j['MRData']?['RaceTable']?['Races'] as List? ?? []);
  }

  /// Open-Meteo hava durumu — ücretsiz, key yok.
  static Future<double?> currentTemperature(double lat, double lon) async {
    final j = await _json(
        'https://api.open-meteo.com/v1/forecast?latitude=$lat&longitude=$lon&current=temperature_2m');
    final t = j['current']?['temperature_2m'];
    return t is num ? t.toDouble() : null;
  }
}

class SportsCompetition {
  const SportsCompetition(this.slug,this.label,this.region,{this.priority=5});
  final String slug,label,region;
  final int priority;
}

class EspnEvent {
  const EspnEvent({
    required this.id,
    required this.name,
    required this.shortName,
    required this.home,
    required this.away,
    required this.homeScore,
    required this.awayScore,
    required this.status,
    required this.live,
    this.homeLogo='',
    this.awayLogo='',
    this.statusDetail='',
    this.completed=false,
    this.date,
    this.league='',
    this.competition='',
    this.region='',
    this.round='',
    this.venue='',
  });

  final String id, name, shortName, home, away, homeScore, awayScore, status;
  final String homeLogo,awayLogo,statusDetail;
  final String league,competition,region,round,venue;
  final bool live,completed;
  final DateTime? date;

  /// İptal ya da ertelenmiş maçın skoru olmaz.
  bool get off => RegExp('postpon|cancel').hasMatch('$status $statusDetail'.toLowerCase());
  bool get started => (live || completed) && !off;

  EspnEvent withScore(EspnEvent n) => EspnEvent(
        id: id, name: name, shortName: shortName, home: home, away: away, homeLogo: homeLogo, awayLogo: awayLogo, date: date, league: league, competition: competition, region: region, round: round, venue: venue,
        homeScore: n.homeScore, awayScore: n.awayScore, status: n.status, statusDetail: n.statusDetail, live: n.live, completed: n.completed, //
      );
}

class EspnArticle {
  const EspnArticle({
    required this.headline,
    required this.description,
    required this.imageUrl,
    required this.link,
    this.published,
  });

  final String headline, description, imageUrl, link;
  final DateTime? published;
}
