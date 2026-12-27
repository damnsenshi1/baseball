import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/matches_provider.dart';
import '../providers/app_settings_provider.dart';

class MatchDetailScreen extends ConsumerWidget {
  final String matchId;
  const MatchDetailScreen({super.key, required this.matchId});
  @override
  Widget build(BuildContext c, WidgetRef r) {
    final m = r.watch(matchesProvider).firstWhere((e) => e.id == matchId);
    final spoiler = r.watch(appSettingsProvider).spoilerMode;
    return Scaffold(
      appBar: AppBar(title: Text(m.league)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                children: [
                  Text(
                    m.status == 'live' ? m.inningLabel : m.status.toUpperCase(),
                    style: TextStyle(
                      color: m.status == 'live' ? Colors.red : null,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(child: _team(m.awayTeam, m.awayTeamLogo)),
                      Text(
                        spoiler && m.status != 'upcoming'
                            ? 'Skor gizli'
                            : '${m.awayScore}  –  ${m.homeScore}',
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Expanded(child: _team(m.homeTeam, m.homeTeamLogo)),
                    ],
                  ),
                  if (m.status == 'live' && !spoiler) ...[
                    const SizedBox(height: 20),
                    Text(
                      '${m.outs} OUT • Bases: ${m.bases.where((e) => e).length} dolu',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'MAÇ MERKEZİ',
                    style: TextStyle(fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 14),
                  if (spoiler && m.status != 'upcoming')
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text('Spoiler modu açık. Skor ve sonucu ele verebilecek canlı ayrıntılar gizlendi.'),
                    )
                  else ...[
                  _row('Pitcher', m.pitcher.isEmpty ? '—' : m.pitcher),
                  _row('Batter', m.batter.isEmpty ? '—' : m.batter),
                  _row(
                    'Inning',
                    m.inningLabel.isEmpty ? 'Başlamadı' : m.inningLabel,
                  ),
                  _row('Out', '${m.outs}'),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _team(String n, String l) => Column(
    children: [
      CircleAvatar(
        radius: 28,
        child: Text(l, style: const TextStyle(fontWeight: FontWeight.w900)),
      ),
      const SizedBox(height: 8),
      Text(
        n,
        textAlign: TextAlign.center,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ],
  );
  Widget _row(String a, String b) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Text(a, style: const TextStyle(color: Colors.grey)),
        const Spacer(),
        Text(b, style: const TextStyle(fontWeight: FontWeight.w700)),
      ],
    ),
  );
}
