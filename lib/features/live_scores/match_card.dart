import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/bb.dart';
import '../../providers/app_settings_provider.dart';
import '../../services/free_sports_api.dart';
import 'live_scores_screen.dart';
import 'match_data.dart';

Map<String, dynamic> matchToJson(EspnEvent e, String sport) => {
      'sport': sport, 'league': e.league, 'id': e.id, 'competition': e.competition, 'home': e.home, 'away': e.away,
      'homeLogo': e.homeLogo, 'awayLogo': e.awayLogo, 'homeScore': e.homeScore, 'awayScore': e.awayScore,
      'status': e.status, 'detail': e.statusDetail, 'live': e.live, 'completed': e.completed, 'date': e.date?.toUtc().toIso8601String(),
    };

EspnEvent matchFromJson(Map<String, dynamic> j) {
  String s(String k) => (j[k] ?? '').toString();
  return EspnEvent(
    id: s('id'), name: '', shortName: '', home: s('home'), away: s('away'), homeLogo: s('homeLogo'), awayLogo: s('awayLogo'),
    homeScore: s('homeScore'), awayScore: s('awayScore'), status: s('status'), statusDetail: s('detail'), live: j['live'] == true, completed: j['completed'] == true,
    date: DateTime.tryParse(s('date')), league: s('league'), competition: s('competition'),
  );
}

/// Gönderideki maç: skor her açılışta tazelenir, ev sahibi solda.
class MatchCard extends ConsumerWidget {
  const MatchCard({super.key, required this.match, this.onRemove});
  final Map<String, dynamic> match;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sport = (match['sport'] ?? 'soccer').toString();
    var e = matchFromJson(match);
    if (!e.completed && (e.date == null || DateTime.now().toUtc().isAfter(e.date!.toUtc()))) {
      e = refreshEvent(ref.watch(matchSummaryProvider((sport: sport, league: e.league, id: e.id))).valueOrNull ?? const {}, e);
    }
    final hidden = ref.watch(appSettingsProvider.select((s) => s.spoilerMode)) && (e.live || e.completed);
    return ScorePill(event: e, hidden: hidden, onTap: onRemove == null ? () => context.push(matchLocation(e, sport), extra: e) : null, onRemove: onRemove);
  }
}

/// Lacivert skor kartı.
class ScorePill extends StatelessWidget {
  const ScorePill({super.key, required this.event, this.hidden = false, this.onTap, this.onRemove, this.compact = false});
  final EspnEvent event;
  final bool hidden, compact;
  final VoidCallback? onTap, onRemove;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(valueListenable: FreeSportsApi.latestChanged, builder: (context, _, __) => _pill(context, FreeSportsApi.latest(event)));
  }

  Widget _pill(BuildContext context, EspnEvent e) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final started = e.started;
    final score = hidden ? '– : –' : started ? '${e.homeScore.isEmpty ? '0' : e.homeScore} – ${e.awayScore.isEmpty ? '0' : e.awayScore}' : clockLabel(e.date);
    final name = TextStyle(fontSize: compact ? 15 : 16, fontWeight: FontWeight.w600, color: Palet.cream, height: 1.15);
    return Semantics(
      button: onTap != null,
      label: '${e.home} ${hidden ? '' : score} ${e.away}, ${matchClock(e, long: true)}',
      excludeSemantics: onRemove == null,
      child: Material(
        color: dark ? Palet.nightCard : Palet.navy,
        borderRadius: BorderRadius.circular(compact ? 28 : 16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: compact ? 13 : 16, vertical: compact ? 10 : 14),
            child: Row(children: [
              if (compact && e.live) Container(width: 10, height: 10, margin: const EdgeInsets.only(right: 4), decoration: const BoxDecoration(color: Palet.live, shape: BoxShape.circle)),
              Expanded(child: Text(e.home, maxLines: compact ? 1 : 2, overflow: TextOverflow.ellipsis, textAlign: compact ? TextAlign.end : TextAlign.start, style: name)),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(score, maxLines: 1, style: display(compact ? 24 : 32, color: Palet.cream, height: 1)),
                  if (!compact) Padding(padding: const EdgeInsets.only(top: 3), child: Text(started || e.off ? matchClock(e) : dayLabel(e.date), style: const TextStyle(fontSize: 13, color: Palet.nightMuted, fontWeight: FontWeight.w600))),
                ]),
              ),
              Expanded(child: Text(e.away, maxLines: compact ? 1 : 2, overflow: TextOverflow.ellipsis, textAlign: compact ? TextAlign.start : TextAlign.end, style: name)),
              if (compact) ...[const SizedBox(width: 8), Text(started || e.off ? matchClock(e) : 'Bugün', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Palet.cream))],
              if (onRemove != null) IconButton(tooltip: 'Maçı kaldır', onPressed: onRemove, icon: const Icon(Icons.close_rounded, color: Palet.cream)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Bugünün maçlarından birini seçme.
Future<Map<String, dynamic>?> pickMatch(BuildContext context) => showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheet).height * .7,
          child: Column(children: [
            Text('Maç ekle', style: Theme.of(sheet).textTheme.titleLarge),
            const SizedBox(height: 8),
            Expanded(
              child: Consumer(
                builder: (_, ref, __) => ref.watch(footballDayProvider(0)).when(
                      loading: () => const Center(child: CircularProgressIndicator()),
                      error: (_, __) => EmptyNote(text: 'Maçlar yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(footballDayProvider(0))),
                      data: (all) => all.isEmpty
                          ? const EmptyNote(text: 'Bugün takip ettiğimiz liglerde maç yok.')
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                              itemCount: all.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 10),
                              itemBuilder: (_, i) => ScorePill(event: all[i], onTap: () => Navigator.pop(sheet, matchToJson(all[i], 'soccer'))),
                            ),
                    ),
              ),
            ),
          ]),
        ),
      ),
    );
