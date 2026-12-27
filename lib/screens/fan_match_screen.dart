import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/fan_match/data/fan_match_repository.dart';

class FanMatchScreen extends ConsumerWidget {
  const FanMatchScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(fanMatchCandidatesProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Fan Match'),
        actions: [
          IconButton(
            tooltip: 'Eşleşmelerim',
            onPressed: () => context.push('/fan-matches'),
            icon: const Icon(Icons.favorite),
          ),
        ],
      ),
      body: data.when(
        loading: () => const Center(
          child: CircularProgressIndicator(),
        ),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Fan Match yüklenemedi:\n$error',
              textAlign: TextAlign.center,
            ),
          ),
        ),
        data: (items) {
          if (items.isEmpty) {
            return const _Empty();
          }

          final user = items.first;

          return Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Expanded(
                  child: Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        Expanded(
                          child: Container(
                            width: double.infinity,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Theme.of(context)
                                      .colorScheme
                                      .primaryContainer,
                                  Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest,
                                ],
                              ),
                            ),
                            child: Center(
                              child: CircleAvatar(
                                radius: 72,
                                backgroundImage: user.avatarUrl.isEmpty
                                    ? null
                                    : NetworkImage(user.avatarUrl),
                                child: user.avatarUrl.isEmpty
                                    ? Text(
                                        user.displayName.isEmpty
                                            ? '?'
                                            : user.displayName[0]
                                                .toUpperCase(),
                                        style: const TextStyle(
                                          fontSize: 48,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      user.displayName,
                                      style: const TextStyle(
                                        fontSize: 26,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primaryContainer,
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      '%${user.compatibility} uyum',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '@${user.username}',
                                style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ),
                              if (user.bio.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                Text(user.bio),
                              ],
                              const SizedBox(height: 14),
                              Wrap(
                                spacing: 7,
                                runSpacing: 7,
                                children: [
                                  ...user.teams.take(3).map(
                                        (team) => Chip(
                                          avatar: const Icon(
                                            Icons.shield_outlined,
                                            size: 16,
                                          ),
                                          label: Text(team),
                                        ),
                                      ),
                                  ...user.sports.take(3).map(
                                        (sport) => Chip(
                                          avatar: const Icon(
                                            Icons.sports,
                                            size: 16,
                                          ),
                                          label: Text(sport),
                                        ),
                                      ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    FloatingActionButton(
                      heroTag: 'fan_match_pass',
                      onPressed: () async {
                        await ref
                            .read(fanMatchRepositoryProvider)
                            .react(user.id, false);

                        ref.invalidate(fanMatchCandidatesProvider);
                      },
                      child: const Icon(Icons.close),
                    ),
                    FilledButton.icon(
                      onPressed: () {
                        context.push('/user/${user.id}');
                      },
                      icon: const Icon(Icons.person_outline),
                      label: const Text('Profil'),
                    ),
                    FloatingActionButton(
                      heroTag: 'fan_match_like',
                      onPressed: () async {
                        final matched = await ref
                            .read(fanMatchRepositoryProvider)
                            .react(user.id, true);

                        ref.invalidate(fanMatchCandidatesProvider);
                        ref.invalidate(fanMatchesProvider);

                        if (!context.mounted || !matched) {
                          return;
                        }

                        await showDialog<void>(
                          context: context,
                          builder: (dialogContext) {
                            return AlertDialog(
                              icon: const Icon(
                                Icons.favorite,
                                size: 48,
                              ),
                              title: const Text('Fan Match!'),
                              content: Text(
                                '${user.displayName} ile karşılıklı '
                                'eşleştiniz.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () {
                                    Navigator.pop(dialogContext);
                                  },
                                  child: const Text('Kapat'),
                                ),
                                FilledButton(
                                  onPressed: () {
                                    Navigator.pop(dialogContext);
                                    context.push('/user/${user.id}');
                                  },
                                  child: const Text('Profile Git'),
                                ),
                              ],
                            );
                          },
                        );
                      },
                      child: const Icon(Icons.favorite),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class FanMatchesScreen extends ConsumerWidget {
  const FanMatchesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final matches = ref.watch(fanMatchesProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Eşleşmelerim'),
      ),
      body: matches.when(
        loading: () => const Center(
          child: CircularProgressIndicator(),
        ),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Eşleşmeler yüklenemedi:\n$error',
              textAlign: TextAlign.center,
            ),
          ),
        ),
        data: (items) {
          if (items.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Henüz karşılıklı Fan Match yok.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(fanMatchesProvider);
            },
            child: ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (context, index) {
                final user = items[index];

                return Card(
                  child: ListTile(
                    onTap: () => context.push('/user/${user.id}'),
                    leading: CircleAvatar(
                      backgroundImage: user.avatarUrl.isEmpty
                          ? null
                          : NetworkImage(user.avatarUrl),
                      child: user.avatarUrl.isEmpty
                          ? Text(
                              user.displayName.isEmpty
                                  ? '?'
                                  : user.displayName[0].toUpperCase(),
                            )
                          : null,
                    ),
                    title: Text(
                      user.displayName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text('@${user.username}'),
                    trailing: const Icon(Icons.chevron_right),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.people_alt_outlined,
              size: 60,
            ),
            const SizedBox(height: 12),
            const Text(
              'Şimdilik yeni eşleşme yok',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Yeni kullanıcılar geldikçe ve ilgi alanlarını '
              'doldurdukça burada görünecek.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}