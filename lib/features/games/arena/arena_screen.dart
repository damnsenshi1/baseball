import 'dart:async';
import 'dart:math';
import 'dart:ui' show FrameTiming;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/bb.dart';
import '../../../core/session/user_prefs.dart';
import '../../../core/social/people_picker.dart';
import '../../../core/system_bars.dart';
import '../../auth/data/account_switcher.dart';
import '../../profile/data/game_repository.dart';
import '../../social/data/messages_repository.dart';
import 'arena_game.dart';
import 'baseball_game.dart';
import 'basket_game.dart';
import 'freekick_game.dart';
import 'keeper_game.dart';
import 'penalty_game.dart';
import 'scene/scene3d.dart';

typedef BoardRow = ({int place, String id, String name, String avatar, int score, bool me});

final gameBoardProvider = FutureProvider.autoDispose.family<List<BoardRow>, (String, bool)>((ref, k) {
  ref.watch(authScopeProvider);
  return ref.read(gameRepositoryProvider).board(k.$1, friends: k.$2);
});
final gameBestsProvider = FutureProvider.autoDispose<Map<String, int>>((ref) {
  ref.watch(authScopeProvider);
  return ref.read(gameRepositoryProvider).bests();
});

final closedGamesProvider = FutureProvider.autoDispose<Set<String>>((ref) {
  ref.watch(authScopeProvider);
  return ref.read(gameRepositoryProvider).closedGames();
});

ArenaGame createGame(Arena a, [int? seed, int level = 2]) => switch (a) {
      Arena.penalti => PenaltyGame(seed, level),
      Arena.frikik => FreekickGame(seed, level),
      Arena.kaleci => KeeperGame(seed, level),
      Arena.beyzbol => BaseballGame(seed, level),
      Arena.basket => BasketGame(seed, level),
    };

class _Sounds {
  static const _files = {'vurus', 'sopa', 'file', 'direk', 'duduk', 'tribun'};
  final _players = <String, AudioPlayer>{};
  bool on = true;

  Future<void> play(String name) async {
    if (!on || !_files.contains(name)) return;
    try {
      final p = _players[name] ??= AudioPlayer();
      await p.stop();
      await p.play(AssetSource('audio/$name.wav'), volume: name == 'tribun' ? .7 : 1, ctx: AudioContext(android: const AudioContextAndroid(usageType: AndroidUsageType.game, contentType: AndroidContentType.sonification, audioFocus: AndroidAudioFocus.none)));
    } catch (_) {
      // Ses çalamasa da oyun sürer.
    }
  }

  void dispose() {
    for (final p in _players.values) {
      p.dispose();
    }
  }
}

enum _Stage { intro, playing, done }

class ArenaScreen extends ConsumerStatefulWidget {
  const ArenaScreen({super.key, required this.arena, this.seed});
  final Arena arena;

  /// Yalnızca denemelerde.
  final int? seed;
  @override
  ConsumerState<ArenaScreen> createState() => _ArenaScreenState();
}

