import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../teams/team_screen.dart' show teamLocation;
import '../../core/design/bb.dart';
import '../../core/social/share_sheet.dart' show appDownloadUrl;
import '../../providers/app_settings_provider.dart';
import '../../services/free_sports_api.dart';
import 'live_scores_screen.dart';
import 'match_data.dart';

/// Tek maç: skor, olaylar, istatistik, kadrolar, puan durumu.
class MatchScreen extends ConsumerStatefulWidget {
  const MatchScreen({super.key, required this.sport, required this.league, required this.id, this.event});
  final String sport, league, id;
  final EspnEvent? event;
  @override
  ConsumerState<MatchScreen> createState() => _MatchScreenState();
}

class _MatchScreenState extends ConsumerState<MatchScreen> {
  Timer? _timer;
  bool _reveal = false;
  late EspnEvent _event = widget.event ??
      FreeSportsApi.known(widget.id) ??
      EspnEvent(id: widget.id, name: '', shortName: '', home: '', away: '', homeScore: '', awayScore: '', status: '', live: false, league: widget.league, competition: FreeSportsApi.footballCompetitions.where((c) => c.slug == widget.league).firstOrNull?.label ?? widget.league.toUpperCase());

  MatchKey get _key => (sport: widget.sport, league: widget.league, id: widget.id);
  bool get _soccer => widget.sport == 'soccer';

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!mounted || _event.completed || !TickerMode.of(context)) return;
      final d = _event.date;
      if (_event.live || (d != null && DateTime.now().toUtc().isAfter(d.toUtc().subtract(const Duration(minutes: 5))))) ref.invalidate(matchSummaryProvider(_key));
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(matchSummaryProvider(_key));
    final data = async.valueOrNull ?? const <String, dynamic>{};
    if (_event.home.isEmpty) _event = FreeSportsApi.known(widget.id) ?? _event;
    final e = _event = FreeSportsApi.latest(refreshEvent(data, _event));
    final spoiler = ref.watch(appSettingsProvider.select((s) => s.spoilerMode)) && !_reveal && (e.live || e.completed);
    final stats = parseStats(data, e, sport: widget.sport);
    final moments = parseMoments(data, e);
    final lineups = parseLineups(data, e);
    final tabs = <(String, Widget)>[
      ('Olaylar', _Moments(event: e, moments: moments)),
      ('İstatistik', _Stats(event: e, stats: stats)),
      if (_soccer || lineups.isNotEmpty) ('Kadrolar', _Lineups(lineups: lineups)),
      if (_soccer && widget.league != FreeSportsApi.extraLeague && !widget.id.startsWith('tsdb-')) ('Puan durumu', _Standings(league: widget.league, event: e)),
    ];
    Widget wait(Widget child) => async.isLoading && data.isEmpty
        ? const Center(child: CircularProgressIndicator())
        : async.hasError && data.isEmpty
            ? EmptyNote(text: 'Maç bilgisi alınamadı. Bağlantını kontrol et.', action: 'Tekrar dene', onAction: () => ref.invalidate(matchSummaryProvider(_key)))
            : RefreshIndicator(onRefresh: () async => ref.invalidate(matchSummaryProvider(_key)), child: child);

    return DefaultTabController(
      length: tabs.length,
      initialIndex: e.live || e.completed ? 1 : 0,
      child: Scaffold(
        body: Column(children: [
          _Header(event: e, hidden: spoiler, onReveal: () => setState(() => _reveal = true)),
          Builder(builder: (context) {
            final wide = MediaQuery.sizeOf(context).width / tabs.length > 105;
            return TabBar(
              isScrollable: !wide,
              tabAlignment: wide ? TabAlignment.fill : TabAlignment.start,
              labelPadding: EdgeInsets.symmetric(horizontal: wide ? 4 : 13),
              tabs: [for (final t in tabs) Tab(height: 48, text: t.$1)],
            );
          }),
          Expanded(
            child: spoiler
                ? EmptyNote(text: 'Skorları gizlemeyi seçtin. Bu maçın sonucunu görmek ister misin?', action: 'Skoru göster', onAction: () => setState(() => _reveal = true))
                : TabBarView(children: [for (final t in tabs) t.$1 == 'Puan durumu' ? t.$2 : wait(t.$2)]),
          ),
        ]),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: FilledButton(
              style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              onPressed: () => context.push('/match-room/${Uri.encodeComponent(e.id)}?title=${Uri.encodeQueryComponent('${e.home} – ${e.away}')}'),
              child: const Text('Maç sohbetine katıl'),
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.event, required this.hidden, required this.onReveal});
  final EspnEvent event;
  final bool hidden;
  final VoidCallback onReveal;

  @override
  Widget build(BuildContext context) {
    final e = event;
    final c = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = dark ? Palet.nightCard : Palet.cream, fg = dark ? Palet.nightText : Palet.navy;
    final started = e.started;
    final round = trRound(e.round);
    final title = [e.competition, round].where((x) => x.isNotEmpty).join(', ');

    Widget team(String name, String logo, String role) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: name.isEmpty ? null : () => context.push(teamLocation(name, logo: logo)),
            child: Column(children: [
            TeamLogo(name: name, url: logo, size: 56),
            const SizedBox(height: 8),
            Text(name.isEmpty ? 'Belli değil' : name, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: display(20, color: fg, height: 1.05)),
            const SizedBox(height: 2),
            Text(role, style: TextStyle(fontSize: 14, color: fg.withValues(alpha: .85))),
          ])),
        );

    return ColoredBox(
      color: bg,
      child: SafeArea(
        bottom: false,
        child: Column(children: [
          Row(children: [
            IconButton(tooltip: 'Geri', onPressed: () => Navigator.canPop(context) ? Navigator.pop(context) : context.go('/home'), icon: Icon(Icons.arrow_back_ios_new_rounded, size: 22, color: fg)),
            Expanded(child: Text(title, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: fg))),
            IconButton(
              tooltip: 'Paylaş',
              onPressed: () => Share.share(started && !hidden ? '${e.home} ${e.homeScore} – ${e.awayScore} ${e.away} (${matchClock(e, long: true)})\nBASEBALL: $appDownloadUrl' : '${e.home} – ${e.away}, ${fullDate(e.date)}\nBASEBALL: $appDownloadUrl'),
              icon: Icon(Icons.ios_share_rounded, color: fg),
            ),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              team(e.home, e.homeLogo, 'Ev sahibi'),
              SizedBox(
                width: 132,
                child: Column(children: [
                  Semantics(
                    label: hidden ? 'Skor gizli' : started ? 'Skor ${e.homeScore}, ${e.awayScore}' : 'Başlama saati ${clockLabel(e.date)}',
                    excludeSemantics: true,
                    child: FittedBox(
                      child: hidden
                          ? TextButton(onPressed: onReveal, child: const Text('Skoru göster'))
                          : Text(started ? '${e.homeScore.isEmpty ? '0' : e.homeScore} – ${e.awayScore.isEmpty ? '0' : e.awayScore}' : clockLabel(e.date), style: display(started ? 58 : 46, color: fg, height: 1)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(color: e.live ? Palet.red : fg.withValues(alpha: .1), borderRadius: BorderRadius.circular(8)),
                    child: Text(started || e.off ? matchClock(e, long: true) : dayLabel(e.date), textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: e.live ? Colors.white : fg)),
                  ),
                ]),
              ),
              team(e.away, e.awayLogo, 'Deplasman'),
            ]),
          ),
          const StitchLine(),
          ColoredBox(color: c.surface, child: const SizedBox(width: double.infinity)),
        ]),
      ),
    );
  }
}

