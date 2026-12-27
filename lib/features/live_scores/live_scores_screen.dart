import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/bb.dart';
import '../../providers/app_settings_provider.dart';
import '../../providers/user_provider.dart';
import '../../services/free_sports_api.dart';
import '../v23/v23_social_repository.dart';
import 'match_data.dart';
import 'match_providers.dart';

export 'match_providers.dart';

class _Sport {
  const _Sport(this.label, this.sport, this.league, this.words);
  final String label, sport, league;
  final List<String> words;
}

const _sports = [
  _Sport('Futbol', 'soccer', '', ['futbol', 'soccer']),
  _Sport('Basketbol', 'basketball', 'nba', ['basket', 'nba']),
  _Sport('Beyzbol', 'baseball', 'mlb', ['baseball', 'beyzbol', 'mlb']),
  _Sport('Voleybol', 'tsdb', 'Volleyball', ['voleybol']),
  _Sport('Tenis', 'tsdb', 'Tennis', ['tenis']),
  _Sport('Buz hokeyi', 'hockey', 'nhl', ['hockey', 'hokey', 'nhl']),
  _Sport('Amerikan futbolu', 'football', 'nfl', ['american football', 'amerikan', 'nfl']),
  _Sport('Formula 1', 'f1', '', ['f1', 'formula']),
];
const _leagueNames = {'nba': 'NBA', 'mlb': 'MLB', 'nhl': 'NHL', 'nfl': 'NFL', 'Volleyball': 'Voleybol', 'Tennis': 'Tenis'};

String matchLocation(EspnEvent e, String sport) => '/match/$sport/${Uri.encodeComponent(e.league)}/${Uri.encodeComponent(e.id)}';

bool isFavoriteTeam(Iterable<String> favorites, String team) {
  final k = teamKey(team);
  return k.isNotEmpty && favorites.any((x) => teamKey(x) == k);
}

/// Maçlar: spor, gün ve lig lig program.
class LiveScoresScreen extends ConsumerStatefulWidget {
  const LiveScoresScreen({super.key, this.embedded = false});
  final bool embedded;
  @override
  ConsumerState<LiveScoresScreen> createState() => _LiveScoresState();
}