class _ArenaScreenState extends ConsumerState<ArenaScreen> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  int _level = 2;
  late ArenaGame _game = createGame(widget.arena, widget.seed);
  late final Ticker _ticker = createTicker(_tick);
  final _sounds = _Sounds();
  _Stage _stage = _Stage.intro;
  Duration _last = Duration.zero;
  double _now = 0;
  Future<String?>? _session;
  GameReward? _reward;
  bool _saving = false, _failed = false, _paused = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SchedulerBinding.instance.addTimingsCallback(_timings);
    UserPrefs.getInt('oyun_ayrinti').then((v) => Scene.detail = max(Scene.detail, (v ?? 0).clamp(0, 2)), onError: (_) => 0);
    UserPrefs.getInt('zorluk_${widget.arena.name}').then((v) => mounted && v != null && _stage == _Stage.intro ? setState(() => _level = v.clamp(1, 3)) : null, onError: (_) {});
    UserPrefs.getBool('oyun_sesi').then((v) => mounted ? setState(() => _sounds.on = v ?? true) : null, onError: (_) {});
    _ticker.start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SchedulerBinding.instance.removeTimingsCallback(_timings);
    _ticker.dispose();
    _sounds.dispose();
    _game.dispose();
    super.dispose();
  }

  final _slow = <int>[];

  /// Telefon kareleri yetiştiremiyorsa seyirci, gölge ve çim ayrıntısı azaltılır.
  void _timings(List<FrameTiming> list) {
    if (_stage != _Stage.playing || _paused) return _slow.clear();
    for (final f in list) {
      _slow.add(max(f.rasterDuration.inMicroseconds, f.buildDuration.inMicroseconds));
    }
    if (_slow.length < 45) return;
    final sorted = _slow.toList()..sort();
    _slow.clear();
    if (sorted[sorted.length ~/ 2] > 13500 && Scene.detail < 2) {
      Scene.detail++;
      UserPrefs.setInt('oyun_ayrinti', Scene.detail);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed && _stage == _Stage.playing) setState(() => _paused = true);
  }

  void _tick(Duration t) {
    final dt = ((t - _last).inMicroseconds / 1e6).clamp(0.0, .05);
    _last = t;
    _now += dt;
    if (_stage == _Stage.playing && !_paused) {
      _game.tick(dt);
      if (_game.over) _finish();
    }
  }

  void _start() {
    final old = _game;
    setState(() {
      _game = createGame(widget.arena, widget.seed, _level)..onEvent = _event;
      _stage = _Stage.playing;
      _reward = null;
      _failed = _paused = false;
      // Bağlantı yoksa da oynanır; yalnızca puan yazılmaz.
      _session = ref.read(gameRepositoryProvider).startGame(widget.arena.name, _level).then<String?>((v) => v, onError: (_) => null);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    _event('duduk');
  }

  void _event(String e) {
    _sounds.play(e);
    switch (e) {
      case 'vurus' || 'sopa':
        HapticFeedback.mediumImpact();
      case 'file' || 'direk':
        HapticFeedback.heavyImpact();
      case 'duduk':
        HapticFeedback.selectionClick();
    }
  }

  Future<void> _finish() async {
    final score = _game.score;
    setState(() {
      _stage = _Stage.done;
      _saving = true;
    });
    _event('duduk');
    try {
      final id = await _session;
      if (id == null) throw StateError('oturum yok');
      final r = await ref.read(gameRepositoryProvider).finishGame(id, score);
      ref.invalidate(gameStatsProvider);
      ref.invalidate(gameBestsProvider);
      ref.invalidate(gameBoardProvider);
      if (mounted) setState(() => _reward = r);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _challenge() async {
    final p = await showPeoplePicker(context, ref, title: 'Kime meydan okuyorsun?');
    if (p == null || !mounted) return;
    final a = widget.arena;
    try {
      await ref.read(messagesRepositoryProvider).send('${p['id']}', '${a.title} oyununda ${_levels[_level - 1].$1.toLowerCase()} zorlukta ${_game.score} ${a.unit} yaptım. Geçebilir misin? Ana sayfa > Oyunlar > ${a.title}');
      if (mounted) showMessage(context, 'Meydan okuman gönderildi.');
    } catch (_) {
      if (mounted) showMessage(context, 'Gönderilemedi. Tekrar dene.');
    }
  }

  Future<void> _close() async {
    if (_stage == _Stage.playing) {
      setState(() => _paused = true);
      final leave = await askConfirm(context, title: 'Oyundan çıkılsın mı?', text: 'Bu turun skoru yazılmaz.', yes: 'Çık');
      if (!mounted) return;
      if (!leave) return setState(() => _paused = false);
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.arena, playing = _stage == _Stage.playing;
    return PopScope(
      canPop: !playing,
      onPopInvokedWithResult: (did, _) => did ? null : _close(),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: systemBars(Brightness.dark),
        child: Theme(
          data: appTheme(Brightness.dark),
          child: Scaffold(
            backgroundColor: Palet.nightDeep,
            body: Stack(fit: StackFit.expand, children: [
              Semantics(
                label: '${a.title} oyun alanı',
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (e) => playing && !_paused ? _game.down(e.localPosition) : null,
                  onPointerMove: (e) => playing && !_paused ? _game.move(e.localPosition, _now) : null,
                  onPointerUp: (e) => playing && !_paused ? _game.up(e.localPosition, _now) : null,
                  child: RepaintBoundary(child: CustomPaint(painter: _Painter(_game), size: Size.infinite)),
                ),
              ),
              SafeArea(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                    child: Row(children: [
                      _round(Icons.close_rounded, 'Kapat', _close),
                      Expanded(
                        child: playing
                            ? ListenableBuilder(
                                listenable: _game,
                                builder: (_, __) => Column(mainAxisSize: MainAxisSize.min, children: [
                                  Text('${_game.score}', style: display(52, color: Colors.white, height: 1).copyWith(shadows: const [Shadow(blurRadius: 10)])),
                                  Text(_game.info, style: const TextStyle(color: Palet.cream, fontSize: 17, fontWeight: FontWeight.w700, shadows: [Shadow(blurRadius: 8)])),
                                ]),
                              )
                            : const SizedBox.shrink(),
                      ),
                      _round(_sounds.on ? Icons.volume_up_rounded : Icons.volume_off_rounded, _sounds.on ? 'Sesi kapat' : 'Sesi aç', () {
                        setState(() => _sounds.on = !_sounds.on);
                        UserPrefs.setBool('oyun_sesi', _sounds.on);
                      }),
                    ]),
                  ),
                ),
              ),
              if (playing && _paused)
                GestureDetector(
                  onTap: () => setState(() => _paused = false),
                  child: ColoredBox(color: const Color(0xB3000000), child: Center(child: Text('Devam etmek için dokun', style: display(30, color: Colors.white)))),
                ),
              if (_stage == _Stage.intro) _panel(_intro()),
              if (_stage == _Stage.done) _panel(_result()),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _round(IconData icon, String tip, VoidCallback tap) => IconButton(tooltip: tip, onPressed: tap, icon: Container(width: 44, height: 44, decoration: const BoxDecoration(color: Color(0x73000000), shape: BoxShape.circle), child: Icon(icon, color: Colors.white)));

  Widget _panel(List<Widget> children) => Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          width: double.infinity,
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .74),
          decoration: const BoxDecoration(color: Palet.nightCard, borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(24, 22, 24, 14), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
          ),
        ),
      );

  static const _levels = [('Kolay', 'Skorun olduğu gibi yazılır.'), ('Orta', 'Skorun 2 ile çarpılır.'), ('Zor', 'Skorun 3 ile çarpılır.')];

  Widget _picker() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          for (final (i, x) in _levels.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: Semantics(
                selected: _level == i + 1,
                child: Material(
                  color: _level == i + 1 ? Palet.cream : const Color(0x14FFFFFF),
                  borderRadius: BorderRadius.circular(14),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      setState(() => _level = i + 1);
                      UserPrefs.setInt('zorluk_${widget.arena.name}', i + 1);
                    },
                    child: SizedBox(
                      height: 58,
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (var k = 0; k <= i; k++) Container(width: 7, height: 7, margin: const EdgeInsets.symmetric(horizontal: 2), decoration: BoxDecoration(shape: BoxShape.circle, color: _level == i + 1 ? Palet.red : Palet.cream))]),
                        const SizedBox(height: 4),
                        FittedBox(child: Text(x.$1, style: display(22, color: _level == i + 1 ? Palet.navy : Colors.white, height: 1))),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 8),
        Text(_levels[_level - 1].$2, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15.5, color: Palet.nightText)),
      ]);

  List<Widget> _intro() {
    final best = ref.watch(gameBestsProvider).valueOrNull?[widget.arena.name];
    return [
      Text(widget.arena.title, style: display(40, color: Colors.white)),
      const SizedBox(height: 6),
      Text(widget.arena.how, style: const TextStyle(fontSize: 17, height: 1.4, color: Palet.nightText)),
      if (best != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text('En iyi skorun $best ${widget.arena.unit}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Palet.cream))),
      const SizedBox(height: 18),
      _picker(),
      const SizedBox(height: 18),
      FilledButton(onPressed: _start, child: const Text('Başla')),
    ];
  }

  List<Widget> _result() {
    final r = _reward;
    final note = _saving
        ? 'Skorun kaydediliyor.'
        : _failed
            ? 'Skorun kaydedilemedi. Bağlantını kontrol et.'
            : r == null
                ? ''
                : r.bp > 0
                    ? '${r.bp} puan ve ${r.xp} deneyim kazandın.'
                    : r.xp > 0
                        ? '${r.xp} deneyim kazandın. Bugünkü oyun puanın doldu.'
                        : 'Bir daha dene, bu sefer olacak.';
    final board = ref.watch(gameBoardProvider((widget.arena.name, false))).valueOrNull ?? const <BoardRow>[];
    return [
      Text(r?.record == true && _game.score > 0 ? 'Yeni rekorun!' : 'Oyun bitti', textAlign: TextAlign.center, style: display(26, color: Palet.cream)),
      Text('${_game.score}', textAlign: TextAlign.center, style: display(96, color: Colors.white, height: 1)),
      Text(note, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, color: Palet.nightText)),
      const SizedBox(height: 18),
      FilledButton(onPressed: _saving ? null : _start, child: const Text('Yeniden oyna')),
      const SizedBox(height: 14),
      _picker(),
      const SizedBox(height: 10),
      OutlinedButton(onPressed: _game.score > 0 ? _challenge : null, child: const Text('Arkadaşına meydan oku')),
      if (board.isNotEmpty && !_saving) ...[
        const SizedBox(height: 18),
        Text('Bu haftanın sıralaması', style: display(24, color: Colors.white)),
        for (final x in board.take(5).followedBy(board.skip(5).where((x) => x.me))) BoardTile(x),
      ],
    ];
  }
}

class _Painter extends CustomPainter {
  _Painter(this.game) : super(repaint: game);
  final ArenaGame game;
  @override
  void paint(Canvas canvas, Size size) {
    game.size = size;
    game.draw(canvas, size);
    if (game.flash.isNotEmpty) drawText(canvas, game.flash, Offset(size.width / 2, size.height * .56), 54, Colors.white, alpha: game.flashPart, maxWidth: size.width * .88);
  }

  @override
  bool shouldRepaint(_Painter old) => old.game != game;
}

class BoardTile extends StatelessWidget {
  const BoardTile(this.row, {super.key});
  final BoardRow row;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: row.me ? c.primary.withValues(alpha: .16) : null, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        SizedBox(width: 34, child: Text('${row.place}', style: display(24, color: c.onSurface))),
        Avatar(name: row.name, url: row.avatar, size: 38),
        const SizedBox(width: 12),
        Expanded(child: Text(row.me ? 'Sen' : row.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium)),
        Text('${row.score}', style: display(26, color: c.onSurface)),
      ]),
    );
  }
}