class _Scroll extends StatelessWidget {
  const _Scroll({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 14, 16, 24), children: children);
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => _Scroll(children: [Padding(padding: const EdgeInsets.fromLTRB(16, 48, 16, 16), child: Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge))]);
}

class _Moments extends StatelessWidget {
  const _Moments({required this.event, required this.moments});
  final EspnEvent event;
  final List<MatchMoment> moments;

  static const _icons = {
    MatchEventKind.goal: Icons.sports_soccer_rounded,
    MatchEventKind.ownGoal: Icons.sports_soccer_rounded,
    MatchEventKind.penalty: Icons.sports_soccer_rounded,
    MatchEventKind.missedPenalty: Icons.do_not_disturb_alt_rounded,
    MatchEventKind.substitution: Icons.swap_vert_rounded,
    MatchEventKind.video: Icons.videocam_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;
    if (moments.isEmpty) {
      return _Note(!event.live && !event.completed ? 'Maç ${fullDate(event.date)} saatinde başlayacak.${event.venue.isEmpty ? '' : '\n${event.venue}'}\n\nGoller ve kartlar burada görünecek.' : 'Bu maç için olay bilgisi paylaşılmıyor.');
    }
    Widget mark(MatchMoment m) => m.kind == MatchEventKind.yellow || m.kind == MatchEventKind.red
        ? Container(width: 13, height: 18, decoration: BoxDecoration(color: m.kind == MatchEventKind.red ? Palet.red : const Color(0xFFF2B705), borderRadius: BorderRadius.circular(3)))
        : Icon(_icons[m.kind], size: 20, color: c.onSurface);

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
      itemCount: moments.length,
      itemBuilder: (_, i) {
        final m = moments[i];
        if (m.kind == MatchEventKind.info || m.home == null) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(children: [
              const Expanded(child: Divider()),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(m.title, style: t.labelMedium?.copyWith(color: c.onSurfaceVariant))),
              const Expanded(child: Divider()),
            ]),
          );
        }
        final home = m.home!;
        final text = Column(crossAxisAlignment: home ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
          Text(m.title, textAlign: home ? TextAlign.end : TextAlign.start, style: t.titleSmall),
          if (m.detail.isNotEmpty) Text(m.detail, textAlign: home ? TextAlign.end : TextAlign.start, style: t.bodySmall),
        ]);
        final content = Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: home ? [Expanded(child: text), const SizedBox(width: 9), mark(m)] : [mark(m), const SizedBox(width: 9), Expanded(child: text)]));
        final middle = SizedBox(
          width: 72,
          child: Column(children: [
            Text(m.minute, style: t.labelMedium?.copyWith(color: c.onSurfaceVariant)),
            if (m.score.isNotEmpty) Text(m.score, style: display(22, color: c.onSurface)),
          ]),
        );
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: home ? [content, middle, const Expanded(child: SizedBox())] : [const Expanded(child: SizedBox()), middle, content]),
        );
      },
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats({required this.event, required this.stats});
  final EspnEvent event;
  final List<MatchStat> stats;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    if (stats.isEmpty) return _Note(!event.live && !event.completed ? 'İstatistikler maç başlayınca burada görünecek.' : 'Bu maç için istatistik paylaşılmıyor.');
    final other = Theme.of(context).brightness == Brightness.dark ? const Color(0xFF6E9BC9) : const Color(0xFF7FA3CC);
    return _Scroll(children: [
      Row(children: [
        Expanded(child: _TeamKey(color: c.primary, name: event.home, end: false)),
        const SizedBox(width: 12),
        Expanded(child: _TeamKey(color: other, name: event.away, end: true)),
      ]),
      const SizedBox(height: 12),
      for (final s in stats)
        Semantics(
          label: '${s.label}: ${event.home} ${s.home}, ${event.away} ${s.away}',
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(children: [
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                ConstrainedBox(constraints: const BoxConstraints(minWidth: 62), child: Text(s.home, style: display(24, color: c.onSurface))),
                Expanded(child: Text(s.label, textAlign: TextAlign.center, style: t.bodyLarge?.copyWith(height: 1.2))),
                ConstrainedBox(constraints: const BoxConstraints(minWidth: 62), child: Text(s.away, textAlign: TextAlign.end, style: display(24, color: c.onSurface))),
              ]),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(flex: (s.homeShare * 1000).round().clamp(1, 999), child: _Bar(c.primary)),
                const SizedBox(width: 5),
                Expanded(flex: ((1 - s.homeShare) * 1000).round().clamp(1, 999), child: _Bar(other)),
              ]),
            ]),
          ),
        ),
    ]);
  }
}

