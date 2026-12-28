import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/bb.dart';
import '../gamification/gamification_providers.dart';
import '../gamification/models.dart';
import '../monetization/monetization.dart' show SponsorStrip;
import '../profile/data/game_repository.dart';
import 'arena/arena_game.dart' show Arena;
import 'arena/arena_screen.dart';

/// Seviye, puan ve seri; oyun ekranlarının ortak başlığı.
class LevelPanel extends ConsumerWidget {
  const LevelPanel({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(gameStatsProvider).valueOrNull ?? const GameStats();
    Widget number(String value, String label) => Expanded(child: Column(children: [Text(value, style: display(28, color: Palet.cream)), Text(label, style: const TextStyle(fontSize: 14))]));
    return NavyPanel(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Seviye ${s.level}', style: display(34, color: Colors.white, height: 1)),
        const SizedBox(height: 12),
        ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: s.progress, minHeight: 10, backgroundColor: Colors.white24, color: Palet.cream)),
        const SizedBox(height: 6),
        Text('Sonraki seviyeye ${s.nextLevelXp} deneyim kaldı', style: const TextStyle(fontSize: 14)),
        const SizedBox(height: 14),
        Row(children: [number('${s.bp}', 'puan'), number('${s.streak}', 'gün seri'), number('${s.gamesPlayed}', 'oyun')]),
      ]),
    );
  }
}

class GameCenterScreen extends ConsumerWidget {
  const GameCenterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(gameStatsProvider).valueOrNull ?? const GameStats();
    final bests = ref.watch(gameBestsProvider).valueOrNull ?? const <String, int>{};
    void open(Widget w) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => w));
    return Scaffold(
      appBar: const PageHeader(title: 'Oyunlar'),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(gameStatsProvider);
          ref.invalidate(gameBestsProvider);
        },
        child: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
          SizedBox(
            height: 262,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              itemCount: Arena.values.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (_, i) => _ArenaCard(arena: Arena.values[i], best: bests[Arena.values[i].name] ?? 0, onTap: () => open(ArenaScreen(arena: Arena.values[i]))),
            ),
          ),
          SettingRow('Haftanın sıralaması', icon: Icons.leaderboard_outlined, note: 'Pazartesi sıfırlanır.', onTap: () => open(const GameBoardScreen())),
          const SponsorStrip(),
          const SectionTitle('Bil bakalım'),
          SettingRow('Günün maçları', note: 'Son oynanan maçlardan sorular. Her gün yenilenir.', icon: Icons.today_rounded, onTap: () => open(const QuizScreen(title: 'Günün maçları', kind: 'gundem'))),
          SettingRow('Spor bilgisi', note: s.quizBest == 0 ? 'Yeni sorularda 3 doğruyla puan kazanırsın.' : 'En iyi sonucun ${s.quizBest} doğru', icon: Icons.quiz_outlined, onTap: () => open(const QuizScreen(title: 'Spor bilgisi', kind: 'bilgi'))),
          SettingRow('Sporcuyu bul', note: 'İpucundan sporcuyu tanı.', icon: Icons.person_search_outlined, onTap: () => open(const QuizScreen(title: 'Sporcuyu bul', kind: 'sporcu'))),
          SettingRow('Takımı bul', note: 'İpucundan takımı tanı.', icon: Icons.shield_outlined, onTap: () => open(const QuizScreen(title: 'Takımı bul', kind: 'takim'))),
          SettingRow('Refleks', note: s.bestReaction == 0 ? 'Işık yanınca dokun.' : 'En iyi süren ${s.bestReaction} milisaniye', icon: Icons.bolt_rounded, onTap: () => open(const ReactionGameScreen())),
          const SizedBox(height: 14),
          const LevelPanel(),
          const SectionTitle('Kazandıkların'),
          SettingRow('Görevler ve ödüller', onTap: () => context.push('/missions')),
          SettingRow('Başarımlar', onTap: () => context.push('/achievements')),
          SettingRow('Mağaza', value: '${s.bp} puan', onTap: () => context.push('/store')),
          SettingRow('BASEBALL kartım', onTap: () => context.push('/fan-card')),
        ]),
      ),
    );
  }
}

