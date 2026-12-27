import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/design/bb.dart';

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
        showMessage(context, enabled ? '${team.name} favorilerinde. Maçlarını sana haber vereceğiz.' : '${team.name} favorilerinden çıktı.');
      }
    } catch (_) {
      // İlk yazma başarılı ikinci yazma başarısız olsa bile kullanıcı profili
      // yeniden yüklenerek ekrandaki durum DB ile aynı hale getirilir.
      await ref.read(userProfileProvider.notifier).load();
      if (mounted) {
        showMessage(context, 'Kaydedilemedi. Bağlantını kontrol edip tekrar dene.');
      }
    } finally {
      if (mounted) setState(() => _pending.remove(key));
    }
  }

  @override
  Widget build(BuildContext context) {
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
      appBar: PageHeader(title: 'Favori takımlarım', actions: [IconButton(tooltip: 'Maç bildirimleri', onPressed: () => context.push('/settings/notifications'), icon: const Icon(Icons.notifications_none_rounded))]),
      body: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: 'Takım ara',
              suffixIcon: _query.isEmpty ? null : IconButton(tooltip: 'Temizle', onPressed: _search.clear, icon: const Icon(Icons.close_rounded)),
            ),
          ),
        ),
        if (_remoteLoading) const Padding(padding: EdgeInsets.only(top: 10), child: LinearProgressIndicator()),
        if (q.isEmpty && selectedSorted.isNotEmpty) ...[
          const SectionTitle('Seçtiklerin'),
          for (final name in selectedSorted) _teamTile(_TeamCandidate(name: name, sport: '', league: ''), selected),
        ],
        SectionTitle(q.isEmpty ? 'Öneriler' : 'Sonuçlar'),
        if (visible.isEmpty && !_remoteLoading) const EmptyNote(text: 'Bu adda bir takım bulunamadı. Adını farklı yazmayı dene.'),
        for (final team in visible)
          if (q.isNotEmpty || !_isSelected(team.name, selected)) _teamTile(team, selected),
      ]),
    );
  }

  Widget _teamTile(_TeamCandidate team, Set<String> selected) {
    final on = _isSelected(team.name, selected);
    final pending = _pending.contains(_norm(team.name));
    final note = team.league.trim().isNotEmpty ? team.league : [team.sport, team.country].where((x) => x.trim().isNotEmpty).join(', ');
    return ListTile(
      minTileHeight: 64,
      leading: Avatar(name: team.name, url: team.badge, size: 44),
      title: Text(team.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: note.isEmpty ? null : Text(note, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: pending
          ? const SizedBox(width: 44, height: 44, child: Padding(padding: EdgeInsets.all(11), child: CircularProgressIndicator(strokeWidth: 2)))
          : IconButton(
              tooltip: on ? 'Favorilerden çıkar' : 'Favorilere ekle',
              onPressed: () => _setFavorite(team, !on),
              icon: Icon(on ? Icons.star_rounded : Icons.star_border_rounded, size: 28, color: on ? Theme.of(context).colorScheme.primary : null),
            ),
      onTap: pending ? null : () => _setFavorite(team, !on),
    );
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
