import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/bb.dart';
import '../../providers/user_provider.dart';
import '../../services/sports_apis.dart';
import '../live_scores/live_scores_screen.dart' show TeamLogo;
import '../live_scores/match_data.dart' show teamKey;
import '../teams/team_data.dart';
import '../teams/team_screen.dart' show teamLocation;

/// Takım seçme: lig lig logolar, arama ve tuttuğun takımlar.
class FavoriteTeamsScreen extends ConsumerStatefulWidget {
  const FavoriteTeamsScreen({super.key});
  @override
  ConsumerState<FavoriteTeamsScreen> createState() => _FavoriteTeamsState();
}

class _FavoriteTeamsState extends ConsumerState<FavoriteTeamsScreen> {
  final _search = TextEditingController(), _pending = <String>{};
  Timer? _wait;
  List<Team> _remote = const [];
  bool _looking = false;
  String _q = '';
  League? _league = teamLeagues.first;

  @override
  void dispose() {
    _wait?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _typed(String v) {
    final q = v.trim();
    setState(() {
      _q = q;
      _remote = const [];
      _looking = q.length > 2;
    });
    _wait?.cancel();
    if (q.length > 2) _wait = Timer(const Duration(milliseconds: 450), () => _more(q));
  }

  /// Liglerde olmayan takımlar ikinci kaynaktan aranır.
  Future<void> _more(String q) async {
    var out = const <Team>[];
    try {
      final r = await SportsDbApi.team(Uri.encodeQueryComponent(q));
      out = [
        for (final x in (r is Map ? r['teams'] as List? : null) ?? const [])
          if ('${x['strTeam'] ?? ''}'.isNotEmpty) Team(name: '${x['strTeam']}', logo: '${x['strBadge'] ?? x['strTeamBadge'] ?? ''}', leagueTitle: '${x['strLeague'] ?? ''}'),
      ];
    } catch (_) {
      // Liglerden gelen sonuçlar yerinde kalır.
    }
    if (mounted && q == _q) setState(() {
        _remote = out;
        _looking = false;
      });
  }

  Future<void> _toggle(Team t, List<String> favorites) async {
    if (!_pending.add(t.key)) return;
    HapticFeedback.selectionClick();
    setState(() {});
    final saved = favorites.where((x) => teamKey(x) == t.key).firstOrNull;
    try {
      await ref.read(userProfileProvider.notifier).setTeamFavorite(saved ?? t.name, saved == null);
      ref.invalidate(teamFansProvider(t.name));
    } catch (_) {
      await ref.read(userProfileProvider.notifier).load();
      if (mounted) showMessage(context, 'Kaydedilemedi. Bağlantını kontrol edip tekrar dene.');
    } finally {
      if (mounted) setState(() => _pending.remove(t.key));
    }
  }

  @override
  Widget build(BuildContext context) {
    final favorites = ref.watch(userProfileProvider.select((p) => p.favoriteTeams));
    final mine = {for (final f in favorites) teamKey(f)};
    final all = ref.watch(allTeamsProvider), c = Theme.of(context).colorScheme, t = Theme.of(context).textTheme;
    final known = all.valueOrNull ?? const <Team>[];
    final q = teamKey(_q);
    final List<Team> list;
    if (q.isNotEmpty) {
      final hits = [for (final x in known) if (x.key.contains(q) || teamKey(x.leagueTitle).contains(q)) x], seen = {for (final x in hits) x.key};
      list = [...hits, for (final x in _remote) if (seen.add(x.key)) x];
    } else {
      list = _league == null ? plainTeams : ref.watch(leagueTeamsProvider(_league!)).valueOrNull ?? const [];
    }
    final loading = q.isNotEmpty ? all.isLoading || _looking : _league != null && ref.watch(leagueTeamsProvider(_league!)).isLoading;
    final failed = q.isEmpty && _league != null && ref.watch(leagueTeamsProvider(_league!)).hasError;
    return Scaffold(
      appBar: PageHeader(title: 'Takımlarım', actions: [IconButton(tooltip: 'Maç bildirimleri', onPressed: () => context.push('/settings/notifications'), icon: const Icon(Icons.notifications_none_rounded))]),
      body: CustomScrollView(keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag, slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              onChanged: _typed,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: 'Takım ara',
                suffixIcon: _q.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Temizle',
                        onPressed: () {
                          _search.clear();
                          _typed('');
                        },
                        icon: const Icon(Icons.close_rounded)),
              ),
            ),
          ),
        ),
        if (q.isEmpty && favorites.isNotEmpty) ...[
          const SliverToBoxAdapter(child: SectionTitle('Tuttukların')),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 118,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                for (final f in favorites)
                  Builder(builder: (_) {
                    final x = findTeam(known, f) ?? Team(name: f);
                    return InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => context.push(teamLocation(x.name, logo: x.logo)),
                      child: SizedBox(
                        width: 96,
                        child: Column(children: [
                          const SizedBox(height: 4),
                          Container(width: 72, height: 72, padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, border: Border.all(color: c.primary, width: 2)), child: TeamLogo(name: x.name, url: x.logo, size: 44)),
                          const SizedBox(height: 7),
                          Text(x.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.labelMedium),
                        ]),
                      ),
                    );
                  }),
              ]),
            ),
          ),
        ],
        if (q.isEmpty)
          SliverToBoxAdapter(
            child: SizedBox(
              height: 60,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), children: [
                for (final l in [...teamLeagues, null])
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(label: Text(l?.title ?? 'Diğer sporlar'), selected: l == _league, labelStyle: TextStyle(color: l == _league ? c.onPrimary : null), onSelected: (_) => setState(() => _league = l)),
                  ),
              ]),
            ),
          )
        else
          const SliverToBoxAdapter(child: SectionTitle('Sonuçlar')),
        if (failed) SliverToBoxAdapter(child: EmptyNote(text: 'Bu ligin takımları yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(leagueTeamsProvider(_league!)))),
        if (loading) const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))),
        if (!loading && !failed && list.isEmpty) const SliverToBoxAdapter(child: EmptyNote(text: 'Bu adda bir takım bulunamadı. Adını farklı yazmayı dene.')),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 32),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 128, mainAxisExtent: 138 + MediaQuery.textScalerOf(context).scale(40), mainAxisSpacing: 8, crossAxisSpacing: 8),
            itemCount: list.length,
            itemBuilder: (_, i) => _tile(list[i], mine.contains(list[i].key), favorites),
          ),
        ),
      ]),
    );
  }

  /// Karta dokununca takımın sayfası açılır; tutmak için altındaki düğme vardır.
  Widget _tile(Team x, bool on, List<String> favorites) {
    final c = Theme.of(context).colorScheme, t = Theme.of(context).textTheme, busy = _pending.contains(x.key);
    return Material(
      color: c.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: on ? c.primary : c.outlineVariant, width: on ? 2 : 1)),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Semantics(
            button: true,
            label: '${x.name} sayfası',
            excludeSemantics: true,
            child: InkWell(
              onTap: () => context.push(teamLocation(x.name, logo: x.logo)),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 14, 8, 6),
                child: Column(children: [
                  TeamLogo(name: x.name, url: x.logo, size: 54),
                  const SizedBox(height: 8),
                  Expanded(child: !x.name.contains(' ') ? Align(alignment: Alignment.topCenter, child: FittedBox(child: Text(x.name, style: t.labelMedium?.copyWith(height: 1.15)))) : Text(x.name, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: t.labelMedium?.copyWith(height: 1.15))),
                ]),
              ),
            ),
          ),
        ),
        Semantics(
          button: true,
          selected: on,
          label: on ? '${x.name} takımını bırak' : '${x.name} takımını tut',
          excludeSemantics: true,
          child: Material(
            color: on ? c.primary : c.surfaceContainerLow,
            child: InkWell(
              onTap: busy ? null : () => _toggle(x, favorites),
              child: SizedBox(
                height: 44,
                child: Opacity(
                  opacity: busy ? .45 : 1,
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(on ? Icons.check_rounded : Icons.add_rounded, size: 20, color: on ? c.onPrimary : c.primary),
                    const SizedBox(width: 4),
                    Text(on ? 'Takımın' : 'Tut', style: t.labelLarge?.copyWith(color: on ? c.onPrimary : c.primary)),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