class _LiveScoresState extends ConsumerState<LiveScoresScreen> with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: _sports.length, vsync: this);
  DateTime _day = turkeyToday();
  bool _mine = false, _picked = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _tabs.addListener(() {
      if (!_tabs.indexIsChanging) setState(() => _picked = true);
    });
    _timer = Timer.periodic(const Duration(seconds: 10), (t) {
      // Gizli sekmede ve geçmiş günde boşuna istek atılmaz.
      if (!mounted || !TickerMode.of(context) || dateKey(_day) != dateKey(turkeyToday())) return;
      final saver = ref.read(appSettingsProvider).dataSaver;
      // Oynanan maçlar on saniyede bir, bütün program dakikada bir tazelenir.
      if (!saver || t.tick % 3 == 0) FreeSportsApi.refreshLive();
      if (t.tick % (saver ? 18 : 6) != 0) return;
      ref.invalidate(footballDateProvider(dateKey(_day)));
      final s = _sports[_tabs.index];
      if (s.league.isNotEmpty) ref.invalidate(sportDateProvider(_key(s)));
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _tabs.dispose();
    super.dispose();
  }

  String _key(_Sport s) => '${s.sport}|${s.league}|${dateKey(_day)}|${_leagueNames[s.league] ?? s.label}';

  Future<void> _calendar() async {
    final t = turkeyToday();
    final d = await showDatePicker(context: context, firstDate: DateTime(t.year - 1), lastDate: DateTime(t.year + 2), initialDate: _day);
    if (d != null) setState(() => _day = d);
  }

  @override
  Widget build(BuildContext context) {
    // Takip edilen spor açılışta seçili gelir; elle seçilince karışılmaz.
    ref.listen(followedEntitiesProvider, (_, next) {
      if (_picked) return;
      final words = [for (final x in next.valueOrNull ?? const <Map<String, dynamic>>[]) if (x['entity_type'] == 'sport') '${x['entity_key']} ${x['label']}'.toLowerCase()];
      final i = _sports.indexWhere((s) => s.words.any((w) => words.any((x) => x.contains(w))));
      if (i > 0) _tabs.index = i;
    });
    final t = Theme.of(context);
    final favorites = ref.watch(userProfileProvider.select((p) => p.favoriteTeams));
    final body = Column(children: [
      Padding(
        padding: EdgeInsets.fromLTRB(widget.embedded ? 16 : 4, 6, 4, 0),
        child: Row(children: [
          if (!widget.embedded) IconButton(tooltip: 'Geri', onPressed: () => Navigator.maybePop(context), icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 22)),
          Expanded(child: Text('Maçlar', style: t.textTheme.headlineLarge)),
          IconButton(
            tooltip: _mine ? 'Tüm maçları göster' : 'Yalnızca takımlarım',
            onPressed: () {
              if (favorites.isEmpty) {
                showMessage(context, 'Önce takımlarını seç.', action: 'Takım seç', onAction: () => context.push('/favorites'));
              } else {
                setState(() => _mine = !_mine);
              }
            },
            icon: Icon(_mine ? Icons.star_rounded : Icons.star_border_rounded, size: 28),
          ),
          IconButton(tooltip: 'Tarih seç', onPressed: _calendar, icon: const Icon(Icons.calendar_today_outlined)),
        ]),
      ),
      TabBar(controller: _tabs, isScrollable: true, padding: const EdgeInsets.only(left: 4), tabs: [for (final s in _sports) Tab(height: 44, text: s.label)]),
      Expanded(
        child: TabBarView(controller: _tabs, children: [
          for (final s in _sports)
            if (s.sport == 'f1')
              const _F1List()
            else
              _DayList(
                sport: s,
                day: _day,
                mine: _mine,
                sportKey: _key(s),
                onDay: (d) => setState(() => _day = d),
                onShowAll: () => setState(() => _mine = false),
              ),
        ]),
      ),
    ]);
    return widget.embedded ? SafeArea(bottom: false, child: body) : Scaffold(body: SafeArea(child: body));
  }
}

class _DateStrip extends StatelessWidget {
  const _DateStrip({required this.value, required this.onChanged});
  final DateTime value;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final today = turkeyToday();
    // Seçilen gün hep ortada.
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      child: Row(children: [
        for (var i = -2; i <= 2; i++)
          Expanded(
            child: Builder(builder: (_) {
              final d = DateTime(value.year, value.month, value.day + i);
              final on = i == 0;
              final name = dateKey(d) == dateKey(today) ? 'Bugün' : daysShort[d.weekday - 1];
              return Semantics(
                selected: on,
                button: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onChanged(d),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    decoration: BoxDecoration(color: on ? c.primary : null, borderRadius: BorderRadius.circular(12)),
                    child: Column(children: [
                      for (final x in [name, '${d.day} ${monthsShort[d.month - 1]}'])
                        FittedBox(child: Text(x, maxLines: 1, style: TextStyle(fontSize: 15, height: 1.25, fontWeight: FontWeight.w600, color: on ? c.onPrimary : c.onSurfaceVariant))),
                    ]),
                  ),
                ),
              );
            }),
          ),
      ]),
    );
  }
}

class _DayList extends ConsumerWidget {
  const _DayList({required this.sport, required this.day, required this.mine, required this.sportKey, required this.onDay, required this.onShowAll});
  final _Sport sport;
  final DateTime day;
  final bool mine;
  final String sportKey;
  final ValueChanged<DateTime> onDay;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final soccer = sport.sport == 'soccer';
    final async = soccer ? ref.watch(footballDateProvider(dateKey(day))) : ref.watch(sportDateProvider(sportKey));
    void again() => soccer ? ref.invalidate(footballDateProvider(dateKey(day))) : ref.invalidate(sportDateProvider(sportKey));
    final favorites = ref.watch(userProfileProvider.select((p) => p.favoriteTeams));
    bool fav(EspnEvent e) => isFavoriteTeam(favorites, e.home) || isFavoriteTeam(favorites, e.away);

