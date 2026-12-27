import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/user_provider.dart';
import '../../services/sports_apis.dart';
import '../shared/models/sports_catalog.dart';

class FavoriteTeamsScreen extends ConsumerStatefulWidget {
  const FavoriteTeamsScreen({super.key});

  @override
  ConsumerState<FavoriteTeamsScreen> createState() => _FavoriteTeamsScreenState();
}

class _FavoriteTeamsScreenState extends ConsumerState<FavoriteTeamsScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  List<_TeamCandidate> _remote = const [];
  bool _remoteLoading = false;
  String _query = '';
  final Set<String> _pending = <String>{};

  @override
  void initState() {
    super.initState();
    _search.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search
      ..removeListener(_onSearchChanged)
      ..dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    final q = _search.text.trim();
    if (q == _query) return;
    setState(() {
      _query = q;
      if (q.length < 2) _remote = const [];
    });
    _debounce?.cancel();
    if (q.length < 2) return;
    _debounce = Timer(const Duration(milliseconds: 450), () => _searchRemote(q));
  }

  Future<void> _searchRemote(String q) async {
    if (!mounted || q != _query || q.length < 2) return;
    setState(() => _remoteLoading = true);
    try {
      final raw = await SportsDbApi.team(q);
      final teams = raw is Map ? raw['teams'] : null;
      final out = <_TeamCandidate>[];
      if (teams is List) {
        for (final row in teams) {
          if (row is! Map) continue;
          final name = (row['strTeam'] ?? '').toString().trim();
          if (name.isEmpty) continue;
          out.add(_TeamCandidate(
            name: name,
            sport: (row['strSport'] ?? 'Spor').toString().trim(),
            league: (row['strLeague'] ?? '').toString().trim(),
            country: (row['strCountry'] ?? '').toString().trim(),
            badge: (row['strBadge'] ?? row['strTeamBadge'] ?? '').toString().trim(),
          ));
        }
      }
      if (mounted && q == _query) {
        setState(() => _remote = _dedupe(out));
      }
    } catch (_) {
      if (mounted && q == _query) setState(() => _remote = const []);
    } finally {
      if (mounted && q == _query) setState(() => _remoteLoading = false);
    }
  }

  List<_TeamCandidate> get _catalogTeams {
    final out = <_TeamCandidate>[];
    for (final league in sportsCatalog) {
      for (final team in league.teams) {
        // Favori takım ekranına konu/organizasyon gibi takım olmayan katalog
        // öğelerini karıştırmıyoruz. Spor/lig takipleri ayrı ekranda yönetilir.
        out.add(_TeamCandidate(
          name: team,
          sport: league.sport,
          league: league.league,
        ));
      }
    }
    return _dedupe(out);
  }

  List<_TeamCandidate> _dedupe(List<_TeamCandidate> values) {
    final seen = <String>{};
    return [
      for (final value in values)
        if (seen.add(_norm(value.name))) value,
    ];
  }

  Set<String> _selectedNames() {
    // Tek doğru kaynak user_favorite_teams -> userProfileProvider.
    // followed_entities sadece kişiselleştirme aynasıdır; sayaç/seçili durumu
    // için kullanılırsa DB yarışı sonrası 1/3 gibi çelişkiler oluşur.
    return <String>{...ref.watch(userProfileProvider).favoriteTeams};
  }

  bool _isSelected(String name, Set<String> selected) {
    final target = _norm(name);
    return selected.any((x) => _norm(x) == target);
  }

  Future<void> _setFavorite(_TeamCandidate team, bool enabled) async {
    final key = _norm(team.name);
    if (_pending.contains(key)) return;
    setState(() => _pending.add(key));
    try {
      await ref.read(userProfileProvider.notifier).setTeamFavorite(team.name, enabled);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(enabled
                ? '${team.name} favorilerine eklendi. Maç filtresi ve bildirimlerde kullanılacak.'
                : '${team.name} favorilerinden çıkarıldı.'),
          ),
        );
      }
    } catch (_) {
      // İlk yazma başarılı ikinci yazma başarısız olsa bile kullanıcı profili
      // yeniden yüklenerek ekrandaki durum DB ile aynı hale getirilir.
      await ref.read(userProfileProvider.notifier).load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Favori takım kaydedilemedi. Bağlantını kontrol edip tekrar dene.')),
        );
      }
    } finally {
      if (mounted) setState(() => _pending.remove(key));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = _selectedNames();
    final selectedSorted = selected.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final q = _norm(_query);

    final locals = _catalogTeams.where((x) {
      if (q.isEmpty) return true;
      return _norm('${x.name} ${x.league} ${x.sport} ${x.country}').contains(q);
    }).toList();
    final localNames = locals.map((e) => _norm(e.name)).toSet();
    final remote = _remote.where((e) => !localNames.contains(_norm(e.name))).toList();
    final visible = [...locals, ...remote];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Favori Takımlarım', style: TextStyle(fontWeight: FontWeight.w900)),
        actions: [
          IconButton(
            tooltip: 'Canlı Merkez',
            onPressed: () => context.push('/live-scores'),
            icon: const Icon(Icons.sports_score_rounded),
          ),
          IconButton(
            tooltip: 'Bildirim ayarları',
            onPressed: () => context.push('/settings/notifications'),
            icon: const Icon(Icons.notifications_active_outlined),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await ref.read(userProfileProvider.notifier).load();
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 34),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: LinearGradient(
                  colors: [
                    scheme.primary.withValues(alpha: .22),
                    scheme.tertiary.withValues(alpha: .10),
                  ],
                ),
                border: Border.all(color: scheme.primary.withValues(alpha: .22)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(color: scheme.primary.withValues(alpha: .14), shape: BoxShape.circle),
                    child: Icon(Icons.star_rounded, color: scheme.primary, size: 27),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${selected.length} favori takım', style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 3),
                      Text(
                        'Canlı Merkez’de Favoriler filtresi ve maç bildirimleri bu listeyi kullanır.',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ]),
                  ),
                ]),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => context.push('/live-scores'),
                      icon: const Icon(Icons.live_tv_rounded),
                      label: const Text('Favori maçları gör'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => context.push('/settings/notifications'),
                      icon: const Icon(Icons.notifications_outlined),
                      label: const Text('Bildirimleri ayarla'),
                    ),
                  ),
                ]),
              ]),
            ),
            if (selectedSorted.isNotEmpty) ...[
              const SizedBox(height: 18),
              const Text('Seçtiklerin', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  for (final name in selectedSorted)
                    InputChip(
                      avatar: const Icon(Icons.star_rounded, size: 17),
                      label: Text(name),
                      onDeleted: _pending.contains(_norm(name))
                          ? null
                          : () => _setFavorite(_TeamCandidate(name: name, sport: '', league: ''), false),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 20),
            TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: 'Takım ara: Galatasaray, Lakers, Ajax…',
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Aramayı temizle',
                        onPressed: _search.clear,
                        icon: const Icon(Icons.close_rounded),
                      ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _query.length >= 2
                  ? (_remoteLoading ? 'BASEBALL kataloğu + internette takım aranıyor…' : 'BASEBALL kataloğu + çevrimiçi takım sonuçları')
                  : 'Bir takıma dokun veya arama kutusundan istediğin takımı bul.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            if (visible.isEmpty && !_remoteLoading)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 42),
                child: Column(children: [
                  const Icon(Icons.search_off_rounded, size: 50),
                  const SizedBox(height: 10),
                  const Text('Bu aramada takım bulunamadı.', style: TextStyle(fontWeight: FontWeight.w900)),
                  const SizedBox(height: 4),
                  Text('Takım adını farklı yazarak tekrar deneyebilirsin.', style: TextStyle(color: scheme.onSurfaceVariant)),
                ]),
              )
            else
              for (final team in visible) ...[
                _teamTile(team, selected),
                const SizedBox(height: 8),
              ],
            if (_remoteLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Center(child: CircularProgressIndicator()),
              ),
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: const Icon(Icons.tune_rounded),
                title: const Text('Spor ve lig takiplerini de yönet', style: TextStyle(fontWeight: FontWeight.w800)),
                subtitle: const Text('Sana Özel akışını spor ve lig seviyesinde kişiselleştir.'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => context.push('/sports-following'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _teamTile(_TeamCandidate team, Set<String> selected) {
    final isSelected = _isSelected(team.name, selected);
    final pending = _pending.contains(_norm(team.name));
    final subtitle = <String>[
      if (team.sport.trim().isNotEmpty) team.sport,
      if (team.league.trim().isNotEmpty) team.league,
      if (team.country.trim().isNotEmpty && !team.league.toLowerCase().contains(team.country.toLowerCase())) team.country,
    ].join(' • ');
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        leading: CircleAvatar(
          backgroundImage: team.badge.isEmpty ? null : NetworkImage(team.badge),
          child: team.badge.isEmpty ? Text(_initials(team.name), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 11)) : null,
        ),
        title: Text(team.name, style: const TextStyle(fontWeight: FontWeight.w900)),
        subtitle: subtitle.isEmpty ? null : Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: pending
            ? const SizedBox(width: 34, height: 34, child: Padding(padding: EdgeInsets.all(7), child: CircularProgressIndicator(strokeWidth: 2)))
            : isSelected
                ? FilledButton.tonalIcon(
                    onPressed: () => _setFavorite(team, false),
                    icon: const Icon(Icons.star_rounded, size: 18),
                    label: const Text('Favoride'),
                  )
                : OutlinedButton.icon(
                    onPressed: () => _setFavorite(team, true),
                    icon: const Icon(Icons.star_border_rounded, size: 18),
                    label: const Text('Favoriye ekle'),
                  ),
        onTap: pending ? null : () => _setFavorite(team, !isSelected),
      ),
    );
  }

  String _initials(String value) {
    final parts = value.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).take(2);
    final out = parts.map((x) => x[0].toUpperCase()).join();
    return out.isEmpty ? '?' : out;
  }

  String _norm(String value) => value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
}

class _TeamCandidate {
  const _TeamCandidate({
    required this.name,
    required this.sport,
    required this.league,
    this.country = '',
    this.badge = '',
  });

  final String name;
  final String sport;
  final String league;
  final String country;
  final String badge;
}
