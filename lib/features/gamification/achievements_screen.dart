import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/adaptive/adaptive_scaffold.dart';
import '../../core/design/modern_widgets.dart';
import '../../core/design/tokens.dart';
import 'gamification_providers.dart';
import 'models.dart';

/// Modül 6 — Başarımlar ekranı.
class AchievementsScreen extends ConsumerWidget {
  const AchievementsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gami = ref.watch(gamificationProvider);
    final realCounters = ref.watch(achievementCountersProvider).valueOrNull ?? gami.counters;
    final scheme = Theme.of(context).colorScheme;
    final columns = Breakpoints.gridColumns(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Başarımlar')),
      body: GridView.builder(
        padding: const EdgeInsets.all(AppTokens.s16),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns == 1 ? 2 : columns + 1,
          mainAxisSpacing: AppTokens.s12,
          crossAxisSpacing: AppTokens.s12,
          childAspectRatio: 0.95,
        ),
        itemCount: achievementsCatalog.length,
        itemBuilder: (context, i) {
          final a = achievementsCatalog[i];
          final unlocked = gami.unlockedAchievements.contains(a.id);
          final progress =
              ((realCounters[a.metric] ?? 0) / a.threshold).clamp(0.0, 1.0);
          return ModernCard(
            gradient: unlocked ? AppTokens.primaryGradient(scheme) : null,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  a.icon,
                  size: 36,
                  color: unlocked ? Colors.white : scheme.onSurfaceVariant,
                ),
                const SizedBox(height: AppTokens.s8),
                Text(
                  a.title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: unlocked ? Colors.white : null,
                  ),
                ),
                const SizedBox(height: AppTokens.s4),
                Text(
                  a.description,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: unlocked
                            ? Colors.white70
                            : scheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: AppTokens.s8),
                if (!unlocked)
                  Text('${realCounters[a.metric] ?? 0}/${a.threshold}', style: Theme.of(context).textTheme.labelSmall),
                if (!unlocked) const SizedBox(height: 5),
                if (!unlocked)
                  ClipRRect(
                    borderRadius: AppTokens.brSm,
                    child: LinearProgressIndicator(value: progress),
                  )
                else
                  const Icon(Icons.verified, color: Colors.white, size: 18),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Modül 7 — Günlük görevler ekranı.
class DailyQuestsScreen extends ConsumerWidget {
  const DailyQuestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quests = ref.watch(dailyQuestsProvider);
    final gami = ref.watch(gamificationProvider);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Günlük Görevler')),
      body: ListView(
        padding: const EdgeInsets.all(AppTokens.s16),
        children: [
          ModernCard(
            gradient: AppTokens.primaryGradient(scheme),
            child: Row(
              children: [
                const Icon(Icons.emoji_events, color: Colors.white, size: 32),
                const SizedBox(width: AppTokens.s12),
                Expanded(
                  child: Text(
                    '${gami.completedQuests.length}/${quests.length} görev tamamlandı',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.s16),
          for (final q in quests) _QuestTile(quest: q, gami: gami),
        ],
      ),
    );
  }
}

class _QuestTile extends StatelessWidget {
  const _QuestTile({required this.quest, required this.gami});

  final DailyQuest quest;
  final GamificationState gami;

  @override
  Widget build(BuildContext context) {
    final done = gami.completedQuests.contains(quest.id);
    final progress = (gami.counters[quest.metric] ?? 0).clamp(0, quest.target);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.s12),
      child: ModernCard(
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor:
                  done ? scheme.primary : scheme.surfaceContainerHigh,
              child: Icon(
                done ? Icons.check : quest.icon,
                color: done ? scheme.onPrimary : scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: AppTokens.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(quest.title,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: AppTokens.s4),
                  Text(
                    '+${quest.xpReward} XP · +${quest.bpReward} BP · $progress/${quest.target}',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (done)
              const Icon(Icons.emoji_events, color: Colors.amber),
          ],
        ),
      ),
    );
  }
}