    return RefreshIndicator(
      onRefresh: () async {
        again();
        try {
          await (soccer ? ref.read(footballDateProvider(dateKey(day)).future) : ref.read(sportDateProvider(sportKey).future));
        } catch (_) {}
      },
      child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
        SliverToBoxAdapter(child: _DateStrip(value: day, onChanged: onDay)),
        ...async.when(
          skipLoadingOnRefresh: true,
          loading: () => const [SliverFillRemaining(hasScrollBody: false, child: Center(child: CircularProgressIndicator()))],
          error: (_, __) => [SliverFillRemaining(hasScrollBody: false, child: EmptyNote(text: 'Maçlar yüklenemedi. Bağlantını kontrol et.', action: 'Tekrar dene', onAction: again))],
          data: (all) {
            final list = mine ? all.where(fav).toList() : all;
            if (list.isEmpty) {
              if (mine) return [SliverFillRemaining(hasScrollBody: false, child: EmptyNote(text: 'Takımlarının bu gün maçı yok.', action: 'Tüm maçları göster', onAction: onShowAll))];
              if (soccer) return [_NextTurkish(day: day), SliverFillRemaining(hasScrollBody: false, child: EmptyNote(text: 'Bu gün takip ettiğimiz liglerde maç yok.', action: 'Sonraki güne geç', onAction: () => onDay(DateTime(day.year, day.month, day.day + 1))))];
              return [_Upcoming(sport: sport, sportKey: sportKey)];
            }
            final live = [for (final e in list) if (e.live) e];
            final groups = <String, List<EspnEvent>>{};
            if (!mine) {
              final own = [for (final e in list) if (!e.live && fav(e)) e];
              if (own.isNotEmpty) groups['Takımlarım'] = own;
            }
            for (final e in list) {
              if (!e.live && !(groups['Takımlarım']?.contains(e) ?? false)) (groups[e.competition.isEmpty ? sport.label : e.competition] ??= []).add(e);
            }
            return [
              if (live.isNotEmpty) ..._group(context, 'Şu an oynanıyor', live),
              if (soccer && !mine && !all.any(FreeSportsApi.turkish)) _NextTurkish(day: day),
              for (final g in groups.entries) ..._group(context, g.key, g.value),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ];
          },
        ),
      ]),
    );
  }

  List<Widget> _group(BuildContext context, String title, List<EspnEvent> events) => [
        SliverToBoxAdapter(child: _GroupTitle(title)),
        SliverList.separated(
          itemCount: events.length,
          separatorBuilder: (_, __) => const Divider(),
          itemBuilder: (_, i) => MatchRow(event: events[i], sport: sport.sport, showLeague: title == 'Şu an oynanıyor' || title == 'Takımlarım'),
        ),
      ];
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Text(text, style: display(21, color: Theme.of(context).colorScheme.onSurface)),
      );
}

/// O gün bizim takımların maçı yoksa sıradaki ilk maç günleri.
class _NextTurkish extends ConsumerWidget {
  const _NextTurkish({required this.day});
  final DateTime day;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final next = [
      for (final e in ref.watch(nextTurkishProvider).valueOrNull ?? const <EspnEvent>[])
        if (turkeyTime(e.date)!.isAfter(day)) e,
    ];
    if (day.isBefore(turkeyToday()) || next.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
    return SliverList.list(children: [
      const _GroupTitle('Bizim takımlarda sıradaki'),
      for (final e in next.take(3)) ...[MatchRow(event: e, sport: 'soccer', showDate: true, showLeague: true), const Divider()],
    ]);
  }
}