class _Bar extends StatelessWidget {
  const _Bar(this.color);
  final Color color;
  @override
  Widget build(BuildContext context) => Container(height: 7, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)));
}

class _TeamKey extends StatelessWidget {
  const _TeamKey({required this.color, required this.name, required this.end});
  final Color color;
  final String name;
  final bool end;
  @override
  Widget build(BuildContext context) {
    final dot = Container(width: 12, height: 12, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)));
    final text = Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelMedium));
    return Row(mainAxisAlignment: end ? MainAxisAlignment.end : MainAxisAlignment.start, children: end ? [text, const SizedBox(width: 7), dot] : [dot, const SizedBox(width: 7), text]);
  }
}

class _Lineups extends StatefulWidget {
  const _Lineups({required this.lineups});
  final List<Lineup> lineups;
  @override
  State<_Lineups> createState() => _LineupsState();
}

class _LineupsState extends State<_Lineups> {
  int _i = 0;
  @override
  Widget build(BuildContext context) {
    final all = widget.lineups;
    if (all.isEmpty) return const _Note('Kadrolar maça yaklaşık bir saat kala açıklanır.');
    final t = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;
    final l = all[_i.clamp(0, all.length - 1)];
    Widget player(Player p) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            SizedBox(width: 36, child: Text(p.number, style: display(20, color: c.onSurfaceVariant))),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.name, style: t.titleSmall),
                if (p.position.isNotEmpty || p.out.isNotEmpty) Text(p.out.isNotEmpty ? 'Çıkan: ${p.out}' : p.position, style: t.bodySmall),
              ]),
            ),
            for (var g = 0; g < p.goals; g++) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.sports_soccer_rounded, size: 18)),
            if (p.yellow) Container(margin: const EdgeInsets.only(left: 6), width: 11, height: 15, decoration: BoxDecoration(color: const Color(0xFFF2B705), borderRadius: BorderRadius.circular(2.5))),
            if (p.red) Container(margin: const EdgeInsets.only(left: 6), width: 11, height: 15, decoration: BoxDecoration(color: Palet.red, borderRadius: BorderRadius.circular(2.5))),
          ]),
        );
    final starters = [for (final p in l.players) if (p.starter) p], bench = [for (final p in l.players) if (!p.starter) p];
    return _Scroll(children: [
      if (all.length > 1)
        SegmentedButton<int>(
          showSelectedIcon: false,
          segments: [for (var i = 0; i < all.length; i++) ButtonSegment(value: i, label: Text(all[i].team, maxLines: 1, overflow: TextOverflow.ellipsis))],
          selected: {_i},
          onSelectionChanged: (v) => setState(() => _i = v.first),
        ),
      const SizedBox(height: 14),
      Text(l.formation.isEmpty ? 'İlk 11' : 'İlk 11, ${l.formation}', style: t.titleLarge),
      for (final p in starters) player(p),
      if (bench.isNotEmpty) ...[const SizedBox(height: 16), Text('Yedekler', style: t.titleLarge), for (final p in bench) player(p)],
    ]);
  }
}

