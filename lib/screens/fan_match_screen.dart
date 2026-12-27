import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/design/bb.dart';
import '../features/fan_match/data/fan_match_repository.dart';

/// Aynı sporu yapan, aynı takımı tutan sporcularla tanışma.
class FanMatchScreen extends ConsumerStatefulWidget {
  const FanMatchScreen({super.key});
  @override
  ConsumerState<FanMatchScreen> createState() => _FanMatchState();
}

class _FanMatchState extends ConsumerState<FanMatchScreen> {
  final _gone = <String>{};

  Future<void> _answer(FanMatchCandidate u, bool like) async {
    setState(() => _gone.add(u.id));
    try {
      final both = await ref.read(fanMatchRepositoryProvider).react(u.id, like);
      if (!both || !mounted) return;
      ref.invalidate(fanMatchesProvider);
      if (await askConfirm(context, title: '${u.displayName} ile eşleştiniz', text: 'O da seninle tanışmak istedi. İlk mesajı sen at.', yes: 'Mesaj yaz') && mounted) context.push('/messages/${u.id}');
    } catch (_) {
      if (!mounted) return;
      setState(() => _gone.remove(u.id));
      showMessage(context, 'Kaydedilemedi. Bağlantını kontrol et.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme, t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: PageHeader(title: 'Eş sporcu', actions: [TextButton(onPressed: () => context.push('/fan-matches'), child: const Text('Eşleşmelerim'))]),
      body: ref.watch(fanMatchCandidatesProvider).when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, __) => EmptyNote(text: 'Sporcular yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(fanMatchCandidatesProvider)),
            data: (all) {
              final list = [for (final u in all) if (!_gone.contains(u.id)) u];
              if (list.isEmpty) {
                return EmptyNote(
                  title: 'Şimdilik bu kadar',
                  text: 'Yeni sporcular katıldıkça burada görünür. Spor ve takımlarını doldurursan sana daha uygun kişiler çıkar.',
                  action: 'Sporlarımı düzenle',
                  onAction: () => context.push('/sports-following'),
                );
              }
              final u = list.first;
              final both = {...u.teams, ...u.sports}.take(5);
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Column(children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => context.push('/user/${u.id}'),
                      child: Container(
                        width: double.infinity,
                        decoration: BoxDecoration(color: c.tertiaryContainer, borderRadius: BorderRadius.circular(26)),
                        child: Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(22),
                            child: Column(children: [
                              Avatar(name: u.displayName, url: u.avatarUrl, size: 156),
                              const SizedBox(height: 18),
                              Text(u.displayName, textAlign: TextAlign.center, style: display(38, color: c.onTertiaryContainer, height: 1)),
                              const SizedBox(height: 4),
                              Text('Seninle yüzde ${u.compatibility} uyumlu', style: t.bodyLarge?.copyWith(color: c.onTertiaryContainer, fontWeight: FontWeight.w600)),
                              if (u.bio.isNotEmpty) ...[const SizedBox(height: 14), Text(u.bio, textAlign: TextAlign.center, maxLines: 4, overflow: TextOverflow.ellipsis, style: t.bodyLarge?.copyWith(color: c.onTertiaryContainer))],
                              if (both.isNotEmpty) ...[const SizedBox(height: 16), Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [for (final x in both) Chip(label: Text(x))])],
                            ]),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(child: OutlinedButton(onPressed: () => _answer(u, false), child: const Text('Geç'))),
                    const SizedBox(width: 12),
                    Expanded(child: FilledButton(onPressed: () => _answer(u, true), child: const Text('Tanışmak isterim', maxLines: 1, softWrap: false))),
                  ]),
                ]),
              );
            },
          ),
    );
  }
}

class FanMatchesScreen extends ConsumerWidget {
  const FanMatchesScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: const PageHeader(title: 'Eşleşmelerim'),
        body: ref.watch(fanMatchesProvider).when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, __) => EmptyNote(text: 'Eşleşmeler yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(fanMatchesProvider)),
              data: (list) => list.isEmpty
                  ? const EmptyNote(title: 'Henüz eşleşme yok', text: 'İkiniz de tanışmak isterseniz sporcu burada görünür.')
                  : ListView(children: [
                      for (final u in list)
                        ListTile(
                          leading: Avatar(name: u.displayName, url: u.avatarUrl, size: 48),
                          title: Text(u.displayName, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text('@${u.username}'),
                          trailing: OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)), onPressed: () => context.push('/messages/${u.id}'), child: const Text('Mesaj')),
                          onTap: () => context.push('/user/${u.id}'),
                        ),
                    ]),
            ),
      );
}