/// Oyunun kendi sahnesinden kapak.
class _ArenaCard extends StatelessWidget {
  const _ArenaCard({required this.arena, required this.best, required this.onTap});
  final Arena arena;
  final int best;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: '${arena.title} oyna',
        excludeSemantics: true,
        child: SizedBox(
          width: 164,
          child: Material(
            color: Palet.navy,
            borderRadius: BorderRadius.circular(22),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Stack(fit: StackFit.expand, children: [
                IgnorePointer(child: RepaintBoundary(child: CustomPaint(painter: _Cover(arena)))),
                const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: [.45, 1], colors: [Colors.transparent, Color(0xE604121F)]))),
                Positioned(
                  left: 14,
                  right: 10,
                  bottom: 12,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(arena.title, maxLines: 2, style: display(25, color: Colors.white, height: 1.02)),
                    Text(best > 0 ? 'Rekorun $best' : 'Yeni', style: const TextStyle(color: Palet.cream, fontSize: 15, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );
}

class _Cover extends CustomPainter {
  _Cover(this.arena);
  final Arena arena;
  @override
  void paint(Canvas canvas, Size size) {
    // Sahne telefon oranında çizilip karta sığdırılır.
    const full = Size(360, 700);
    final k = size.width / full.width;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(k * 1.12);
    canvas.translate(-full.width * .053, -full.height * .1);
    final g = createGame(arena, 3)..size = full;
    g.draw(canvas, full);
    g.dispose();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Cover old) => old.arena != arena;
}

/// Oyun oyun haftalık sıralama.
class GameBoardScreen extends ConsumerStatefulWidget {
  const GameBoardScreen({super.key});
  @override
  ConsumerState<GameBoardScreen> createState() => _GameBoardState();
}

class _GameBoardState extends ConsumerState<GameBoardScreen> {
  String _game = 'penalti';
  bool _friends = false;

  @override
  Widget build(BuildContext context) {
    final key = (_game, _friends);
    return Scaffold(
      appBar: const PageHeader(title: 'Haftanın sıralaması'),
      body: Column(children: [
        SizedBox(
          height: 48,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
            for (final (k, label) in [for (final a in Arena.values) (a.name, a.title), ('refleks', 'Refleks')])
              Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(label), selected: _game == k, onSelected: (_) => setState(() => _game = k))),
          ]),
        ),
        SwitchListTile(title: const Text('Yalnızca takip ettiklerim'), value: _friends, onChanged: (v) => setState(() => _friends = v)),
        Expanded(
          child: ref.watch(gameBoardProvider(key)).when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, __) => EmptyNote(text: 'Sıralama yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(gameBoardProvider(key))),
                data: (rows) => rows.isEmpty
                    ? const EmptyNote(text: 'Bu hafta henüz kimse oynamadı. İlk sırayı sen al.')
                    : ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 24), children: [for (final r in rows) InkWell(onTap: () => context.push('/user/${r.id}'), child: BoardTile(r))]),
              ),
        ),
      ]),
    );
  }
}

class QuizScreen extends ConsumerStatefulWidget {
  const QuizScreen({super.key, required this.title, required this.kind});
  final String title, kind;
  @override
  ConsumerState<QuizScreen> createState() => _QuizState();
}

class _QuizState extends ConsumerState<QuizScreen> {
  String _round = '';
  List<QuizQuestion> _questions = const [];
  int _at = 0, _score = 0;
  String? _picked, _right;
  Map<String, dynamic>? _result;
  bool _loading = true, _failed = false;

  @override
  void initState() {
    super.initState();
    _deal();
  }