/// Seçilen gün boşsa yakın maçlar.
class _Upcoming extends ConsumerWidget {
  const _Upcoming({required this.sport, required this.sportKey});
  final _Sport sport;
  final String sportKey;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref.watch(sportWindowProvider(sportKey)).when(
        loading: () => const SliverFillRemaining(hasScrollBody: false, child: Center(child: CircularProgressIndicator())),
        error: (_, __) => SliverFillRemaining(hasScrollBody: false, child: EmptyNote(text: 'Program yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(sportWindowProvider(sportKey)))),
        data: (next) => next.isEmpty
            ? SliverFillRemaining(hasScrollBody: false, child: EmptyNote(text: '${sport.label} için bu gün ve yakın günlerde açıklanmış maç yok.'))
            : SliverList.list(children: [
                const _GroupTitle('Bu gün maç yok, sıradakiler'),
                for (final e in next.take(15)) ...[MatchRow(event: e, sport: sport.sport, showDate: true), const Divider()],
              ]),
      );
}

/// Bir maç satırı. Üstte ev sahibi, altta deplasman.
class MatchRow extends ConsumerWidget {
  const MatchRow({super.key, required this.event, required this.sport, this.showDate = false, this.showLeague = false});
  final EspnEvent event;
  final String sport;
  final bool showDate, showLeague;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ValueListenableBuilder(valueListenable: FreeSportsApi.latestChanged, builder: (context, _, __) => _row(context, ref, FreeSportsApi.latest(event)));

  Widget _row(BuildContext context, WidgetRef ref, EspnEvent e) {
    final c = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final hidden = ref.watch(appSettingsProvider.select((s) => s.spoilerMode)) && (e.live || e.completed);
    final favorites = ref.watch(userProfileProvider.select((p) => p.favoriteTeams));
    final fav = isFavoriteTeam(favorites, e.home) || isFavoriteTeam(favorites, e.away);
    final started = e.started;
    final h = int.tryParse(e.homeScore), a = int.tryParse(e.awayScore);
    final d = turkeyTime(e.date);

    Widget side(String name, String logo, String score, bool lost) => Row(children: [
          TeamLogo(name: name, url: logo, size: 26),
          const SizedBox(width: 10),
          Expanded(child: Text(name.isEmpty ? 'Belli değil' : name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium?.copyWith(height: 1.2, fontWeight: lost ? FontWeight.w500 : FontWeight.w700))),
          if (started) SizedBox(width: 44, child: Text(hidden ? '–' : score, textAlign: TextAlign.center, style: display(24, color: lost ? c.onSurfaceVariant : c.onSurface))),
        ]);

    return InkWell(
      onTap: () => context.push(matchLocation(e, sport), extra: e),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 2, 12),
        child: Row(children: [
          SizedBox(
            width: 64,
            child: Column(children: [
              if (showDate && d != null) Text('${d.day} ${monthsShort[d.month - 1]}', style: t.labelMedium),
              Text(matchClock(e), textAlign: TextAlign.center, style: t.labelMedium?.copyWith(color: e.live ? c.tertiary : c.onSurfaceVariant, fontWeight: e.live ? FontWeight.w700 : FontWeight.w600)),
            ]),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (showLeague && e.competition.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 5), child: Text(e.competition, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall?.copyWith(height: 1.1))),
              side(e.home, e.homeLogo, e.homeScore, !hidden && e.completed && h != null && a != null && h < a),
              const SizedBox(height: 7),
              side(e.away, e.awayLogo, e.awayScore, !hidden && e.completed && h != null && a != null && a < h),
            ]),
          ),
          IconButton(tooltip: 'Takımları takip et', onPressed: () => showTeamFollow(context, e), icon: Icon(fav ? Icons.star_rounded : Icons.star_border_rounded, size: 26, color: fav ? c.primary : c.onSurfaceVariant)),
        ]),
      ),
    );
  }
}

