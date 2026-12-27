import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/design/bb.dart';
import '../features/shared/models/positions.dart';
import '../features/shared/models/sports_catalog.dart';
import '../providers/user_provider.dart';

/// Kayıttan sonraki iki adım: yaptığı spor ve mevkisi, sonra takip edeceği takımlar.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});
  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  int _step = 0;
  bool _saving = false;
  String _sport = '', _position = '', _query = '';
  final _city = TextEditingController();
  final _teams = <String>{};

  static final Map<String, String> _teamLeague = {
    for (final l in fullSportsCatalog)
      for (final t in l.teams) t: l.league,
  };

  @override
  void dispose() {
    _city.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final p = ref.read(userProfileProvider);
      final user = Supabase.instance.client.auth.currentUser;
      final meta = user?.userMetadata ?? {};
      String pick(String a, Object? b, String c) => a.isNotEmpty ? a : ((b ?? '').toString().isNotEmpty ? b.toString() : c);
      await ref.read(userProfileProvider.notifier).saveProfile(
            displayName: pick(p.displayName, meta['display_name'] ?? meta['full_name'], 'Sporcu'),
            username: pick(p.username, meta['username'], 'user_${(user?.id ?? '00000000').substring(0, 8)}'),
            teams: _teams.toList(),
            leagues: {for (final t in _teams) _teamLeague[t] ?? ''}.where((x) => x.isNotEmpty).toList(),
            interests: _sport.isEmpty ? const [] : [_sport],
            mainSport: _sport,
            position: _position,
            city: _city.text,
          );
      if (mounted) context.go('/home');
    } catch (_) {
      if (mounted) showMessage(context, 'Bilgilerin kaydedilemedi. İnternetini kontrol edip tekrar dene.', action: 'Tekrar dene', onAction: _finish);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _next() => _step == 0 ? setState(() => _step = 1) : _finish();

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (done, _) {
        if (!done) setState(() => _step = 0);
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(children: [
            SizedBox(
              height: 56,
              child: Row(children: [
                SizedBox(
                  width: 52,
                  child: _step == 0 ? null : IconButton(tooltip: 'Geri', onPressed: () => setState(() => _step = 0), icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 22)),
                ),
                for (var i = 0; i < 3; i++)
                  Expanded(
                    child: Container(
                      height: 5,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(color: i <= _step + 1 ? c.primary : c.outlineVariant, borderRadius: BorderRadius.circular(3)),
                    ),
                  ),
                Padding(padding: const EdgeInsets.fromLTRB(12, 0, 24, 0), child: Text('${_step + 2} / 3', style: const TextStyle(fontWeight: FontWeight.w600))),
              ]),
            ),
            Expanded(child: _step == 0 ? _sportStep(c) : _teamStep(c)),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 10, 24, 6),
              child: SizedBox(
                height: 54,
                width: double.infinity,
                child: FilledButton(
                  onPressed: _saving || (_step == 0 && _sport.isEmpty) ? null : _next,
                  child: _saving ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.4)) : Text(_step == 0 ? 'Devam et' : 'BASEBALL\'a başla'),
                ),
              ),
            ),
            TextButton(onPressed: _saving ? null : _next, child: const Text('Şimdilik geç')),
            const SizedBox(height: 6),
          ]),
        ),
      ),
    );
  }

  Widget _sportStep(ColorScheme c) {
    final positions = athleteSports[_sport] ?? const <String>[];
    return ListView(padding: const EdgeInsets.fromLTRB(24, 10, 24, 10), children: [
      Text('Hangi sporu yapıyorsun?', style: display(33)),
      const SizedBox(height: 6),
      Text('Akışını ve önerdiğimiz sporcuları buna göre hazırlayacağız.', style: TextStyle(fontSize: 16, color: c.onSurfaceVariant)),
      const SizedBox(height: 18),
      _Grid(
        options: athleteSports.keys.toList(),
        selected: {_sport},
        height: 58,
        radius: 16,
        onTap: (x) => setState(() {
          _sport = _sport == x ? '' : x;
          _position = '';
        }),
      ),
      if (positions.isNotEmpty) ...[
        const SizedBox(height: 24),
        Text(_sport == 'Futbol' || _sport == 'Basketbol' || _sport == 'Voleybol' || _sport == 'Beyzbol' ? 'Mevkin' : 'Dalın', style: display(22)),
        const SizedBox(height: 10),
        _Grid(options: positions, selected: {_position}, height: 50, radius: 25, onTap: (x) => setState(() => _position = _position == x ? '' : x)),
      ],
      const SizedBox(height: 24),
      Text('Şehrin', style: display(22)),
      const SizedBox(height: 10),
      TextField(controller: _city, maxLength: 40, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(hintText: 'İsteğe bağlı', counterText: '')),
    ]);
  }

  Widget _teamStep(ColorScheme c) {
    final q = _query.trim().toLowerCase();
    final all = _teamLeague.keys.where((t) => q.isEmpty || t.toLowerCase().contains(q)).toList();
    final shown = [..._teams, ...all.where((t) => !_teams.contains(t)).take(q.isEmpty ? 24 : 60)];
    return ListView(padding: const EdgeInsets.fromLTRB(24, 10, 24, 10), children: [
      Text('Takımların', style: display(33)),
      const SizedBox(height: 6),
      Text('Maçları ana sayfanda görünür, gol olunca haber veririz.', style: TextStyle(fontSize: 16, color: c.onSurfaceVariant)),
      const SizedBox(height: 16),
      TextField(onChanged: (v) => setState(() => _query = v), decoration: const InputDecoration(hintText: 'Takım ara', prefixIcon: Icon(Icons.search_rounded))),
      const SizedBox(height: 14),
      if (shown.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Bu adla takım bulunamadı.', textAlign: TextAlign.center)),
      _Grid(options: shown, selected: _teams, height: 54, radius: 16, onTap: (x) => setState(() => _teams.contains(x) ? _teams.remove(x) : _teams.add(x))),
    ]);
  }
}

class _Grid extends StatelessWidget {
  const _Grid({required this.options, required this.selected, required this.onTap, required this.height, required this.radius});
  final List<String> options;
  final Set<String> selected;
  final ValueChanged<String> onTap;
  final double height, radius;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 220, mainAxisExtent: height, mainAxisSpacing: 10, crossAxisSpacing: 10),
      itemCount: options.length,
      itemBuilder: (_, i) {
        final on = selected.contains(options[i]);
        return Semantics(
          selected: on,
          button: true,
          child: Material(
            color: on ? c.primary : c.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: BorderSide(color: on ? c.primary : c.outlineVariant, width: 1.5)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onTap(options[i]),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(options[i], textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, height: 1.15, fontWeight: on ? FontWeight.w700 : FontWeight.w600, color: on ? c.onPrimary : c.onSurface)),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