  Future<void> _deal() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final r = await ref.read(gameRepositoryProvider).quizStart(widget.kind);
      if (!mounted) return;
      setState(() {
        _round = r.round;
        _questions = r.questions;
        _at = _score = 0;
        _picked = _right = _result = null;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() {
          _loading = false;
          _failed = true;
        });
    }
  }

  Future<void> _answer(String a) async {
    if (_picked != null) return;
    HapticFeedback.selectionClick();
    setState(() => _picked = a);
    Map<String, dynamic> r;
    try {
      r = await ref.read(gameRepositoryProvider).quizAnswer(_round, _at, a);
    } catch (_) {
      if (!mounted) return;
      setState(() => _picked = null);
      return showMessage(context, 'Cevabın gönderilemedi. Tekrar dokun.');
    }
    if (!mounted) return;
    r['correct'] == true ? HapticFeedback.mediumImpact() : HapticFeedback.heavyImpact();
    setState(() {
      _right = '${r['answer']}';
      _score = (r['score'] as num?)?.toInt() ?? _score;
    });
    if (r['done'] == true) {
      ref.invalidate(gameStatsProvider);
      ref.read(gamificationProvider.notifier).track('daily_quiz');
    }
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    if (!mounted) return;
    setState(() {
      _at++;
      _picked = _right = null;
      if (r['done'] == true) _result = r;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final total = _questions.length;
    if (_loading || _failed || total == 0) {
      return Scaffold(
        appBar: PageHeader(title: widget.title),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _failed
                ? EmptyNote(text: 'Sorular yüklenemedi. Bağlantını kontrol et.', action: 'Tekrar dene', onAction: _deal)
                : const EmptyNote(title: 'Şimdilik soru yok', text: 'Yeni maçlar oynanınca burada sorular çıkacak.'),
      );
    }
    final result = _result;
    if (result != null) {
      int n(String k) => (result[k] as num?)?.toInt() ?? 0;
      final note = n('bp') > 0
          ? '${n('bp')} puan ve ${n('xp')} deneyim kazandın.'
          : n('xp') > 0
              ? n('fresh') < 3 || _score < 3 ? '${n('xp')} deneyim kazandın. Yeni sorularda 3 doğru yaparsan puan da gelir.' : '${n('xp')} deneyim kazandın. Bugünkü oyun puanın doldu.'
              : n('fresh') == 0 ? 'Bu soruları daha önce görmüştün, o yüzden puan yazılmadı. Yeni sorular her gün ekleniyor.' : 'Yeni sorularda 3 doğruyla puan kazanırsın.';
      return Scaffold(
        appBar: PageHeader(title: widget.title),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('$_score / $total', style: display(84, color: c.primary, height: 1)),
              const SizedBox(height: 8),
              Text(note, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
              const SizedBox(height: 26),
              SizedBox(width: double.infinity, child: FilledButton(onPressed: _deal, child: const Text('Yeniden oyna'))),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Oyunlara dön')),
            ]),
          ),
        ),
      );
    }
    final q = _questions[_at.clamp(0, total - 1)];
    return Scaffold(
      appBar: PageHeader(title: widget.title),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 28), children: [
        Row(children: [
          for (var i = 0; i < total; i++) Expanded(child: Container(height: 6, margin: const EdgeInsets.symmetric(horizontal: 2), decoration: BoxDecoration(color: i <= _at ? c.primary : c.outlineVariant, borderRadius: BorderRadius.circular(3)))),
        ]),
        const SizedBox(height: 10),
        Text('Soru ${_at + 1}, $_score doğru${q.fresh ? '' : '. Bunu daha önce görmüştün, puan vermez.'}', style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: c.onSurfaceVariant)),
        const SizedBox(height: 22),
        Text(q.text, style: display(30)),
        const SizedBox(height: 24),
        for (final a in q.options)
          Builder(builder: (_) {
            final right = _right != null && a == _right, wrong = _right != null && _picked == a && a != _right, waiting = _picked == a && _right == null;
            final paint = right ? const Color(0xFF1F6B3A) : wrong ? c.error : waiting ? c.surfaceContainerLow : c.surface;
            final text = right || wrong ? Colors.white : c.onSurface;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: paint,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: right || wrong ? paint : waiting ? c.primary : c.outline, width: 1.5)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _answer(a),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
                    child: Row(children: [
                      Expanded(child: Text(a, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: text))),
                      if (right || wrong) Icon(right ? Icons.check_rounded : Icons.close_rounded, color: text),
                    ]),
                  ),
                ),
              ),
            );
          }),
      ]),
    );
  }
}

enum _Light { idle, wait, go, early, done }

class ReactionGameScreen extends ConsumerStatefulWidget {
  const ReactionGameScreen({super.key});
  @override
  ConsumerState<ReactionGameScreen> createState() => _ReactionState();
}

