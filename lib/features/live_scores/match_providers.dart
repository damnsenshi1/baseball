import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/free_sports_api.dart';
import 'match_data.dart';

/// Türkiye saatiyle bugün.
DateTime turkeyToday() {
  final tr = DateTime.now().toUtc().add(const Duration(hours: 3));
  return DateTime(tr.year, tr.month, tr.day);
}

String dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime fromDateKey(String key) {
  final p = key.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

final footballDateProvider =
    FutureProvider.family<List<EspnEvent>, String>((ref, key) {
  return FreeSportsApi.footballForDate(fromDateKey(key));
});

// Compatibility provider used by the Home live pulse strip.
final footballDayProvider =
    FutureProvider.family<List<EspnEvent>, int>((ref, dayOffset) {
  return FreeSportsApi.footballForDate(
    turkeyToday().add(Duration(days: dayOffset)),
  );
});

final sportDateProvider =
    FutureProvider.family<List<EspnEvent>, String>((ref, key) {
  final p = key.split('|');
  final day=fromDateKey(p[2]);
  if(p[0]=='tsdb'){
    return FreeSportsApi.sportsDbDay(p[1],day,competitionLabel:p.length>3?p[3]:'');
  }
  return FreeSportsApi.scoreboard(
    p[0],
    p[1],
    date: day,
    competitionLabel: p.length > 3 ? p[3] : '',
  );
});

final sportWindowProvider =
    FutureProvider.family<List<EspnEvent>, String>((ref, key) {
  final p=key.split('|');
  final from=fromDateKey(p[2]).add(const Duration(days: 1));
  // NBA/NHL yaz arasında uzun süre maçsız kalabildiği için 120 günlük pencere.
  final to=from.add(const Duration(days: 120));
  if(p[0]=='tsdb'){
    // Ücretsiz TSDB günlük uç noktası geniş aralık sorgulamıyor. Yakın 14 günü
    // tarayıp ilk bulunan programı gösteriyoruz; boş sezonda gereksiz istek yok.
    return Future.wait(List.generate(14,(i)=>FreeSportsApi.sportsDbDay(p[1],from.add(Duration(days:i)),competitionLabel:p.length>3?p[3]:'')))
      .then((groups)=>groups.expand((x)=>x).toList());
  }
  return FreeSportsApi.scoreboardRange(
    p[0],p[1],from:from,to:to,competitionLabel:p.length>3?p[3]:'',
  );
});

final f1CalendarProvider = FutureProvider<List<Map<String, dynamic>>>(
  (ref) => FreeSportsApi.f1Calendar(),
);

final nextTurkishProvider = FutureProvider<List<EspnEvent>>((ref) => FreeSportsApi.nextTurkish(turkeyToday()));

typedef MatchKey = ({String sport, String league, String id});

/// Maçın özeti: istatistik, olay, kadro.
final matchSummaryProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, MatchKey>((ref, k) {
  if (k.league == FreeSportsApi.extraLeague) {
    final now = DateTime.now();
    return FreeSportsApi.extraMatches(now.subtract(const Duration(days: 30)), now.add(const Duration(days: 60))).then((_) => const <String, dynamic>{});
  }
  if (k.id.startsWith('tsdb-')) return Future.value(const <String, dynamic>{});
  return FreeSportsApi.eventSummary(k.sport, k.league, k.id).then((data) {
    final e = refreshEvent(data, EspnEvent(id: k.id, name: '', shortName: '', home: '', away: '', homeScore: '', awayScore: '', status: '', live: false, league: k.league));
    if (e.home.isNotEmpty) FreeSportsApi.remember([e]);
    return data;
  });
});

final standingsProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, league) => FreeSportsApi.soccerStandings(league));
