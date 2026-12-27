import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../models/match.dart';
import '../providers/app_settings_provider.dart';

class MatchCard extends ConsumerWidget {
  final Match match;
  const MatchCard({super.key, required this.match});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = match.status == 'live';
    // Spoiler modu: skorlar gizlenir (Modül 27).
    final spoiler = ref.watch(appSettingsProvider).spoilerMode;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => context.push('/match/${match.id}'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  Text(
                    match.league,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                  const Spacer(),
                  if (live)
                    _pill('● CANLI', Colors.red)
                  else
                    Text(
                      match.status == 'finished'
                          ? (spoiler ? 'SONUÇ GİZLİ' : 'BİTTİ')
                          : DateFormat('HH:mm').format(match.dateTime),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              _team(
                match.awayTeam,
                match.awayTeamLogo,
                match.awayScore,
                match.status != 'upcoming',
                spoiler,
              ),
              const SizedBox(height: 10),
              _team(
                match.homeTeam,
                match.homeTeamLogo,
                match.homeScore,
                match.status != 'upcoming',
                spoiler,
              ),
              if (live) ...[
                const Divider(height: 24),
                if (spoiler)
                  const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.visibility_off_outlined, size: 17),
                      SizedBox(width: 7),
                      Text('Canlı ayrıntılar spoiler modu nedeniyle gizli', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    ],
                  )
                else
                  Row(
                    children: [
                      Text(
                        match.inningLabel,
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        '${match.outs} OUT',
                        style: const TextStyle(fontSize: 12),
                      ),
                      const Spacer(),
                      ...List.generate(
                        3,
                        (i) => Container(
                          width: 10,
                          height: 10,
                          margin: const EdgeInsets.only(left: 5),
                          transform: Matrix4.rotationZ(.785),
                          decoration: BoxDecoration(
                            color: match.bases[i]
                                ? Colors.amber
                                : Colors.grey.shade300,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _team(String n, String l, int s, bool show, bool spoiler) => Row(
    children: [
      Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.grey.withValues(alpha: .12),
        ),
        child: Text(
          l,
          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 11),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Text(n, style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
      if (show)
        spoiler
            ? const Icon(Icons.visibility_off_rounded, size: 20, color: Colors.grey)
            : Text(
                '$s',
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
              ),
    ],
  );
  Widget _pill(String t, Color c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: c.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      t,
      style: TextStyle(color: c, fontWeight: FontWeight.w900, fontSize: 10),
    ),
  );
}
