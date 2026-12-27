import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/modern_widgets.dart';
import '../../core/design/tokens.dart';
import '../../providers/user_provider.dart';
import '../profile/data/game_repository.dart';
import 'gamification_providers.dart';
import 'models.dart';

/// Modül 5 + 28 — Spor Kimliği / Taraftar Pasaportu ve paylaşılabilir kart.
class FanPassportScreen extends ConsumerWidget {
  const FanPassportScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(userProfileProvider);
    final stats = ref.watch(gameStatsProvider);
    final gami = ref.watch(gamificationProvider);
    final scheme = Theme.of(context).colorScheme;

    final game = stats.valueOrNull ?? const GameStats();

    return Scaffold(
      appBar: AppBar(title: const Text('Spor Kimliği')),
      body: ListView(
        padding: const EdgeInsets.all(AppTokens.s16),
        children: [
          // Paylaşılabilir taraftar pasaportu kartı
          ModernCard(
            gradient: AppTokens.primaryGradient(scheme),
            padding: const EdgeInsets.all(AppTokens.s20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 28,
                      backgroundColor: Colors.white24,
                      backgroundImage: profile.avatarUrl.isNotEmpty
                          ? NetworkImage(profile.avatarUrl)
                          : null,
                      child: profile.avatarUrl.isEmpty
                          ? const Icon(Icons.person, color: Colors.white)
                          : null,
                    ),
                    const SizedBox(width: AppTokens.s12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            profile.displayName.isEmpty
                                ? 'Taraftar'
                                : profile.displayName,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.bold),
                          ),
                          Text('@${profile.username}',
                              style:
                                  const TextStyle(color: Colors.white70)),
                        ],
                      ),
                    ),
                    Column(
                      children: [
                        Text('Sv ${game.level}',
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold)),
                        const Text('SEVİYE',
                            style: TextStyle(
                                color: Colors.white70, fontSize: 10)),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: AppTokens.s16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _PassportStat(label: 'XP', value: '${game.xp}'),
                    _PassportStat(label: 'BP', value: '${game.bp}'),
                    _PassportStat(
                        label: 'Tahmin',
                        value:
                            '%${profile.accuracy.toStringAsFixed(0)}'),
                    _PassportStat(
                        label: 'Rozet',
                        value: '${gami.unlockedAchievements.length}'),
                  ],
                ),
                const SizedBox(height: AppTokens.s16),
                if (profile.favoriteTeams.isNotEmpty)
                  Wrap(
                    spacing: AppTokens.s8,
                    runSpacing: AppTokens.s8,
                    children: [
                      for (final t in profile.favoriteTeams.take(4))
                        Chip(
                          label: Text(t),
                          backgroundColor: Colors.white24,
                          labelStyle: const TextStyle(
                              color: Colors.white, fontSize: 12),
                          side: BorderSide.none,
                        ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.s12),
          ModernButton(
            label: 'Kartı Paylaş',
            icon: Icons.share,
            variant: ModernButtonVariant.tonal,
            expanded: true,
            onPressed: () async {
              final text =
                  'BASEBALL Taraftar Pasaportum 🏟️\n${profile.displayName} (@${profile.username})\nSeviye ${game.level} · ${game.xp} XP · %${profile.accuracy.toStringAsFixed(0)} tahmin isabeti';
              await Clipboard.setData(ClipboardData(text: text));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Kart panoya kopyalandı')),
                );
              }
            },
          ),
          const SizedBox(height: AppTokens.s24),
          Text('İlgi Alanları',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: AppTokens.s8),
          if (profile.interests.isEmpty)
            Text('Henüz ilgi alanı eklenmedi.',
                style: TextStyle(color: scheme.onSurfaceVariant))
          else
            Wrap(
              spacing: AppTokens.s8,
              runSpacing: AppTokens.s8,
              children: [
                for (final i in profile.interests) Chip(label: Text(i)),
              ],
            ),
          const SizedBox(height: AppTokens.s24),
          Text('Başarımlar', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: AppTokens.s8),
          for (final a in achievementsCatalog
              .where((a) => gami.unlockedAchievements.contains(a.id)))
            ListTile(
              leading: Icon(a.icon, color: scheme.primary),
              title: Text(a.title),
              subtitle: Text(a.description),
              trailing: const Icon(Icons.verified, color: Colors.amber),
            ),
          if (gami.unlockedAchievements.isEmpty)
            Text('Henüz başarım kazanılmadı.',
                style: TextStyle(color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

class _PassportStat extends StatelessWidget {
  const _PassportStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(value,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold)),
        Text(label,
            style: const TextStyle(color: Colors.white70, fontSize: 11)),
      ],
    );
  }
}
