import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../features/shared/models/sports_catalog.dart';
import '../providers/user_provider.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  int step = 0;
  bool saving = false;
  String? error;
  final sports = <String>{};
  final leagues = <String>{};
  final teams = <String>{};

  List<String> get sportOptions => fullSportsCatalog.map((e) => e.sport).toSet().toList();
  List<LeagueCatalog> get leagueOptions => fullSportsCatalog.where((e) => sports.isEmpty || sports.contains(e.sport)).toList();
  List<String> get teamOptions => leagueOptions.where((e) => leagues.isEmpty || leagues.contains(e.league)).expand((e) => e.teams).toSet().toList();

  Set<String> get selected => step == 0 ? sports : step == 1 ? leagues : teams;
  List<String> get options => step == 0 ? sportOptions : step == 1 ? leagueOptions.map((e) => e.league).toSet().toList() : teamOptions;

  void _toggle(String value, bool enabled) {
    setState(() {
      enabled ? selected.add(value) : selected.remove(value);
      error = null;
      if (step == 0) {
        leagues.removeWhere((league) => !fullSportsCatalog.any((e) => sports.contains(e.sport) && e.league == league));
        teams.removeWhere((team) => !fullSportsCatalog.any((e) => sports.contains(e.sport) && e.teams.contains(team)));
      } else if (step == 1) {
        teams.removeWhere((team) => !leagueOptions.any((e) => leagues.contains(e.league) && e.teams.contains(team)));
      }
    });
  }

  Future<void> _next() async {
    if (selected.isEmpty) {
      setState(() => error = 'Devam etmek için en az bir seçim yap.');
      return;
    }
    if (step < 2) {
      setState(() { step++; error = null; });
      return;
    }
    setState(() => saving = true);
    try {
      final p = ref.read(userProfileProvider);
      final meta = Supabase.instance.client.auth.currentUser?.userMetadata ?? {};
      await ref.read(userProfileProvider.notifier).saveProfile(
        displayName: p.displayName,
        username: p.username.isNotEmpty ? p.username : (meta['username'] ?? '').toString(),
        teams: teams.toList(),
        leagues: leagues.toList(),
        interests: sports.map((e) => e.replaceFirst(RegExp(r'^\S+\s*'), '')).toList(),
      );
      if (mounted) context.go('/home');
    } catch (e) {
      debugPrint('ONBOARDING_SAVE_ERROR: $e');
      final cleanError = e
          .toString()
          .replaceAll('PostgrestException(message: ', '')
          .split(', code:')
          .first;
      if (mounted) setState(() => error = 'Tercihler kaydedilemedi: $cleanError');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const titles = [
      ('Sporlarını seç', 'Akışını sevdiğin sporlarla kişiselleştir.'),
      ('Liglerini seç', 'Takip etmek istediğin lig ve organizasyonları belirle.'),
      ('Takımlarını seç', 'Takımların akış, Fan Match ve profil deneyimini kişiselleştirir.'),
    ];
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(Icons.sports_baseball),
                const SizedBox(width: 8),
                const Text('BASEBALL', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 2)),
                const Spacer(),
                Text('${step + 1}/3'),
              ]),
              const SizedBox(height: 18),
              LinearProgressIndicator(value: (step + 1) / 3),
              const SizedBox(height: 26),
              Text(titles[step].$1, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              Text(titles[step].$2, style: const TextStyle(color: Colors.grey)),
              const SizedBox(height: 20),
              Expanded(
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: 9,
                    runSpacing: 9,
                    children: options.map((x) => FilterChip(
                      label: Text(x),
                      selected: selected.contains(x),
                      onSelected: (v) => _toggle(x, v),
                    )).toList(),
                  ),
                ),
              ),
              if (error != null) Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(error!, style: const TextStyle(color: Colors.redAccent)),
              ),
              Row(children: [
                if (step > 0) Expanded(child: OutlinedButton(onPressed: saving ? null : () => setState(() => step--), child: const Text('Geri'))),
                if (step > 0) const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: saving ? null : _next,
                    child: Text(saving ? 'Kaydediliyor...' : step == 2 ? 'BASEBALL’a Başla' : 'Devam'),
                  ),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
