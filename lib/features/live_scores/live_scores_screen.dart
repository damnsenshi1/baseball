import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../services/free_sports_api.dart';
import '../../providers/app_settings_provider.dart';
import '../../providers/user_provider.dart';
import '../v23/v23_social_repository.dart';


String _teamKey(String value) => value.trim().toLowerCase();

bool _favoriteNameMatches(Iterable<String> favorites, String team) {
  final key = _teamKey(team);
  if (key.isEmpty) return false;
  return favorites.any((x) => _teamKey(x) == key);
}

Future<void> _setFavoriteTeam(WidgetRef ref, String team, bool enabled) async {
  final clean = team.trim();
  if (clean.isEmpty) return;
  await ref.read(userProfileProvider.notifier).setTeamFavorite(clean, enabled);
}

class _SportTab {
  const _SportTab(this.label, this.icon, this.sport, this.league);
  final String label;
  final IconData icon;
  final String sport;
  final String league;
}

const _tabs = [
  _SportTab('NBA', Icons.sports_basketball, 'basketball', 'nba'),
  _SportTab('MLB', Icons.sports_baseball, 'baseball', 'mlb'),
  _SportTab('NFL', Icons.sports_football, 'football', 'nfl'),
  _SportTab('NHL', Icons.sports_hockey, 'hockey', 'nhl'),
  _SportTab('Voleybol', Icons.sports_volleyball, 'tsdb', 'Volleyball'),
  _SportTab('Tenis', Icons.sports_tennis, 'tsdb', 'Tennis'),
];

DateTime _trToday() {
  final tr = DateTime.now().toUtc().add(const Duration(hours: 3));
  return DateTime(tr.year, tr.month, tr.day);
}

String _dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime _fromDateKey(String key) {
  final p = key.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

final footballDateProvider =
    FutureProvider.family<List<EspnEvent>, String>((ref, key) {
  return FreeSportsApi.footballForDate(_fromDateKey(key));
});

// Compatibility provider used by the Home live pulse strip.
final footballDayProvider =
    FutureProvider.family<List<EspnEvent>, int>((ref, dayOffset) {
  return FreeSportsApi.footballForDate(
    _trToday().add(Duration(days: dayOffset)),
  );
});

final sportDateProvider =
    FutureProvider.family<List<EspnEvent>, String>((ref, key) {
  final p = key.split('|');
  final day=_fromDateKey(p[2]);
  if(p[0]=='tsdb'){
    return FreeSportsApi.sportsDbDay(p[1],day,competitionLabel:p.length>3?p[3]:'');
  }
  return FreeSportsApi.scoreboard(
    p[0],
    p[1],
    date: day,
    competitionLabel: p.length > 3 ? p[3] : '',
  );
});

final sportWindowProvider =
    FutureProvider.family<List<EspnEvent>, String>((ref, key) {
  final p=key.split('|');
  final from=_fromDateKey(p[2]).add(const Duration(days: 1));
  // NBA/NHL yaz arasında uzun süre maçsız kalabildiği için 120 günlük pencere.
  final to=from.add(const Duration(days: 120));
  if(p[0]=='tsdb'){
    // Ücretsiz TSDB günlük uç noktası geniş aralık sorgulamıyor. Yakın 14 günü
    // tarayıp ilk bulunan programı gösteriyoruz; boş sezonda gereksiz istek yok.
    return Future.wait(List.generate(14,(i)=>FreeSportsApi.sportsDbDay(p[1],from.add(Duration(days:i)),competitionLabel:p.length>3?p[3]:'')))
      .then((groups)=>groups.expand((x)=>x).toList());
  }
  return FreeSportsApi.scoreboardRange(
    p[0],p[1],from:from,to:to,competitionLabel:p.length>3?p[3]:'',
  );
});

final f1CalendarProvider = FutureProvider<List<Map<String, dynamic>>>(
  (ref) => FreeSportsApi.f1Calendar(),
);

int _preferredLiveIndex(List<Map<String, dynamic>> followed) {
  final sports = followed
      .where((x) => (x['entity_type'] ?? '').toString() == 'sport')
      .map((x) => '${x['entity_key'] ?? ''} ${x['label'] ?? ''}'.toLowerCase())
      .toList();
  bool has(String q) => sports.any((x) => x.contains(q));
  if (has('basket') || has('nba')) return 1;
  if (has('baseball') || has('mlb')) return 2;
  if (has('american football') || has('nfl')) return 3;
  if (has('hockey') || has('nhl')) return 4;
  if (has('f1') || has('formula') || has('motor')) return 5;
  return 0;
}

class LiveScoresScreen extends ConsumerStatefulWidget {
  const LiveScoresScreen({super.key, this.embedded = false});
  final bool embedded;

  @override
  ConsumerState<LiveScoresScreen> createState() => _LiveScoresState();
}

class _LiveScoresState extends ConsumerState<LiveScoresScreen> {
  Timer? _timer;
  DateTime updated = DateTime.now();
  int _pollTick = 0;

  void _refreshAll() {
    ref.invalidate(footballDateProvider);
    ref.invalidate(sportDateProvider);
    ref.invalidate(f1CalendarProvider);
    if (mounted) setState(() => updated = DateTime.now());
  }

  void _poll() {
    _pollTick++;
    final saver = ref.read(appSettingsProvider).dataSaver;
    if (saver && _pollTick % 3 != 0) return;
    _refreshAll();
  }

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final followed = ref.watch(followedEntitiesProvider).valueOrNull ??
        const <Map<String, dynamic>>[];
    final profile = ref.watch(userProfileProvider);
    final dataSaver = ref.watch(appSettingsProvider.select((s) => s.dataSaver));
    final preferredIndex = _preferredLiveIndex(followed);
    final sportLabels = followed
        .where((x) => (x['entity_type'] ?? '').toString() == 'sport')
        .map((x) => (x['label'] ?? '').toString())
        .where((x) => x.isNotEmpty)
        .toList();
    final followedSport = sportLabels.isEmpty ? null : sportLabels.first;

    final tabs = TabBar(
      isScrollable: true,
      tabs: [
        const Tab(icon: Icon(Icons.sports_soccer), text: 'Futbol'),
        for (final t in _tabs) Tab(icon: Icon(t.icon), text: t.label),
        const Tab(icon: Icon(Icons.sports_motorsports), text: 'F1'),
      ],
    );
    final body = TabBarView(
      children: [
        _FootballCenter(followed: followed),
        for (final t in _tabs)
          _ScoreboardList(
            sport: t.sport,
            league: t.league,
            label: t.label,
            followed: followed,
          ),
        const _F1List(),
      ],
    );

    return DefaultTabController(
      key: ValueKey('live-focus-$preferredIndex'),
      length: _tabs.length + 2,
      initialIndex: preferredIndex,
      child: widget.embedded
          ? Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                child: Row(children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Canlı Merkez',
                            style: TextStyle(
                                fontSize: 26, fontWeight: FontWeight.w900)),
                        Text(
                          followedSport == null
                              ? 'Gerçek maç programı • tarih ve lig seçilebilir'
                              : 'Sana göre • $followedSport',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => context.push('/favorites'),
                    icon: const Icon(Icons.star_rounded, size: 19),
                    label: Text(profile.favoriteTeams.isEmpty
                        ? 'Takım Ekle'
                        : 'Takımlarım (${profile.favoriteTeams.length})'),
                  ),
                  IconButton(
                    onPressed: () => context.push('/broadcast-room'),
                    icon: const Icon(Icons.live_tv_rounded),
                    tooltip: 'Yayın Odası',
                  ),
                  IconButton(
                    onPressed: _refreshAll,
                    icon: const Icon(Icons.refresh_rounded),
                    tooltip: 'Şimdi yenile',
                  ),
                ]),
              ),
              tabs,
              Expanded(child: body),
            ])
          : Scaffold(
              appBar: AppBar(
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Canlı Merkez',
                        style: TextStyle(fontWeight: FontWeight.w900)),
                    Text(
                      followedSport == null
                          ? '${dataSaver ? '60' : '20'} sn canlı yenileme • tarih ve lig seçilebilir'
                          : 'Sana göre: $followedSport',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                ),
                actions: [
                  IconButton(
                    onPressed: () => context.push('/favorites'),
                    icon: Icon(profile.favoriteTeams.isEmpty ? Icons.star_outline_rounded : Icons.star_rounded),
                    tooltip: profile.favoriteTeams.isEmpty ? 'Favori takım ekle' : 'Favori Takımlarım',
                  ),
                  IconButton(
                    onPressed: () => context.push('/broadcast-room'),
                    icon: const Icon(Icons.live_tv_rounded),
                    tooltip: 'Yayın Odası',
                  ),
                  IconButton(
                    onPressed: _refreshAll,
                    icon: const Icon(Icons.refresh_rounded),
                    tooltip: 'Şimdi yenile',
                  ),
                ],
                bottom: tabs,
              ),
              body: body,
            ),
    );
  }
}