class _ReactionState extends ConsumerState<ReactionGameScreen> {
  _Light _s = _Light.idle;
  final _watch = Stopwatch();
  Timer? _timer;
  int _ms = 0;
  Future<String?>? _session;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _tap() async {
    switch (_s) {
      case _Light.wait:
        _timer?.cancel();
        setState(() => _s = _Light.early);
      case _Light.go:
        _watch.stop();
        setState(() {
          _ms = _watch.elapsedMilliseconds;
          _s = _Light.done;
        });
        try {
          final id = await _session;
          if (id == null) throw StateError('oturum yok');
          if (_ms < 100) return; // İnsan refleksi bu kadar hızlı olmaz; dokunuş ışıktan önce başlamıştır.
          await ref.read(gameRepositoryProvider).finishGame(id, _ms);
          ref.invalidate(gameStatsProvider);
          ref.invalidate(gameBoardProvider);
        } catch (_) {
          if (mounted) showMessage(context, 'Süren kaydedilemedi. Bağlantını kontrol et.');
        }
      default:
        setState(() => _s = _Light.wait);
        _session = ref.read(gameRepositoryProvider).startGame('refleks').then<String?>((v) => v, onError: (_) => null);
        _timer = Timer(Duration(milliseconds: 1200 + Random().nextInt(2200)), () {
          if (!mounted) return;
          setState(() => _s = _Light.go);
          _watch
            ..reset()
            ..start();
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final (color, title, note) = switch (_s) {
      _Light.idle => (Palet.navy, 'Hazır mısın?', 'Başlamak için dokun. Ekran kreme dönünce hemen bir daha dokun.'),
      _Light.wait => (Palet.navy, 'Bekle', 'Renk değişmeden dokunma.'),
      _Light.go => (Palet.cream, 'Şimdi', ''),
      _Light.early => (Palet.red, 'Erken bastın', 'Yeniden denemek için dokun.'),
      _Light.done => (Palet.navy, '$_ms ms', '${_ms < 250 ? 'Müthiş bir refleks.' : _ms < 400 ? 'Çok hızlı.' : 'Biraz daha hızlanabilirsin.'} Yeniden denemek için dokun.'),
    };
    final ink = _s == _Light.go ? Palet.navy : Colors.white;
    return Scaffold(
      backgroundColor: color,
      appBar: AppBar(backgroundColor: color, foregroundColor: ink, title: Text('Refleks', style: display(26, color: ink)), iconTheme: IconThemeData(color: ink)),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _tap(),
        child: SizedBox.expand(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(title, textAlign: TextAlign.center, style: display(64, color: ink, height: 1)),
              const SizedBox(height: 14),
              Text(note, textAlign: TextAlign.center, style: TextStyle(fontSize: 18, color: ink)),
            ]),
          ),
        ),
      ),
    );
  }
}

typedef _M = ({String id, String title, int now, int goal, int bp});
final _progressProvider = FutureProvider.autoDispose<Map<String, int>>((ref) => ref.read(gameRepositoryProvider).missionProgress());

class MissionsScreen extends ConsumerStatefulWidget {
  const MissionsScreen({super.key});
  @override
  ConsumerState<MissionsScreen> createState() => _MissionsState();
}

class _MissionsState extends ConsumerState<MissionsScreen> {
  bool _busy = false;

