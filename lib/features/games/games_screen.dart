import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/bb.dart';
import '../gamification/gamification_providers.dart';
import '../gamification/models.dart';
import '../profile/data/game_repository.dart';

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
    void open(Widget w) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => w));
    return Scaffold(
      appBar: const PageHeader(title: 'Oyunlar'),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(gameStatsProvider),
        child: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
          const LevelPanel(),
          const SectionTitle('Oyna, puan kazan'),
          SettingRow('Spor bilgisi', note: s.quizBest == 0 ? '5 soru. 3 doğruyla puan kazanırsın.' : 'En iyi sonucun ${s.quizBest} doğru', icon: Icons.quiz_outlined, onTap: () => open(const QuizScreen(title: 'Spor bilgisi', questions: _general, reward: true))),
          SettingRow('Refleks', note: s.bestReaction == 0 ? 'Işık yanınca dokun.' : 'En iyi süren ${s.bestReaction} milisaniye', icon: Icons.bolt_rounded, onTap: () => open(const ReactionGameScreen())),
          SettingRow('Sporcuyu bul', note: 'İpucundan sporcuyu tanı.', icon: Icons.person_search_outlined, onTap: () => open(const QuizScreen(title: 'Sporcuyu bul', questions: _players))),
          SettingRow('Takımı bul', note: 'İpucundan takımı tanı.', icon: Icons.shield_outlined, onTap: () => open(const QuizScreen(title: 'Takımı bul', questions: _teams))),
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

typedef _Q = (String, List<String>);

// İlk seçenek doğru cevaptır; ekranda karıştırılır.
const _general = <_Q>[
  ('Basketbolda bir takım sahada kaç oyuncuyla oynar?', ['5', '6', '7', '11']),
  ('Voleybolda bir takım sahada kaç oyuncuyla oynar?', ['6', '5', '7', '8']),
  ('Beyzbolda bir vuruş sırası kaç yarıdan oluşur?', ['2', '1', '3', '4']),
  ('Normal sürede bir futbol maçı kaç dakikadır?', ['90', '80', '100', '120']),
  ('Formula 1’de damalı bayrak neyi gösterir?', ['Yarışın bitişi', 'Pit girişi', 'Ceza', 'Güvenlik aracı']),
  ('Futbolda bir oyuncunun aynı maçta üç gol atmasına ne denir?', ['Hat-trick', 'Dripling', 'Rövanş', 'Asist']),
  ('Maraton koşusu yaklaşık kaç kilometredir?', ['42', '30', '36', '50']),
  ('Olimpiyat bayrağında kaç halka vardır?', ['5', '4', '6', '7']),
  ('Basketbolda serbest atış kaç sayıdır?', ['1', '2', '3', '4']),
  ('Yaz Olimpiyatları kaç yılda bir yapılır?', ['4', '2', '3', '5']),
  ('Hangi yüzme stilinde sporcu sırtüstü yarışır?', ['Sırtüstü', 'Kelebek', 'Kurbağalama', 'Serbest']),
  ('Futbolda kalecinin ceza sahası dışında topu elle tutması nedir?', ['Faul', 'Taç', 'Korner', 'Gol']),
  ('Teniste rakibin dokunamadığı sayı getiren servise ne denir?', ['As', 'Vole', 'Smaç', 'Lob']),
  ('Beyzbolda topa vurup sahayı aşırtmaya ne denir?', ['Tam tur vuruşu', 'Faul', 'Taç', 'Smaç']),
  ('Buz hokeyinde top yerine ne kullanılır?', ['Pak', 'Disk atış', 'Tüylü top', 'Gülle']),
];
const _players = <_Q>[
  ('2022 Dünya Kupası’nı kazanan Arjantin’in kaptanı kimdi?', ['Lionel Messi', 'Luka Modrić', 'Neymar', 'Harry Kane']),
  ('NBA’de çengel atışıyla ünlenen efsane pivot kim?', ['Kareem Abdul-Jabbar', 'Kobe Bryant', 'Larry Bird', 'Steve Nash']),
  ('Formula 1’de “Buz Adam” lakaplı pilot kim?', ['Kimi Räikkönen', 'Fernando Alonso', 'Jenson Button', 'Sebastian Vettel']),
  ('Teniste “Toprağın Kralı” kime denir?', ['Rafael Nadal', 'Roger Federer', 'Novak Djokovic', 'Andy Murray']),
  ('New York Yankees’in “Kaptan” lakaplı efsanesi kim?', ['Derek Jeter', 'Barry Bonds', 'Mike Trout', 'Shohei Ohtani']),
  ('100 metre dünya rekorunu 9,58 saniyeyle kıran atlet kim?', ['Usain Bolt', 'Tyson Gay', 'Yohan Blake', 'Carl Lewis']),
  ('Olimpiyatlarda en çok altın madalya kazanan yüzücü kim?', ['Michael Phelps', 'Mark Spitz', 'Ian Thorpe', 'Ryan Lochte']),
  ('“Cep Herkülü” lakaplı Türk halterci kim?', ['Naim Süleymanoğlu', 'Halil Mutlu', 'Taner Sağır', 'Hafız Süleymanoğlu']),
];
const _teams = <_Q>[
  ('Anfield hangi kulübün evidir?', ['Liverpool', 'Arsenal', 'Chelsea', 'Everton']),
  ('Camp Nou hangi kulübün evidir?', ['Barcelona', 'Milan', 'Ajax', 'Benfica']),
  ('TD Garden’da iç saha maçlarını oynayan NBA takımı hangisi?', ['Boston Celtics', 'Miami Heat', 'Phoenix Suns', 'Dallas Mavericks']),
  ('MLB’de “Bronx Bombers” lakaplı takım hangisi?', ['Yankees', 'Dodgers', 'Cubs', 'Red Sox']),
  ('2000 yılında UEFA Kupası’nı kazanan Türk takımı hangisi?', ['Galatasaray', 'Fenerbahçe', 'Beşiktaş', 'Trabzonspor']),
  ('Bordo mavi renkleri olan Karadeniz takımı hangisi?', ['Trabzonspor', 'Samsunspor', 'Rizespor', 'Giresunspor']),
  ('Kırmızı arabalarıyla bilinen İtalyan Formula 1 takımı hangisi?', ['Ferrari', 'McLaren', 'Williams', 'Mercedes']),
  ('“Kara Kartallar” hangi takımın lakabıdır?', ['Beşiktaş', 'Ankaragücü', 'Eskişehirspor', 'Altay']),
];

class QuizScreen extends ConsumerStatefulWidget {
  const QuizScreen({super.key, required this.title, required this.questions, this.reward = false});
  final String title;
  final List<_Q> questions;
  final bool reward;
  @override
  ConsumerState<QuizScreen> createState() => _QuizState();
}

class _QuizState extends ConsumerState<QuizScreen> {
  static const _count = 5;
  late List<(String, List<String>, String)> _round;
  int _at = 0, _score = 0;
  String? _picked;
  bool _saveFailed = false;

  @override
  void initState() {
    super.initState();
    _deal();
  }

  void _deal() {
    _round = [for (final q in ([...widget.questions]..shuffle()).take(_count)) (q.$1, [...q.$2]..shuffle(), q.$2.first)];
    _at = _score = 0;
    _picked = null;
    _saveFailed = false;
  }

  Future<void> _answer(String a) async {
    if (_picked != null) return;
    setState(() {
      _picked = a;
      if (a == _round[_at].$3) _score++;
    });
    await Future<void>.delayed(const Duration(milliseconds: 950));
    if (!mounted) return;
    setState(() {
      _at++;
      _picked = null;
    });
    if (_at < _count || !widget.reward) return;
    try {
      await ref.read(gameRepositoryProvider).recordQuiz(_score);
      ref.invalidate(gameStatsProvider);
      ref.read(gamificationProvider.notifier).track('daily_quiz');
    } catch (_) {
      if (mounted) setState(() => _saveFailed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    if (_at >= _count) {
      final note = _saveFailed ? 'Sonuç kaydedilemedi. Bağlantını kontrol et.' : !widget.reward ? 'Bir tur daha oynayabilirsin.' : _score >= 3 ? 'Ödülün hesabına eklendi.' : '3 doğruyla ödül kazanırsın.';
      return Scaffold(
        appBar: PageHeader(title: widget.title),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('$_score / $_count', style: display(84, color: c.primary, height: 1)),
              const SizedBox(height: 8),
              Text(note, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
              const SizedBox(height: 26),
              SizedBox(width: double.infinity, child: FilledButton(onPressed: () => setState(_deal), child: const Text('Yeniden oyna'))),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Oyunlara dön')),
            ]),
          ),
        ),
      );
    }
    final q = _round[_at];
    return Scaffold(
      appBar: PageHeader(title: widget.title),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 28), children: [
        Row(children: [
          for (var i = 0; i < _count; i++) Expanded(child: Container(height: 6, margin: const EdgeInsets.symmetric(horizontal: 2), decoration: BoxDecoration(color: i <= _at ? c.primary : c.outlineVariant, borderRadius: BorderRadius.circular(3)))),
        ]),
        const SizedBox(height: 10),
        Text('Soru ${_at + 1}, $_score doğru', style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: c.onSurfaceVariant)),
        const SizedBox(height: 22),
        Text(q.$1, style: display(30)),
        const SizedBox(height: 24),
        for (final a in q.$2)
          Builder(builder: (_) {
            final right = _picked != null && a == q.$3, wrong = _picked == a && a != q.$3;
            final fill = right ? const Color(0xFF1F6B3A) : wrong ? c.error : c.surface;
            final text = right || wrong ? Colors.white : c.onSurface;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: fill,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: right || wrong ? fill : c.outline, width: 1.5)),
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
          await ref.read(gameRepositoryProvider).recordReaction(_ms);
          ref.invalidate(gameStatsProvider);
        } catch (_) {
          if (mounted) showMessage(context, 'Süren kaydedilemedi. Bağlantını kontrol et.');
        }
      default:
        setState(() => _s = _Light.wait);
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