class _DateStrip extends StatelessWidget {
  const _DateStrip({required this.value, required this.onChanged});
  final DateTime value;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final today = _trToday();
    final days = List.generate(9, (i) => today.add(Duration(days: i - 3)));
    final months = const [
      'Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz',
      'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara'
    ];
    String label(DateTime d) => '${d.day} ${months[d.month - 1]}';

    return SizedBox(
      height: 54,
      child: Row(children: [
        Expanded(
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(left: 14, right: 8, top: 5, bottom: 5),
            itemCount: days.length,
            separatorBuilder: (_, __) => const SizedBox(width: 7),
            itemBuilder: (_, i) {
              final d = days[i];
              final selected = _dateKey(d) == _dateKey(value);
              return ChoiceChip(
                selected: selected,
                label: Text(label(d)),
                onSelected: (_) => onChanged(d),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(right: 10),
          child: IconButton.filledTonal(
            tooltip: 'Tarih seç',
            icon: const Icon(Icons.calendar_month_rounded),
            onPressed: () async {
              final picked = await showDatePicker(
                context: context,
                firstDate: DateTime(today.year - 1),
                lastDate: DateTime(today.year + 2),
                initialDate: value,
              );
              if (picked != null) {
                onChanged(picked);
              }
            },
          ),
        ),
      ]),
    );
  }
}

class _FootballCenter extends ConsumerStatefulWidget {
  const _FootballCenter({required this.followed});
  final List<Map<String, dynamic>> followed;

  @override
  ConsumerState<_FootballCenter> createState() => _FootballCenterState();
}

class _FootballCenterState extends ConsumerState<_FootballCenter> {
  DateTime date = _trToday();
  bool liveOnly = false;
  bool favoritesOnly = false;
  final Set<String> selectedLeagues = {};

  Set<String> _favoriteLabels() {
    return ref.read(userProfileProvider).favoriteTeams
        .map((x) => x.toLowerCase().trim())
        .where((x) => x.length > 1)
        .toSet();
  }

  bool _isFavorite(EspnEvent e) {
    final labels = _favoriteLabels();
    if (labels.isEmpty) return false;
    final home = e.home.toLowerCase().trim();
    final away = e.away.toLowerCase().trim();
    return labels.any((x) => x == home || x == away);
  }

  Future<void> _pickLeagues() async {
    final draft = <String>{...selectedLeagues};
    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(
        builder: (context, setSheet) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .72,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 12, 8),
                child: Row(children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Lig ve turnuvalar',
                            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                        Text('Birden fazla seçebilirsin.'),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => setSheet(draft.clear),
                    child: const Text('Tümünü göster'),
                  ),
                ]),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: FreeSportsApi.footballCompetitions.length,
                  itemBuilder: (_, i) {
                    final c = FreeSportsApi.footballCompetitions[i];
                    return CheckboxListTile(
                      value: draft.contains(c.slug),
                      title: Text(c.label, style: const TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: Text(c.region),
                      onChanged: (v) => setSheet(() {
                        if (v == true) {
                          draft.add(c.slug);
                        } else {
                          draft.remove(c.slug);
                        }
                      }),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(sheet, draft),
                    child: Text(draft.isEmpty ? 'Tüm ligleri göster' : '${draft.length} ligi uygula'),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        selectedLeagues
          ..clear()
          ..addAll(result);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(footballDateProvider(_dateKey(date)));
    final favoriteTeams = ref.watch(userProfileProvider).favoriteTeams;
    return Column(children: [
      _DateStrip(value: date, onChanged: (v) => setState(() => date = v)),
      SizedBox(
        height: 48,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          children: [
            FilterChip(
              avatar: const Icon(Icons.sensors_rounded, size: 18),
              label: const Text('Canlı'),
              selected: liveOnly,
              onSelected: (v) => setState(() => liveOnly = v),
            ),
            const SizedBox(width: 8),
            FilterChip(
              avatar: Icon(
                favoritesOnly ? Icons.star_rounded : Icons.star_outline_rounded,
                size: 18,
              ),
              label: Text(favoriteTeams.isEmpty
                  ? 'Favoriler'
                  : 'Favoriler (${favoriteTeams.length})'),
              selected: favoritesOnly,
              onSelected: (v) {
                if (v && favoriteTeams.isEmpty && _favoriteLabels().isEmpty) {
                  context.push('/favorites');
                  return;
                }
                setState(() => favoritesOnly = v);
              },
            ),
            const SizedBox(width: 8),
            ActionChip(
              avatar: const Icon(Icons.add_circle_outline_rounded, size: 18),
              label: const Text('Takım ekle'),
              onPressed: () => context.push('/favorites'),
            ),
            const SizedBox(width: 8),
            ActionChip(
              avatar: const Icon(Icons.emoji_events_outlined, size: 18),
              label: Text(selectedLeagues.isEmpty ? 'Ligler' : 'Ligler (${selectedLeagues.length})'),
              onPressed: _pickLeagues,
            ),
          ],
        ),
      ),
      Expanded(
        child: async.when(
          loading: () => ListView.separated(
            padding: const EdgeInsets.all(14),
            itemCount: 7,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (_, __) => const _ScoreSkeleton(),
          ),
          error: (e, _) => RefreshIndicator(
            onRefresh: () async => ref.invalidate(footballDateProvider(_dateKey(date))),
            child: ListView(children: [
              const SizedBox(height: 150),
              const Icon(Icons.cloud_off_outlined, size: 48),
              const SizedBox(height: 10),
              Center(child: Text('Futbol programı alınamadı: $e', textAlign: TextAlign.center)),
            ]),
          ),
          data: (all) {
            var events = all.where((e) {
              if (liveOnly && !e.live) return false;
              if (favoritesOnly && !_isFavorite(e)) return false;
              if (selectedLeagues.isNotEmpty && !selectedLeagues.contains(e.league)) return false;
              return true;
            }).toList();
            if (events.isEmpty) {
              return RefreshIndicator(
                onRefresh: () async => ref.invalidate(footballDateProvider(_dateKey(date))),
                child: ListView(children: [
                  const SizedBox(height: 145),
                  const Icon(Icons.event_busy_outlined, size: 48),
                  const SizedBox(height: 10),
                  Center(
                    child: Text(
                      favoritesOnly
                          ? 'Favori takımlarının bu tarihte maçı görünmüyor.'
                          : 'Bu tarih ve filtrelerde maç bulunamadı.',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (favoritesOnly) ...[
                    const SizedBox(height: 12),
                    Center(
                      child: FilledButton.icon(
                        onPressed: () => context.push('/favorites'),
                        icon: const Icon(Icons.star_rounded),
                        label: const Text('Favori Takımları Yönet'),
                      ),
                    ),
                  ],
                ]),
              );
            }
            return RefreshIndicator(
              onRefresh: () async => ref.invalidate(footballDateProvider(_dateKey(date))),
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 28),
                itemCount: events.length,
                itemBuilder: (_, i) {
                  final e = events[i];
                  final showHeader = i == 0 || events[i - 1].competition != e.competition;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (showHeader)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 12, 4, 7),
                          child: Row(children: [
                            Expanded(
                              child: Text(
                                e.competition.isEmpty ? e.league : e.competition,
                                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                              ),
                            ),
                            if (e.round.isNotEmpty)
                              Flexible(
                                child: Text(
                                  _trRound(e.round),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              ),
                          ]),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 9),
                        child: _ScoreCard(
                          event: e,
                          sport: 'soccer',
                          label: e.competition.isEmpty ? 'Futbol' : e.competition,
                        ),
                      ),
                    ],
                  );
                },
              ),
            );
          },
        ),
      ),
    ]);
  }
}

