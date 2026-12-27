import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/app_settings_provider.dart';
import '../services/football_data_api.dart';

class FootballMatchesScreen extends ConsumerStatefulWidget {
  const FootballMatchesScreen({super.key});

  @override
  ConsumerState<FootballMatchesScreen> createState() => _FootballMatchesState();
}

class _FootballMatchesState extends ConsumerState<FootballMatchesScreen> {
  late Future<List<FootballMatch>> future;

  @override
  void initState() {
    super.initState();
    future = FootballDataApi.matches();
  }

  void reload() => setState(() => future = FootballDataApi.matches());

  @override
  Widget build(BuildContext context) {
    final spoiler = ref.watch(appSettingsProvider).spoilerMode;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bugünün Futbol Maçları'),
        actions: [
          IconButton(onPressed: reload, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: FutureBuilder<List<FootballMatch>>(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_outlined, size: 54),
                    const SizedBox(height: 12),
                    const Text(
                      'Maçlar şu anda yüklenemedi.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(onPressed: reload, child: const Text('Tekrar dene')),
                  ],
                ),
              ),
            );
          }
          final matches = snapshot.data ?? const <FootballMatch>[];
          if (matches.isEmpty) {
            return const Center(child: Text('Bugün gösterilecek maç bulunamadı.'));
          }
          return RefreshIndicator(
            onRefresh: () async => reload(),
            child: ListView.builder(
              padding: const EdgeInsets.all(14),
              itemCount: matches.length,
              itemBuilder: (_, index) {
                final match = matches[index];
                final started = match.homeScore != null || match.awayScore != null;
                Widget crest(String url) => CircleAvatar(
                      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                      backgroundImage: url.isEmpty ? null : NetworkImage(url),
                      child: url.isEmpty ? const Icon(Icons.shield_outlined) : null,
                    );
                Widget score(int? value) => SizedBox(
                      width: 42,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: spoiler && started
                            ? const Icon(Icons.visibility_off_rounded, size: 20, color: Colors.grey)
                            : Text(
                                value?.toString() ?? '-',
                                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                              ),
                      ),
                    );
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                match.competition,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${match.utcDate.hour.toString().padLeft(2, '0')}:${match.utcDate.minute.toString().padLeft(2, '0')}',
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            crest(match.homeCrest),
                            const SizedBox(width: 10),
                            Expanded(child: Text(match.home, style: const TextStyle(fontWeight: FontWeight.w800))),
                            score(match.homeScore),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            crest(match.awayCrest),
                            const SizedBox(width: 10),
                            Expanded(child: Text(match.away, style: const TextStyle(fontWeight: FontWeight.w800))),
                            score(match.awayScore),
                          ],
                        ),
                        if (spoiler && started) ...[
                          const SizedBox(height: 12),
                          const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.visibility_off_outlined, size: 16),
                              SizedBox(width: 6),
                              Text('Spoiler modu: skor gizlendi', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ],
                      ],
                    ),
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