  Future<void> _claim(Iterable<String> ids) async {
    setState(() => _busy = true);
    try {
      await ref.read(gameRepositoryProvider).claimMissions(ids);
      if (mounted) showMessage(context, 'Ödülün hesabına eklendi.');
    } catch (_) {
      if (mounted) showMessage(context, 'Ödül alınamadı. Görev koşulu henüz tamamlanmamış olabilir.');
    } finally {
      ref.invalidate(claimedMissionsProvider);
      ref.invalidate(gameStatsProvider);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(gameStatsProvider).valueOrNull;
    final p = ref.watch(_progressProvider).valueOrNull ?? const <String, int>{};
    final got = ref.watch(claimedMissionsProvider).valueOrNull ?? const <String>{};
    final today = <_M>[
      (id: 'daily_login', title: 'Bugün uygulamaya gir', now: 1, goal: 1, bp: 10),
      (id: 'daily_game', title: 'Bir oyun oyna', now: s?.gamesPlayed ?? 0, goal: 1, bp: 15),
      (id: 'daily_quiz', title: 'Spor bilgisinde 3 doğru yap', now: s?.quizBest ?? 0, goal: 3, bp: 25),
    ];
    final week = <_M>[
      (id: 'social_post', title: '3 gönderi paylaş', now: p['posts'] ?? 0, goal: 3, bp: 35),
      (id: 'social_like', title: '5 gönderi beğen', now: p['likes'] ?? 0, goal: 5, bp: 20),
      (id: 'social_comment', title: '3 yorum yap', now: p['comments'] ?? 0, goal: 3, bp: 25),
      (id: 'social_poll', title: '2 ankete oy ver', now: p['poll_votes'] ?? 0, goal: 2, bp: 20),
      (id: 'social_follow', title: '2 kişiyi takip et', now: p['follows'] ?? 0, goal: 2, bp: 20),
      (id: 'social_match', title: 'Tanış bölümünde 3 kişiye bak', now: p['fan_match'] ?? 0, goal: 3, bp: 30),
      (id: 'weekly_games', title: '10 oyun oyna', now: s?.gamesPlayed ?? 0, goal: 10, bp: 75),
      (id: 'streak_3', title: '3 gün üst üste gel', now: s?.streak ?? 0, goal: 3, bp: 40),
    ];
    final ready = [for (final m in [...today, ...week]) if (m.now >= m.goal && !got.contains(m.id)) m.id];
    Widget row(_M m) {
      final done = m.now >= m.goal, taken = got.contains(m.id);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(m.title, style: Theme.of(context).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 7),
              ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: (m.now / m.goal).clamp(0, 1).toDouble(), minHeight: 6)),
              const SizedBox(height: 5),
              Text('${min(m.now, m.goal)} / ${m.goal}', style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
          const SizedBox(width: 14),
          SizedBox(
            width: 104,
            child: taken
                ? const Text('Alındı', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600))
                : done
                    ? FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(0, 42), padding: EdgeInsets.zero), onPressed: _busy ? null : () => _claim([m.id]), child: Text('${m.bp} puan al', maxLines: 1))
                    : Text('${m.bp} puan', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ]),
      );
    }

    return Scaffold(
      appBar: const PageHeader(title: 'Görevler ve ödüller'),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(_progressProvider);
          ref.invalidate(gameStatsProvider);
          ref.invalidate(claimedMissionsProvider);
        },
        child: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
          const LevelPanel(),
          if (ready.length > 1) Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 0), child: FilledButton(onPressed: _busy ? null : () => _claim(ready), child: Text('Hazır ${ready.length} ödülü al'))),
          const SectionTitle('Bugün'),
          for (final m in today) ...[row(m), const Divider(indent: 16, endIndent: 16)],
          const SectionTitle('Bu hafta'),
          for (final m in week) ...[row(m), const Divider(indent: 16, endIndent: 16)],
        ]),
      ),
    );
  }
}

class AchievementsScreen extends ConsumerWidget {
  const AchievementsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Theme.of(context).colorScheme;
    final g = ref.watch(gamificationProvider);
    final n = ref.watch(achievementCountersProvider).valueOrNull ?? g.counters;
    bool won(Achievement a) => g.unlockedAchievements.contains(a.id) || (n[a.metric] ?? 0) >= a.threshold;
    double part(Achievement a) => (n[a.metric] ?? 0) / a.threshold;
    final done = [for (final a in achievementsCatalog) if (won(a)) a];
    final left = [for (final a in achievementsCatalog) if (!won(a)) a]..sort((a, b) => part(b).compareTo(part(a)));
    Widget row(Achievement a, bool ok) => ListTile(
          minTileHeight: 72,
          leading: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(color: ok ? c.primary : c.surfaceContainerLow, shape: BoxShape.circle),
            child: Icon(a.icon, color: ok ? c.onPrimary : c.onSurfaceVariant),
          ),
          title: Text(a.title),
          subtitle: Text(a.description),
          trailing: ok ? Icon(Icons.check_rounded, color: c.primary) : Text('${min(n[a.metric] ?? 0, a.threshold)} / ${a.threshold}', style: Theme.of(context).textTheme.bodyMedium),
        );
    return Scaffold(
      appBar: const PageHeader(title: 'Başarımlar'),
      body: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), child: Text('${achievementsCatalog.length} başarımdan ${done.length} tanesini kazandın.', style: Theme.of(context).textTheme.bodyLarge)),
        if (done.isNotEmpty) const SectionTitle('Kazandıkların'),
        for (final a in done) row(a, true),
        const SectionTitle('Sıradakiler'),
        for (final a in left) row(a, false),
      ]),
    );
  }
}