class _ScoreboardList extends ConsumerStatefulWidget {
  const _ScoreboardList({
    required this.sport,
    required this.league,
    required this.label,
    required this.followed,
  });
  final String sport, league, label;
  final List<Map<String, dynamic>> followed;

  @override
  ConsumerState<_ScoreboardList> createState() => _ScoreboardListState();
}

class _ScoreboardListState extends ConsumerState<_ScoreboardList> {
  DateTime date = _trToday();
  bool liveOnly = false;

  @override
  Widget build(BuildContext context) {
    final key = '${widget.sport}|${widget.league}|${_dateKey(date)}|${widget.label}';
    final data = ref.watch(sportDateProvider(key));
    return Column(children: [
      _DateStrip(value: date, onChanged: (v) => setState(() => date = v)),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
        child: Align(
          alignment: Alignment.centerLeft,
          child: FilterChip(
            avatar: const Icon(Icons.sensors_rounded, size: 18),
            label: const Text('Sadece canlı'),
            selected: liveOnly,
            onSelected: (v) => setState(() => liveOnly = v),
          ),
        ),
      ),
      Expanded(
        child: data.when(
          loading: () => ListView.separated(
            padding: const EdgeInsets.all(14),
            itemCount: 6,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (_, __) => const _ScoreSkeleton(),
          ),
          error: (e, _) => RefreshIndicator(
            onRefresh: () async => ref.invalidate(sportDateProvider(key)),
            child: ListView(children: [
              const SizedBox(height: 140),
              const Icon(Icons.cloud_off_outlined, size: 48),
              const SizedBox(height: 10),
              const Center(
                child: Text('Skor akışı şu anda yenilenemiyor.',
                    style: TextStyle(fontWeight: FontWeight.w900)),
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text('$e', textAlign: TextAlign.center, maxLines: 4),
              ),
            ]),
          ),
          data: (raw) {
            final events = liveOnly ? raw.where((e) => e.live).toList() : raw;
            if (events.isEmpty) {
              final upcomingKey='${widget.sport}|${widget.league}|${_dateKey(date)}|${widget.label}';
              final upcoming=ref.watch(sportWindowProvider(upcomingKey));
              return upcoming.when(
                loading:()=>ListView(children:[
                  const SizedBox(height:120),
                  const Center(child:CircularProgressIndicator()),
                  const SizedBox(height:14),
                  Center(child:Text('${widget.label}: yakın takvim aranıyor…')),
                ]),
                error:(_,__)=>_EmptySportState(label:widget.label,onRefresh:(){ref.invalidate(sportDateProvider(key));ref.invalidate(sportWindowProvider(upcomingKey));}),
                data:(next){
                  if(next.isEmpty)return _EmptySportState(label:widget.label,onRefresh:(){ref.invalidate(sportDateProvider(key));ref.invalidate(sportWindowProvider(upcomingKey));},seasonBreak:true);
                  final visible=next.take(12).toList();
                  return RefreshIndicator(
                    onRefresh:()async{ref.invalidate(sportDateProvider(key));ref.invalidate(sportWindowProvider(upcomingKey));},
                    child:ListView(
                      padding:const EdgeInsets.fromLTRB(14,18,14,28),
                      children:[
                        Row(children:[
                          Icon(Icons.event_available_rounded,color:Theme.of(context).colorScheme.primary),
                          const SizedBox(width:8),
                          Expanded(child:Text('Bu tarihte maç yok • Yaklaşan ${widget.label}',style:const TextStyle(fontWeight:FontWeight.w900,fontSize:16))),
                        ]),
                        const SizedBox(height:6),
                        Text('Seçtiğin günde karşılaşma yok. En yakın programı aşağıda gösteriyoruz.',style:Theme.of(context).textTheme.bodySmall),
                        const SizedBox(height:14),
                        for(final e in visible) Padding(
                          padding:const EdgeInsets.only(bottom:10),
                          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                            Text(_fullDateLabel(e.date),style:Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight:FontWeight.w800)),
                            const SizedBox(height:5),
                            _ScoreCard(event:e,sport:widget.sport,label:widget.label),
                          ]),
                        ),
                      ],
                    ),
                  );
                },
              );
            }
            return RefreshIndicator(
              onRefresh: () async => ref.invalidate(sportDateProvider(key)),
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
                itemCount: events.length,
                itemBuilder: (_, i) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _ScoreCard(event: events[i], sport: widget.sport, label: widget.label),
                ),
              ),
            );
          },
        ),
      ),
    ]);
  }
}

