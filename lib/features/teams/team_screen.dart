import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/bb.dart';
import '../../providers/user_provider.dart';
import '../../services/free_sports_api.dart';
import '../communities/communities_screen.dart';
import '../feed/widgets/feed_item_card.dart';
import '../live_scores/live_scores_screen.dart';
import '../live_scores/match_data.dart';
import '../live_scores/match_providers.dart';
import 'team_data.dart';

String teamLocation(String name, {String logo = ''}) => Uri(path: '/team', queryParameters: {'name': name, if (logo.isNotEmpty) 'logo': logo}).toString();

/// Takımın sayfası: maçları, sırası, taraftarları ve hakkında yazılanlar.
class TeamScreen extends ConsumerStatefulWidget {
  const TeamScreen({super.key, required this.name, this.logo = ''});
  final String name, logo;
  @override
  ConsumerState<TeamScreen> createState() => _TeamState();
}

class _TeamState extends ConsumerState<TeamScreen> {
  bool _busy = false;

  Future<void> _follow(bool on, String name) async {
    setState(() => _busy = true);
    try {
      final saved = ref.read(userProfileProvider).favoriteTeams.where((x) => teamKey(x) == teamKey(name)).firstOrNull;
      await ref.read(userProfileProvider.notifier).setTeamFavorite(saved ?? name, on);
      ref.invalidate(teamFansProvider(name));
      if (mounted) showMessage(context, on ? '$name takımını tutuyorsun. Maçlarını haber vereceğiz.' : '$name takibini bıraktın.');
    } catch (_) {
      if (mounted) showMessage(context, 'Kaydedilemedi. Bağlantını kontrol et.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final all = ref.watch(allTeamsProvider);
    final team = findTeam(all.valueOrNull ?? const [], widget.name) ?? Team(name: widget.name, logo: widget.logo);
    final following = isFavoriteTeam(ref.watch(userProfileProvider.select((p) => p.favoriteTeams)), team.name);
    final fansNow = ref.watch(teamFansProvider(team.name)), fans = fansNow.valueOrNull, posts = ref.watch(teamPostsProvider(team.name));
    final key = (sport: team.sport, league: team.league, id: team.id);
    final groups = [for (final x in ref.watch(communitiesProvider).valueOrNull ?? const <Map<String, dynamic>>[]) if (teamKey('${x['name']} ${x['team'] ?? ''}').contains(team.key)) x];
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () async {
          ref
            ..invalidate(teamPostsProvider(team.name))
            ..invalidate(teamFansProvider(team.name));
          if (team.id.isNotEmpty) ref.invalidate(teamScheduleProvider(key));
        },
        child: CustomScrollView(slivers: [
          SliverToBoxAdapter(child: _header(team, following, fans?.count)),
          if (team.id.isNotEmpty)
            SliverToBoxAdapter(child: _Matches(team: team))
          else if (all.isLoading)
            const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator())))
          else
            SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(16, 20, 16, 0), child: Text('${team.name} için maç programı kaynağımızda yok.', style: t.bodyLarge))),
          const SliverToBoxAdapter(child: SectionTitle('Taraftarlar')),
          if (fansNow.hasError)
            SliverToBoxAdapter(child: EmptyNote(text: 'Taraftarlar yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(teamFansProvider(team.name))))
          else if (fans != null && fans.faces.isEmpty)
            SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 4), child: Text('Burada henüz ${team.name} taraftarı yok. İlk sen ol.', style: t.bodyLarge)))
          else if (fans != null) ...[
            SliverToBoxAdapter(
              child: SizedBox(
                height: 104,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 10), children: [
                  for (final f in fans.faces)
                    InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => context.push('/user/${f.id}'),
                      child: SizedBox(width: 78, child: Column(children: [const SizedBox(height: 4), Avatar(name: f.name, url: f.avatar, size: 58), const SizedBox(height: 6), Text(f.name.split(' ').first, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.labelMedium)])),
                    ),
                ]),
              ),
            ),
          ],
          const SliverToBoxAdapter(child: SectionTitle('Topluluklar')),
          SliverToBoxAdapter(
            child: Column(children: [
              for (final g in groups.take(3)) ListTile(leading: Avatar(name: '${g['name']}', url: '${g['avatar_url'] ?? ''}', size: 48), title: Text('${g['name']}'), subtitle: Text('${g['members_count']} üye'), trailing: const Icon(Icons.chevron_right_rounded), onTap: () => context.push('/communities/${g['id']}')),
              if (groups.isEmpty) ListTile(title: Text('${team.name} topluluğu henüz yok'), subtitle: const Text('İlkini sen kur, taraftarlar burada buluşsun.'), trailing: const Icon(Icons.chevron_right_rounded), onTap: () => context.push('/communities')),
            ]),
          ),
          SliverToBoxAdapter(child: SectionTitle('Hakkında yazılanlar', action: 'Sen de yaz', onAction: () => context.push('/create', extra: {'payload': {'content': '#${team.name.toLowerCase().replaceAll(' ', '')} '}}))),
          posts.when(
            skipLoadingOnReload: true,
            loading: () => const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))),
            error: (_, __) => SliverToBoxAdapter(child: EmptyNote(text: 'Gönderiler yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(teamPostsProvider(team.name)))),
            data: (list) => list.isEmpty
                ? SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 28), child: Text('Henüz ${team.name} hakkında gönderi yok.', style: t.bodyLarge)))
                : SliverList.builder(itemCount: list.length, itemBuilder: (_, i) => FeedItemCard(key: ValueKey(list[i].id), item: list[i])),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ]),
      ),
    );
  }

  Widget _header(Team team, bool following, int? fans) {
    final logo = team.logo.isNotEmpty ? team.logo : widget.logo;
    return DecoratedBox(
      decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [team.band, Color.lerp(team.band, Palet.nightDeep, .55)!])),
      child: SafeArea(
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Align(alignment: Alignment.centerLeft, child: IconButton(tooltip: 'Geri', onPressed: () => context.canPop() ? context.pop() : context.go('/home'), icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 22))),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 22),
            child: Row(children: [
              Container(width: 96, height: 96, padding: const EdgeInsets.all(14), decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle), child: TeamLogo(name: team.name, url: logo, size: 68)),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(team.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: display(30, color: Colors.white, height: 1.05)),
                  const SizedBox(height: 4),
                  Text([if (team.leagueTitle.isNotEmpty) team.leagueTitle, if (fans != null) '$fans taraftar'].join(', '), style: const TextStyle(color: Colors.white, fontSize: 15)),
                ]),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: SizedBox(
              width: double.infinity,
              child: following
                  ? OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white70, width: 1.5)), onPressed: _busy ? null : () => _follow(false, team.name), child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.check_rounded, size: 20), SizedBox(width: 8), Text('Takımın')]))
                  : FilledButton(style: FilledButton.styleFrom(backgroundColor: Palet.cream, foregroundColor: Palet.navy), onPressed: _busy ? null : () => _follow(true, team.name), child: const Text('Takımım yap')),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Matches extends ConsumerWidget {
  const _Matches({required this.team});
  final Team team;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (sport: team.sport, league: team.league, id: team.id), t = Theme.of(context).textTheme;
    final table = team.sport == 'soccer' ? ref.watch(standingsProvider(team.league)).valueOrNull : null;
    final row = table == null ? null : parseStandings(table).expand((g) => g.rows).where((r) => teamKey(r.team) == team.key).firstOrNull;
    return ref.watch(teamScheduleProvider(key)).when(
          loading: () => const Padding(padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator())),
          error: (_, __) => EmptyNote(text: 'Maçlar yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(teamScheduleProvider(key))),
          data: (all) {
            final past = [for (final e in all) if (e.completed && !e.off) e].reversed.take(5).toList(), next = [for (final e in all) if (!e.completed && !e.off) e].take(3).toList();
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (row != null || past.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
                  child: Row(children: [
                    if (row != null) ...[
                      Text('${row.rank}.', style: display(38)),
                      const SizedBox(width: 8),
                      Expanded(child: Text('${team.leagueTitle}\n${row.points} puan, ${row.played} maç', style: t.bodyMedium)),
                    ] else
                      Expanded(child: Text('Son maçlar', style: t.titleMedium)),
                    for (final e in past.reversed) Padding(padding: const EdgeInsets.only(left: 5), child: _Form(e, team)),
                  ]),
                ),
              if (next.isNotEmpty) const SectionTitle('Sıradaki maçlar'),
              for (final e in next) MatchRow(event: e, sport: team.sport, showDate: true, showLeague: true),
              if (past.isNotEmpty) const SectionTitle('Son maçlar'),
              for (final e in past.take(3)) MatchRow(event: e, sport: team.sport, showDate: true, showLeague: true),
              if (next.isEmpty && past.isEmpty) const Padding(padding: EdgeInsets.fromLTRB(16, 20, 16, 0), child: Text('Bu sezon için maç programı henüz yok.')),
            ]);
          },
        );
  }
}

/// Galibiyet, beraberlik, mağlubiyet kutusu.
class _Form extends StatelessWidget {
  const _Form(this.e, this.team);
  final EspnEvent e;
  final Team team;
  @override
  Widget build(BuildContext context) {
    final home = teamKey(e.home) == team.key, h = int.tryParse(e.homeScore) ?? 0, a = int.tryParse(e.awayScore) ?? 0;
    final d = home ? h - a : a - h;
    final (letter, word, color) = d > 0 ? ('G', 'Galibiyet', const Color(0xFF1F7A3D)) : d < 0 ? ('M', 'Mağlubiyet', Palet.red) : ('B', 'Beraberlik', Palet.muted);
    return Semantics(label: word, excludeSemantics: true, child: Container(width: 26, height: 26, alignment: Alignment.center, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(7)), child: Text(letter, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700, height: 1))));
  }
}