/// Maçın iki takımını favoriye ekleme. Favori takımın golü ve başlama saati bildirilir.
Future<void> showTeamFollow(BuildContext context, EspnEvent e) => showModalBottomSheet<void>(
      context: context,
      builder: (_) => SafeArea(
        child: Consumer(builder: (context, ref, _) {
          final favorites = ref.watch(userProfileProvider.select((p) => p.favoriteTeams));
          return Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text('Takip ettiğin takımın maçları en üstte görünür, önemli anları bildirilir.', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
            ),
            const SizedBox(height: 8),
            for (final (name, logo) in [(e.home, e.homeLogo), (e.away, e.awayLogo)])
              if (name.isNotEmpty)
                SwitchListTile(
                  secondary: TeamLogo(name: name, url: logo, size: 34),
                  title: Text(name),
                  value: isFavoriteTeam(favorites, name),
                  onChanged: (v) async {
                    try {
                      final saved = favorites.where((x) => teamKey(x) == teamKey(name)).firstOrNull;
                      await ref.read(userProfileProvider.notifier).setTeamFavorite(saved ?? name, v);
                    } catch (_) {
                      if (context.mounted) showMessage(context, 'Kaydedilemedi. Bağlantını kontrol et.');
                    }
                  },
                ),
            const SizedBox(height: 12),
          ]);
        }),
      ),
    );

class TeamLogo extends StatelessWidget {
  const TeamLogo({super.key, required this.name, required this.url, this.size = 30});
  final String name, url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final letters = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(size * .28)),
      child: Text(Avatar.initials(name), style: display(size * .44, color: c.onPrimaryContainer)),
    );
    return ExcludeSemantics(
      child: url.isEmpty
          ? letters
          : CachedNetworkImage(imageUrl: url, width: size, height: size, fit: BoxFit.contain, memCacheWidth: (size * 3).round(), placeholder: (_, __) => SizedBox(width: size, height: size), errorWidget: (_, __, ___) => letters),
    );
  }
}

class _F1List extends ConsumerWidget {
  const _F1List();
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref.watch(f1CalendarProvider).when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => EmptyNote(text: 'Yarış takvimi yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(f1CalendarProvider)),
        data: (races) {
          final today = turkeyToday();
          DateTime? day(Map<String, dynamic> r) => DateTime.tryParse('${r['date'] ?? ''}');
          final next = [for (final r in races) if (!(day(r)?.isBefore(today) ?? false)) r];
          final past = [for (final r in races) if (day(r)?.isBefore(today) ?? false) r].reversed.toList();
          final t = Theme.of(context).textTheme;
          Widget row(Map<String, dynamic> r) {
            final d = day(r);
            final start = DateTime.tryParse('${r['date'] ?? ''}T${r['time'] ?? ''}');
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Row(children: [
                SizedBox(width: 62, child: d == null ? null : Text('${d.day} ${monthsShort[d.month - 1]}', style: t.titleSmall)),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${r['raceName'] ?? ''}', style: t.titleMedium),
                    Text('${r['Circuit']?['circuitName'] ?? ''}', style: t.bodySmall),
                  ]),
                ),
                if (start != null) Text(clockLabel(start), style: t.titleSmall),
              ]),
            );
          }

          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(f1CalendarProvider),
            child: ListView(physics: const AlwaysScrollableScrollPhysics(), children: [
              if (next.isNotEmpty) const _GroupTitle('Sıradaki yarışlar'),
              for (final r in next) ...[row(r), const Divider()],
              if (past.isNotEmpty) const _GroupTitle('Geçen yarışlar'),
              for (final r in past) ...[row(r), const Divider()],
              if (races.isEmpty) const Padding(padding: EdgeInsets.all(40), child: Text('Yeni sezon takvimi henüz açıklanmadı.', textAlign: TextAlign.center)),
              const SizedBox(height: 24),
            ]),
          );
        },
      );
}