class _ScoreCard extends ConsumerWidget {
  const _ScoreCard({required this.event, required this.sport, required this.label});
  final EspnEvent event;
  final String sport, label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spoiler = ref.watch(appSettingsProvider).spoilerMode;
    final favorites = ref.watch(userProfileProvider).favoriteTeams;
    final awayFavorite = _favoriteNameMatches(favorites, event.away);
    final homeFavorite = _favoriteNameMatches(favorites, event.home);
    final cs = Theme.of(context).colorScheme;
    final statusColor = event.live ? Colors.redAccent : event.completed ? cs.onSurfaceVariant : cs.primary;
    final rightStatus = event.live
        ? _liveDetail(event)
        : event.completed
            ? (spoiler ? 'Sonuç gizli' : _trStatus(event.status))
            : _startLabel(event);
    return Material(
      color: cs.surfaceContainerLow,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _details(context, spoiler),
        child: Container(
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: statusColor, width: event.live ? 4 : 2)),
          ),
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Column(children: [
            Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  event.live ? '● CANLI' : event.completed ? 'BİTTİ' : _startLabel(event),
                  style: TextStyle(color: statusColor, fontSize: 10.5, fontWeight: FontWeight.w900),
                ),
              ),
              const Spacer(),
              Flexible(
                child: Text(
                  rightStatus,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ]),
            const SizedBox(height: 13),
            Row(children: [
              Expanded(
                child: _TeamLine(
                  name: event.away,
                  logo: event.awayLogo,
                  away: true,
                  favorite: awayFavorite,
                  onFavorite: () async {
                    await _setFavoriteTeam(ref, event.away, !awayFavorite);
                  },
                ),
              ),
              _ScoreBox(
                away: event.awayScore,
                home: event.homeScore,
                started: event.live || event.completed,
                hidden: spoiler,
              ),
              Expanded(
                child: _TeamLine(
                  name: event.home,
                  logo: event.homeLogo,
                  away: false,
                  favorite: homeFavorite,
                  onFavorite: () async {
                    await _setFavoriteTeam(ref, event.home, !homeFavorite);
                  },
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  String _startLabel(EspnEvent e) {
    final d = e.date?.toUtc().add(const Duration(hours: 3));
    if (d == null) return 'YAKLAŞAN';
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  String _liveDetail(EspnEvent e) {
    final d = e.statusDetail.trim();
    if (d.isEmpty || d.toLowerCase().contains('progress')) return 'Devam ediyor';
    return d;
  }

  Future<void> _details(BuildContext context, bool spoiler) => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => _MatchDetailsSheet(event:event,sport:sport,label:label,spoiler:spoiler),
      );

}


class _EmptySportState extends StatelessWidget {
  const _EmptySportState({required this.label,required this.onRefresh,this.seasonBreak=false});
  final String label;final VoidCallback onRefresh;final bool seasonBreak;
  @override Widget build(BuildContext context)=>RefreshIndicator(
    onRefresh:()async=>onRefresh(),
    child:ListView(children:[
      const SizedBox(height:135),
      Icon(seasonBreak?Icons.nights_stay_outlined:Icons.event_busy_outlined,size:52),
      const SizedBox(height:12),
      Center(child:Text(seasonBreak?'$label şu anda sezon arasında olabilir.':'$label için bu tarihte maç yok.',style:const TextStyle(fontWeight:FontWeight.w900,fontSize:16),textAlign:TextAlign.center)),
      const SizedBox(height:7),
      Center(child:Padding(padding:const EdgeInsets.symmetric(horizontal:28),child:Text(seasonBreak?'Önümüzdeki 120 günde ESPN programı bulunamadı. Sezon takvimi açıldığında otomatik görünecek.':'Takvimden başka bir gün seçebilirsin.',textAlign:TextAlign.center,style:Theme.of(context).textTheme.bodySmall))),
    ]),
  );
}

String _fullDateLabel(DateTime? value){
  if(value==null)return 'Tarih bekleniyor';
  final d=value.toUtc().add(const Duration(hours:3));
  const months=['Ocak','Şubat','Mart','Nisan','Mayıs','Haziran','Temmuz','Ağustos','Eylül','Ekim','Kasım','Aralık'];
  return '${d.day} ${months[d.month-1]} • ${d.hour.toString().padLeft(2,'0')}:${d.minute.toString().padLeft(2,'0')}';
}

class _MatchDetailsSheet extends StatefulWidget{
  const _MatchDetailsSheet({required this.event,required this.sport,required this.label,required this.spoiler});
  final EspnEvent event;final String sport,label;final bool spoiler;
  @override State<_MatchDetailsSheet> createState()=>_MatchDetailsSheetState();
}
class _MatchDetailsSheetState extends State<_MatchDetailsSheet>{
  late final Future<Map<String,dynamic>> future=widget.event.id.startsWith('tsdb-')?Future.value(<String,dynamic>{}):FreeSportsApi.eventSummary(widget.sport,widget.event.league,widget.event.id);
  @override Widget build(BuildContext context){
    final e=widget.event;final cs=Theme.of(context).colorScheme;
    return FractionallySizedBox(heightFactor:.9,child:Column(children:[
      Padding(padding:const EdgeInsets.fromLTRB(18,0,18,10),child:Column(children:[
        Row(children:[Expanded(child:Text(widget.label,style:Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight:FontWeight.w900))),if(e.round.isNotEmpty)Flexible(child:Text(_trRound(e.round),textAlign:TextAlign.right,style:Theme.of(context).textTheme.labelMedium))]),
        const SizedBox(height:14),
        Row(children:[Expanded(child:_TeamLine(name:e.away,logo:e.awayLogo,away:true)),_ScoreBox(away:e.awayScore,home:e.homeScore,started:e.live||e.completed,hidden:widget.spoiler),Expanded(child:_TeamLine(name:e.home,logo:e.homeLogo,away:false))]),
        const SizedBox(height:12),
        Wrap(alignment:WrapAlignment.center,spacing:8,runSpacing:8,children:[
          _InfoPill(icon:e.live?Icons.sensors_rounded:Icons.schedule_rounded,text:e.live?'${_trStatus(e.status)} • ${_trStatusDetail(e.statusDetail)}':e.completed?_trStatus(e.status):_fullDateLabel(e.date)),
          if(e.venue.trim().isNotEmpty)_InfoPill(icon:Icons.stadium_outlined,text:e.venue),
        ]),
      ])),
      Divider(height:1,color:cs.outlineVariant.withValues(alpha:.55)),
      Expanded(child:FutureBuilder<Map<String,dynamic>>(
        future:future,
        builder:(context,snap){
          if(snap.connectionState==ConnectionState.waiting)return const Center(child:Column(mainAxisSize:MainAxisSize.min,children:[CircularProgressIndicator(),SizedBox(height:12),Text('Olaylar ve istatistikler yükleniyor…')]));
          if(!snap.hasData)return _NoMatchData(event:e);
          final data=snap.data!;final timeline=_extractTimeline(data);final stats=_extractTeamStats(data,e);final info=_extractGameInfo(data);final lineups=_extractLineups(data);
          return ListView(padding:const EdgeInsets.fromLTRB(18,14,18,26),children:[
            if(widget.spoiler&&(e.live||e.completed))...[
              Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:cs.surfaceContainerHigh,borderRadius:BorderRadius.circular(16)),child:const Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(Icons.visibility_off_rounded),SizedBox(width:9),Expanded(child:Text('Spoiler modu açık. Skor, gol/olay akışı ve sonucu ele verebilecek ayrıntılar gizlendi.',style:TextStyle(fontWeight:FontWeight.w700)))])),
              const SizedBox(height:18),
            ],
            if(info.isNotEmpty)...[
              const _DetailTitle(icon:Icons.info_outline_rounded,title:'Maç bilgisi'),
              for(final row in info)_DetailRow(label:row.$1,value:row.$2),
              const SizedBox(height:18),
            ],
            if(timeline.isNotEmpty&&!widget.spoiler)...[
              const _DetailTitle(icon:Icons.sports_soccer_rounded,title:'Maç olayları'),
              const SizedBox(height:6),
              for(final item in timeline.take(30))_TimelineRow(item:item),
              const SizedBox(height:18),
            ],
            if(lineups.isNotEmpty)...[
              const _DetailTitle(icon:Icons.groups_2_outlined,title:'Kadrolar'),
              const SizedBox(height:8),
              for(final group in lineups)_LineupCard(group:group),
              const SizedBox(height:18),
            ],
            if(stats.isNotEmpty)...[
              const _DetailTitle(icon:Icons.query_stats_rounded,title:'Takım istatistikleri'),
              const SizedBox(height:8),
              for(final row in stats.take(12))_StatRow(row:row),
              const SizedBox(height:18),
            ],
            if(timeline.isEmpty&&stats.isEmpty&&info.isEmpty&&lineups.isEmpty)_NoMatchData(event:e),
            Row(children:[
              if(widget.sport=='soccer')...[Expanded(child:OutlinedButton.icon(onPressed:()=>_showStandings(context),icon:const Icon(Icons.format_list_numbered_rounded),label:const Text('Puan durumu'))),const SizedBox(width:8)],
              Expanded(flex:2,child:FilledButton.icon(onPressed:(){Navigator.pop(context);final title=Uri.encodeQueryComponent('${e.away} - ${e.home}');context.push('/match-room/${Uri.encodeComponent(e.id)}?title=$title');},icon:const Icon(Icons.forum_rounded),label:Text(e.live?'Maç Odasına Katıl':'Maç Odasını Aç'))),
            ]),
          ]);
        },
      )),
    ]));
  }

  Future<void> _showStandings(BuildContext context) async {
    await showModalBottomSheet<void>(
      context:context,showDragHandle:true,isScrollControlled:true,useSafeArea:true,
      builder:(_)=>FractionallySizedBox(heightFactor:.82,child:FutureBuilder<Map<String,dynamic>>(
        future:FreeSportsApi.soccerStandings(widget.event.league),
        builder:(context,snap){
          if(snap.connectionState==ConnectionState.waiting)return const Center(child:CircularProgressIndicator());
          final rows=snap.hasData?_extractStandings(snap.data!):const <_StandingRow>[];
          if(rows.isEmpty)return const Center(child:Padding(padding:EdgeInsets.all(24),child:Text('Bu turnuva için puan durumu verisi bulunamadı.',textAlign:TextAlign.center)));
          return Column(children:[
            Padding(padding:const EdgeInsets.fromLTRB(18,0,18,10),child:Row(children:[const Icon(Icons.emoji_events_outlined),const SizedBox(width:8),Expanded(child:Text(widget.label,style:const TextStyle(fontWeight:FontWeight.w900,fontSize:19)))])),
            const Padding(padding:EdgeInsets.symmetric(horizontal:14),child:Row(children:[SizedBox(width:34,child:Text('#')),Expanded(child:Text('Takım',style:TextStyle(fontWeight:FontWeight.w800))),SizedBox(width:30,child:Text('O',textAlign:TextAlign.center)),SizedBox(width:34,child:Text('P',textAlign:TextAlign.center))])),
            const Divider(),
            Expanded(child:ListView.builder(itemCount:rows.length,itemBuilder:(_,i){final r=rows[i];return ListTile(dense:true,leading:SizedBox(width:24,child:Text('${r.rank}',textAlign:TextAlign.center,style:const TextStyle(fontWeight:FontWeight.w900))),title:Text(r.team,style:const TextStyle(fontWeight:FontWeight.w700)),trailing:SizedBox(width:82,child:Row(children:[SizedBox(width:34,child:Text(r.played,textAlign:TextAlign.center)),SizedBox(width:40,child:Text(r.points,textAlign:TextAlign.center,style:const TextStyle(fontWeight:FontWeight.w900)))])));})),
          ]);
        },
      )),
    );
  }
}
class _InfoPill extends StatelessWidget{const _InfoPill({required this.icon,required this.text});final IconData icon;final String text;@override Widget build(BuildContext context)=>Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:7),decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHigh,borderRadius:BorderRadius.circular(99)),child:Row(mainAxisSize:MainAxisSize.min,children:[Icon(icon,size:16),const SizedBox(width:6),ConstrainedBox(constraints:const BoxConstraints(maxWidth:230),child:Text(text,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w700,fontSize:12)))]));}
class _DetailTitle extends StatelessWidget{const _DetailTitle({required this.icon,required this.title});final IconData icon;final String title;@override Widget build(BuildContext context)=>Row(children:[Icon(icon,color:Theme.of(context).colorScheme.primary),const SizedBox(width:8),Text(title,style:const TextStyle(fontWeight:FontWeight.w900,fontSize:17))]);}
class _DetailRow extends StatelessWidget{const _DetailRow({required this.label,required this.value});final String label,value;@override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[SizedBox(width:110,child:Text(label,style:Theme.of(context).textTheme.bodySmall)),Expanded(child:Text(value,style:const TextStyle(fontWeight:FontWeight.w700)))]));}
class _NoMatchData extends StatelessWidget{const _NoMatchData({required this.event});final EspnEvent event;@override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.symmetric(vertical:30),child:Column(children:[const Icon(Icons.insights_outlined,size:48),const SizedBox(height:10),Text(event.live||event.completed?'Sağlayıcı bu maç için ayrıntılı olay/istatistik vermedi.':'Kadrolar, olaylar ve istatistikler maç yaklaştıkça burada görünür.',textAlign:TextAlign.center,style:Theme.of(context).textTheme.bodyMedium)]));}

