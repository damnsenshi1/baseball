import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/content.dart';
import '../services/mlb_api.dart';

final leaguesProvider = Provider<List<LeagueInfo>>(
  (ref) => const [
    LeagueInfo(
      'mlb',
      'Major League Baseball',
      'MLB',
      'ABD',
      '🇺🇸',
      30,
      'Canlı maç, fikstür ve standings gerçek MLB verisinden gelir.',
    ),
    LeagueInfo(
      'npb',
      'Nippon Professional Baseball',
      'NPB',
      'Japonya',
      '🇯🇵',
      12,
      'Japonya’nın en üst seviye profesyonel ligi.',
    ),
    LeagueInfo(
      'kbo',
      'KBO League',
      'KBO',
      'Güney Kore',
      '🇰🇷',
      10,
      'Güney Kore profesyonel baseball ligi.',
    ),
    LeagueInfo(
      'lmb',
      'Liga Mexicana de Beisbol',
      'LMB',
      'Meksika',
      '🇲🇽',
      20,
      'Meksika’nın profesyonel baseball ligi.',
    ),
  ],
);
final newsProvider = StateNotifierProvider<NewsNotifier, List<NewsArticle>>(
  (ref) => NewsNotifier(),
);

class NewsNotifier extends StateNotifier<List<NewsArticle>> {
  NewsNotifier() : super([]) {
    refresh();
  }
  String? error;
  Future<void> refresh() async {
    try {
      state = await MlbApi.news();
      error = null;
    } catch (e) {
      error = e.toString();
      state = [];
    }
  }
}

final standingsProvider = FutureProvider<List<StandingRow>>(
  (ref) => MlbApi.standings(),
);