class _Standings extends ConsumerWidget {
  const _Standings({required this.league, required this.event});
  final String league;
  final EspnEvent event;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref.watch(standingsProvider(league)).when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => EmptyNote(text: 'Puan durumu yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(standingsProvider(league))),
        data: (d) {
          final groups = parseStandings(d);
          if (groups.isEmpty) return const _Note('Bu turnuvada puan durumu yok.');
          final c = Theme.of(context).colorScheme;
          final t = Theme.of(context).textTheme;
          Widget cell(String v, {double w = 30, bool bold = false, Color? color}) => SizedBox(width: w, child: Text(v, textAlign: TextAlign.center, maxLines: 1, style: t.bodyMedium?.copyWith(fontWeight: bold ? FontWeight.w700 : FontWeight.w400, color: color)));
          Widget line(List<Widget> cells, {Color? color, Widget? team}) => Container(
                color: color,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                child: Row(children: [cells.first, const SizedBox(width: 6), Expanded(child: team ?? const SizedBox()), ...cells.skip(1)]),
              );
          return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            for (final g in groups) ...[
              if (groups.length > 1) _GroupName(g.name),
              line([for (final (x, w) in [('', 26.0), ('O', 30.0), ('G', 28.0), ('B', 28.0), ('M', 28.0), ('AV', 38.0), ('P', 34.0)]) cell(x, w: w, bold: true, color: c.onSurfaceVariant)], team: Text('Takım', style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w700, color: c.onSurfaceVariant))),
              const Divider(),
              for (final r in g.rows)
                line(
                  [cell('${r.rank}', w: 26), cell(r.played), cell(r.wins, w: 28), cell(r.draws, w: 28), cell(r.losses, w: 28), cell(r.diff, w: 38), cell(r.points, w: 34, bold: true)],
                  color: teamKey(r.team) == teamKey(event.home) || teamKey(r.team) == teamKey(event.away) ? c.primaryContainer : null,
                  team: Text(r.team, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
                ),
            ],
            Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 0), child: Text('O: oynanan, G: galibiyet, B: beraberlik, M: mağlubiyet, AV: averaj, P: puan', style: t.bodySmall)),
          ]);
        },
      );
}

class _GroupName extends StatelessWidget {
  const _GroupName(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 6), child: Text(text, style: Theme.of(context).textTheme.titleLarge));
}