typedef _TimelineItem=({String clock,String text,String type});
typedef _StatItem=({String label,String away,String home});
List<_TimelineItem> _extractTimeline(Map<String,dynamic> data){
  final raw=<dynamic>[];
  void add(dynamic v){if(v is List)raw.addAll(v);}
  add(data['plays']);add(data['keyEvents']);add(data['scoringPlays']);
  final header=data['header'];
  if(header is Map){final comps=header['competitions'];if(comps is List&&comps.isNotEmpty&&comps.first is Map)add((comps.first as Map)['details']);}
  final seen=<String>{};final out=<_TimelineItem>[];
  for(final x in raw){if(x is! Map)continue;final m=Map<String,dynamic>.from(x);
    String val(dynamic v)=>v?.toString().trim()??'';
    final clock=val((m['clock'] is Map)?m['clock']['displayValue']:m['period']??m['time']);
    final type=val((m['type'] is Map)?m['type']['text']??m['type']['shortText']:m['type']);
    var text=val(m['text']??m['shortText']??m['description']);
    if(text.isEmpty){final athletes=m['athletes'];if(athletes is List&&athletes.isNotEmpty&&athletes.first is Map)text=val(athletes.first['displayName']??athletes.first['athlete']?['displayName']);}
    if(text.isEmpty&&type.isEmpty)continue;
    final trType=_trEventType(type);final translated=_trEventText(type,text,m);final combined=translated.isNotEmpty?translated:(text.isEmpty?trType:trType);
    final key='$clock|$combined';if(seen.add(key))out.add((clock:clock,text:combined,type:type));
  }
  return out;
}
List<_StatItem> _extractTeamStats(Map<String,dynamic> data,EspnEvent event){
  final box=data['boxscore'];
  if(box is! Map)return const[];
  final teams=box['teams'];
  if(teams is! List||teams.length<2)return const[];

  String norm(dynamic value)=>value?.toString().toLowerCase().trim().replaceAll(RegExp(r'[^a-z0-9çğıöşü]+'),'')??'';
  Map<String,String> read(dynamic row){
    final out=<String,String>{};
    if(row is! Map)return out;
    final stats=row['statistics'];
    if(stats is List){
      for(final x in stats){
        if(x is! Map)continue;
        final name=(x['name']??x['label']??x['abbreviation']??'').toString();
        final label=(x['label']??x['displayName']??name).toString();
        final value=(x['displayValue']??x['value']??'').toString();
        if(name.isNotEmpty&&value.isNotEmpty)out['$name|$label']=value;
      }
    }
    return out;
  }

  // ESPN summary'deki boxscore.teams sırası lig/spora göre sabit kabul edilmemeli.
  // Header competitor'larındaki homeAway + team id/name bilgisini kullanarak
  // istatistik satırını gerçek ev/deplasman takımına bağla.
  final sideById=<String,String>{};
  final sideByName=<String,String>{};
  final header=data['header'];
  if(header is Map){
    final competitions=header['competitions'];
    if(competitions is List&&competitions.isNotEmpty&&competitions.first is Map){
      final competitors=(competitions.first as Map)['competitors'];
      if(competitors is List){
        for(final raw in competitors){
          if(raw is! Map)continue;
          final side=(raw['homeAway']??'').toString().toLowerCase().trim();
          if(side!='home'&&side!='away')continue;
          final team=raw['team'];
          for(final id in [raw['id'],if(team is Map)team['id'],if(team is Map)team['uid']]){
            final key=(id??'').toString().trim();
            if(key.isNotEmpty)sideById[key]=side;
          }
          if(team is Map){
            for(final name in [team['displayName'],team['shortDisplayName'],team['name'],team['abbreviation']]){
              final key=norm(name);
              if(key.isNotEmpty)sideByName[key]=side;
            }
          }
        }
      }
    }
  }

  Map<String,String>? homeStats;
  Map<String,String>? awayStats;
  for(var i=0;i<teams.length;i++){
    final raw=teams[i];
    if(raw is! Map)continue;
    final team=raw['team'];
    String side=(raw['homeAway']??'').toString().toLowerCase().trim();
    if(side!='home'&&side!='away'){
      for(final id in [raw['id'],if(team is Map)team['id'],if(team is Map)team['uid']]){
        final key=(id??'').toString().trim();
        if(key.isNotEmpty&&sideById.containsKey(key)){side=sideById[key]!;break;}
      }
    }
    if(side!='home'&&side!='away'&&team is Map){
      for(final name in [team['displayName'],team['shortDisplayName'],team['name'],team['abbreviation']]){
        final key=norm(name);
        if(key.isNotEmpty&&sideByName.containsKey(key)){side=sideByName[key]!;break;}
      }
    }
    if(side!='home'&&side!='away'&&team is Map){
      final names=[team['displayName'],team['shortDisplayName'],team['name'],team['abbreviation']].map(norm).where((x)=>x.isNotEmpty).toSet();
      if(names.contains(norm(event.home)))side='home';
      if(names.contains(norm(event.away)))side='away';
    }
    // ESPN soccer summary bugün home takımını ilk satırda döndürüyor; yalnızca
    // bütün kimlik/name eşlemeleri başarısız olursa son çare fallback kullan.
    if(side!='home'&&side!='away')side=i==0?'home':'away';
    final values=read(raw);
    if (side == 'home') {
      homeStats = values;
    } else if (side == 'away') {
      awayStats = values;
    }
  }

  if(homeStats==null||awayStats==null)return const[];
  final out=<_StatItem>[];
  for(final key in awayStats.keys){
    if(!homeStats.containsKey(key))continue;
    final parts=key.split('|');
    final label=parts.length>1?parts[1]:parts[0];
    out.add((label:_trStat(label),away:awayStats[key]!,home:homeStats[key]!));
  }
  return out;
}
List<(String,String)> _extractGameInfo(Map<String,dynamic> data){
  final out=<(String,String)>[];final gi=data['gameInfo'];if(gi is Map){
    final venue=gi['venue'];if(venue is Map){final name=(venue['fullName']??'').toString();if(name.isNotEmpty)out.add(('Stadyum / Salon',name));final address=venue['address'];if(address is Map){final city=(address['city']??'').toString();if(city.isNotEmpty)out.add(('Şehir',city));}}
    final attendance=(gi['attendance']??'').toString();if(attendance.isNotEmpty&&attendance!='0')out.add(('Seyirci',attendance));
  }
  return out;
}

typedef _LineupGroup=({String team,List<String> players});
typedef _StandingRow=({int rank,String team,String played,String points});
List<_LineupGroup> _extractLineups(Map<String,dynamic> data){
  final raw=data['rosters'];if(raw is! List)return const[];final out=<_LineupGroup>[];
  for(final x in raw){if(x is! Map)continue;final team=((x['team'] is Map)?x['team']['displayName']:x['teamName']??'').toString();final roster=x['roster'];if(roster is! List)continue;final players=<String>[];
    for(final p in roster){if(p is! Map)continue;final starter=p['starter']==true||(p['subbedIn']==false&&p['subbedOut']==false);if(!starter&&players.length>=11)continue;final athlete=p['athlete'];final name=((athlete is Map)?athlete['displayName']:p['displayName']??'').toString();if(name.isNotEmpty)players.add(name);if(players.length>=11)break;}
    if(players.isNotEmpty)out.add((team:team.isEmpty?'Takım':team,players:players));
  }
  return out;
}
List<_StandingRow> _extractStandings(Map<String,dynamic> data){
  final entries=<dynamic>[];
  void scan(dynamic node) {
    if (node is Map) {
      final st = node['standings'];
      if (st is Map && st['entries'] is List) {
        entries.addAll(st['entries']);
      }
      final e = node['entries'];
      if (e is List &&
          e.isNotEmpty &&
          e.first is Map &&
          ((e.first as Map).containsKey('team'))) {
        entries.addAll(e);
      }
      final children = node['children'];
      if (children is List) {
        for (final c in children) {
          scan(c);
        }
      }
    }
  }
  scan(data);final seen=<String>{};final out=<_StandingRow>[];
  String stat(Map m,String name){final stats=m['stats'];if(stats is List){for(final s in stats){if(s is Map&&(s['name']??'').toString()==name)return (s['displayValue']??s['value']??'').toString();}}return '';}
  for (final x in entries) {
    if (x is! Map) {
      continue;
    }
    final team = x['team'];
    final name = ((team is Map) ? team['displayName'] : x['teamName'] ?? '').toString();
    if (name.isEmpty || !seen.add(name)) {
      continue;
    }
    final rank = int.tryParse(stat(x, 'rank')) ?? (out.length + 1);
    out.add((
      rank: rank,
      team: name,
      played: stat(x, 'gamesPlayed'),
      points: stat(x, 'points'),
    ));
  }
  out.sort((a,b)=>a.rank.compareTo(b.rank));return out;
}
class _LineupCard extends StatelessWidget{const _LineupCard({required this.group});final _LineupGroup group;@override Widget build(BuildContext context)=>Container(margin:const EdgeInsets.only(bottom:8),padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerLow,borderRadius:BorderRadius.circular(16)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(group.team,style:const TextStyle(fontWeight:FontWeight.w900)),const SizedBox(height:7),Wrap(spacing:6,runSpacing:6,children:[for(final p in group.players)Chip(visualDensity:VisualDensity.compact,label:Text(p,style:const TextStyle(fontSize:11)))])])) ;}

String _trEventText(String type,String text,Map<String,dynamic> raw){
  final t=type.toLowerCase(),x=text.trim();
  String athlete(){
    final a=raw['athletes'];
    if(a is List&&a.isNotEmpty&&a.first is Map){
      return ((a.first as Map)['displayName']??(a.first as Map)['athlete']?['displayName']??'').toString().trim();
    }
    return '';
  }
  if(t.contains('goal')||x.toLowerCase().startsWith('goal!')){
    var scorer=athlete();
    if(scorer.isEmpty){
      final m=RegExp(r'\.\s*([^.(]+?)\s*\(([^)]+)\)',caseSensitive:false).firstMatch(x);
      if(m!=null)scorer=(m.group(1)??'').trim();
    }
    return scorer.isEmpty?'⚽ Gol':'⚽ Gol • $scorer';
  }
  if(t.contains('yellow')||x.toLowerCase().contains('yellow card')){
    var name=athlete();
    if(name.isEmpty){final m=RegExp(r'^(.+?)\s*\([^)]+\)\s+is shown the yellow card',caseSensitive:false).firstMatch(x);if(m!=null)name=(m.group(1)??'').trim();}
    return name.isEmpty?'🟨 Sarı kart':'🟨 Sarı kart • $name';
  }
  if(t.contains('red')||x.toLowerCase().contains('red card')){
    final name=athlete();return name.isEmpty?'🟥 Kırmızı kart':'🟥 Kırmızı kart • $name';
  }
  if(t.contains('substitution')||x.toLowerCase().contains('substitution'))return '🔁 Oyuncu değişikliği';
  if(t.contains('penalty'))return '🥅 Penaltı';
  if(t.contains('period')||t.contains('half'))return '⏱️ ${_trEventType(type)}';
  // Ham İngilizce paragrafı uygulamaya basmıyoruz. Bilinen tip Türkçeleşir,
  // bilinmeyen olay da kısa bir genel etiketle gösterilir.
  return _trEventType(type).trim();
}

String _trEventType(String s){final v=s.toLowerCase();if(v.contains('goal'))return 'Gol';if(v.contains('yellow'))return 'Sarı kart';if(v.contains('red'))return 'Kırmızı kart';if(v.contains('substitution'))return 'Oyuncu değişikliği';if(v.contains('penalty'))return 'Penaltı';if(v.contains('kickoff'))return 'Başlama vuruşu';if(v.contains('half'))return 'Devre';return s;}
String _trStat(String s){final v=s.toLowerCase().trim();if(v.contains('possession'))return 'Topa sahip olma';if(v.contains('on target %')||v.contains('shot accuracy'))return 'İsabetli şut %';if(v.contains('shot')&&v.contains('target'))return 'İsabetli şut';if(v=='on goal'||v.contains('shots on goal'))return 'Kaleyi bulan şut';if(v=='shots'||v.contains('total shots'))return 'Şut';if(v.contains('corner'))return 'Korner';if(v.contains('foul'))return 'Faul';if(v.contains('offside'))return 'Ofsayt';if(v.contains('yellow'))return 'Sarı kart';if(v.contains('red'))return 'Kırmızı kart';if(v.contains('penalty goals'))return 'Penaltı golü';if(v.contains('penalty kicks taken'))return 'Kullanılan penaltı';if(v.contains('penalty'))return 'Penaltı';if(v.contains('rebound'))return 'Ribaund';if(v.contains('assist'))return 'Asist';if(v.contains('turnover'))return 'Top kaybı';if(v.contains('field goal'))return 'Saha içi isabet';if(v.contains('free throw'))return 'Serbest atış';if(v.contains('three point'))return '3 sayı';if(v.contains('steal'))return 'Top çalma';if(v.contains('block'))return 'Blok';if(v.contains('save'))return 'Kurtarış';if(v.contains('pass'))return 'Pas';if(v.contains('attack'))return 'Hücum';return s;}
class _TimelineRow extends StatelessWidget{const _TimelineRow({required this.item});final _TimelineItem item;@override Widget build(BuildContext context){final low='${item.type} ${item.text}'.toLowerCase();final icon=low.contains('goal')?Icons.sports_soccer_rounded:low.contains('yellow')?Icons.style_rounded:low.contains('red')?Icons.rectangle_rounded:Icons.circle_outlined;return Padding(padding:const EdgeInsets.symmetric(vertical:7),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[SizedBox(width:48,child:Text(item.clock,style:const TextStyle(fontWeight:FontWeight.w900))),Icon(icon,size:18,color:low.contains('red')?Colors.redAccent:Theme.of(context).colorScheme.primary),const SizedBox(width:9),Expanded(child:Text(item.text,style:const TextStyle(fontWeight:FontWeight.w700)))]));}}
class _StatRow extends StatelessWidget{const _StatRow({required this.row});final _StatItem row;@override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.symmetric(vertical:7),child:Row(children:[SizedBox(width:58,child:Text(row.away,textAlign:TextAlign.center,style:const TextStyle(fontWeight:FontWeight.w900))),Expanded(child:Text(row.label,textAlign:TextAlign.center,style:Theme.of(context).textTheme.bodySmall)),SizedBox(width:58,child:Text(row.home,textAlign:TextAlign.center,style:const TextStyle(fontWeight:FontWeight.w900)))]));}

class _TeamLine extends StatelessWidget {
  const _TeamLine({
    required this.name,
    required this.logo,
    required this.away,
    this.favorite = false,
    this.onFavorite,
  });
  final String name, logo;
  final bool away;
  final bool favorite;
  final VoidCallback? onFavorite;

  @override
  Widget build(BuildContext context) {
    final avatar = CircleAvatar(
      radius: 22,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
      backgroundImage: logo.isEmpty ? null : NetworkImage(logo),
      child: logo.isEmpty ? Text(_initials(name), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 11)) : null,
    );
    final text = Expanded(
      child: Text(
        name.isEmpty ? 'Takım' : name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: away ? TextAlign.left : TextAlign.right,
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
      ),
    );
    final star = IconButton(
      onPressed: onFavorite,
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.all(2),
      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
      tooltip: favorite ? 'Favoriden çıkar' : 'Favoriye ekle',
      icon: Icon(
        favorite ? Icons.star_rounded : Icons.star_outline_rounded,
        size: 19,
        color: favorite ? Colors.amber : Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
    return Row(
      children: away
          ? [avatar, const SizedBox(width: 6), text, star]
          : [star, text, const SizedBox(width: 6), avatar],
    );
  }

  String _initials(String v) {
    final parts = v.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).take(2);
    final out = parts.map((x) => x.substring(0, 1).toUpperCase()).join();
    return out.isEmpty ? '?' : out;
  }
}

class _ScoreBox extends StatelessWidget {
  const _ScoreBox({required this.away, required this.home, required this.started, this.hidden=false});
  final String away, home;
  final bool started;
  final bool hidden;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(14),
        ),
        child: hidden && started
            ? const Row(mainAxisSize:MainAxisSize.min,children:[Icon(Icons.visibility_off_rounded,size:17),SizedBox(width:5),Text('Gizli',style:TextStyle(fontSize:12,fontWeight:FontWeight.w900))])
            : Text(
                started ? '${away.isEmpty ? '—' : away} : ${home.isEmpty ? '—' : home}' : 'VS',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
              ),
      );
}

class _ScoreSkeleton extends StatelessWidget {
  const _ScoreSkeleton();
  @override
  Widget build(BuildContext context) {
    final fill = Theme.of(context).colorScheme.surfaceContainerHighest;
    return Container(
      height: 108,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(children: [
        Row(children: [
          Container(width: 70, height: 18, decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(8))),
          const Spacer(),
          Container(width: 90, height: 14, color: fill),
        ]),
        const SizedBox(height: 18),
        Row(children: [
          const CircleAvatar(radius: 20),
          const SizedBox(width: 8),
          Expanded(child: Container(height: 16, color: fill)),
          const SizedBox(width: 12),
          Container(width: 58, height: 34, decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(10))),
          const SizedBox(width: 12),
          Expanded(child: Container(height: 16, color: fill)),
          const SizedBox(width: 8),
          const CircleAvatar(radius: 20),
        ]),
      ]),
    );
  }
}

class _F1List extends ConsumerStatefulWidget {
  const _F1List();

  @override
  ConsumerState<_F1List> createState() => _F1ListState();
}

class _F1ListState extends ConsumerState<_F1List> {
  bool showPast = false;

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(f1CalendarProvider);
    return data.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('F1 takvimi yüklenemedi: $e')),
      data: (races) {
        final today = _trToday();
        DateTime? raceDate(Map<String, dynamic> r) => DateTime.tryParse((r['date'] ?? '').toString());
        final past = races.where((r) {
          final d = raceDate(r);
          return d != null && d.isBefore(today);
        }).toList().reversed.toList();
        final upcoming = races.where((r) {
          final d = raceDate(r);
          return d == null || !d.isBefore(today);
        }).toList();
        final shown = showPast ? past : upcoming;
        return Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, icon: Icon(Icons.flag_outlined), label: Text('Sıradaki')),
                ButtonSegment(value: true, icon: Icon(Icons.history_rounded), label: Text('Sonuçlar')),
              ],
              selected: {showPast},
              onSelectionChanged: (v) => setState(() => showPast = v.first),
            ),
          ),
          Expanded(
            child: shown.isEmpty
                ? const Center(child: Text('Bu bölümde yarış bulunamadı.'))
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final r = shown[i];
                      final d = raceDate(r);
                      final trDate = d == null ? '' : '${d.day}.${d.month}.${d.year}';
                      return Card(
                        child: ListTile(
                          leading: CircleAvatar(child: Text('${r['round'] ?? i + 1}')),
                          title: Text((r['raceName'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w800)),
                          subtitle: Text('${r['Circuit']?['circuitName'] ?? ''}${trDate.isEmpty ? '' : ' • $trDate'}'),
                          trailing: !showPast && i == 0 ? const Chip(label: Text('SIRADAKİ')) : null,
                        ),
                      );
                    },
                  ),
          ),
        ]);
      },
    );
  }
}

String _trStatus(String s) {
  final v = s.toLowerCase();
  if (v.contains('scheduled') || v.contains('pre')) return 'Başlamadı';
  if (v.contains('final') || v == 'ft') return 'Bitti';
  if (v.contains('postpon')) return 'Ertelendi';
  if (v.contains('cancel')) return 'İptal edildi';
  if (v.contains('halftime')) return 'Devre arası';
  if (v.contains('progress') || v.contains('in progress')) return 'Devam ediyor';
  if (v.contains('aet')) return 'Uzatmalar sonucu';
  return s.isEmpty ? 'Durum bekleniyor' : s;
}

String _trStatusDetail(String s) {
  var x=s.trim();
  if(x.isEmpty)return '';
  x=x
    .replaceAll(RegExp(r'First Half',caseSensitive:false),'1. Yarı')
    .replaceAll(RegExp(r'Second Half',caseSensitive:false),'2. Yarı')
    .replaceAll(RegExp(r'Halftime',caseSensitive:false),'Devre arası')
    .replaceAll(RegExp(r'Extra Time',caseSensitive:false),'Uzatmalar')
    .replaceAll(RegExp(r'Penalty Shootout',caseSensitive:false),'Penaltılar')
    .replaceAll(RegExp(r'End of.*',caseSensitive:false),'Bitti');
  return x;
}

String _trRound(String s) {
  var x = s.trim();
  if (x.isEmpty) return '';
  x = x
      .replaceAll(RegExp(r'1st Leg', caseSensitive: false), '1. Maç')
      .replaceAll(RegExp(r'2nd Leg', caseSensitive: false), '2. Maç')
      .replaceAll(RegExp(r'First Leg', caseSensitive: false), '1. Maç')
      .replaceAll(RegExp(r'Second Leg', caseSensitive: false), '2. Maç')
      .replaceAll(RegExp(r'Qualifying', caseSensitive: false), 'Eleme')
      .replaceAll(RegExp(r'Playoffs?', caseSensitive: false), 'Play-off')
      .replaceAll(RegExp(r'Round', caseSensitive: false), 'Tur');
  // ESPN bazen "X lead 3-1" gibi İngilizce bir ek döndürüyor. Kart başlığında
  // ham İngilizce metni göstermek yerine tur bilgisini koruyoruz.
  final lead = x.indexOf(RegExp(r'\s[-•]\s.*lead', caseSensitive: false));
  if (lead > 0) x = x.substring(0, lead).trim();
  return x;
}
