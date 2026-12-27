import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/bb.dart';
import '../../providers/app_settings_provider.dart';
import '../../providers/user_provider.dart';
import '../../services/free_sports_api.dart';
import '../live_scores/match_data.dart';
import '../live_scores/match_providers.dart';
import '../profile/data/game_repository.dart';

typedef _Line = ({String text, bool mine, String route});

/// Anahtar sözcüklerle çalışan uygulama rehberi; yapay zekâ servisi kullanmaz.
class AiAssistantScreen extends ConsumerStatefulWidget {
  const AiAssistantScreen({super.key});
  @override
  ConsumerState<AiAssistantScreen> createState() => _AssistantState();
}

class _AssistantState extends ConsumerState<AiAssistantScreen> {
  static const _quick = ['Bugün hangi maçlar var?', 'Profilimin durumu', 'Neler yapabilirim?', 'Bildirimleri ayarla'];
  static const _places = <(List<String>, String, String)>[
    (['bildirim'], '/settings/notifications', 'Bildirimlerini buradan açıp kapatabilirsin.'),
    (['görünüm', 'tema', 'koyu', 'yazı boyutu'], '/settings/appearance', 'Açık ve koyu görünümle yazı boyutu burada.'),
    (['gizli', 'engel'], '/settings/privacy', 'Hesabını gizlemek ve engellediklerini görmek için buraya gir.'),
    (['şifre', 'e-posta', 'hesabımı sil', 'hesap'], '/settings/account', 'Hesap ayarların burada.'),
    (['hikâye', 'hikaye'], '/story/create', 'Yeni hikâyeni buradan paylaşabilirsin.'),
    (['video', 'reels'], '/reels/create', 'Kısa videonu buradan paylaşabilirsin.'),
    (['gönderi', 'paylaş', 'fotoğraf'], '/create', 'Yeni gönderini buradan yazabilirsin.'),
    (['mesaj', 'sohbet'], '/messages', 'Mesajların burada.'),
    (['topluluk', 'grup', 'kulüp'], '/communities', 'Toplulukları burada bulur ya da kendin kurarsın.'),
    (['haber', 'gündem'], '/news-hub', 'Güncel spor haberleri burada.'),
    (['antrenman', 'fitness', 'koşu', 'kondisyon'], '/fitness', 'Antrenmanlarını burada kaydedip haftalık hedefini izleyebilirsin.'),
    (['takım', 'favori', 'spor seç'], '/sports-following', 'Sporlarını ve takımlarını buradan seçersin.'),
    (['görev', 'ödül', 'puan'], '/missions', 'Puan kazandıran görevler burada.'),
    (['mağaza', 'çerçeve', 'rozet'], '/store', 'Çerçeve, kapak ve rozetler burada.'),
    (['başarım'], '/achievements', 'Başarımların burada.'),
    (['oyun'], '/game', 'Oyunlar burada.'),
    (['eşleş', 'arkadaş bul', 'eş sporcu', 'tanış'], '/fan-match', 'Sana benzeyen sporseverlerle burada tanışırsın.'),
    (['davet'], '/referral', 'Davet kodun burada.'),
    (['ara', 'bul'], '/search', 'Kişi, gönderi ve konu araması burada.'),
    (['destek', 'yardım', 'sorun', 'hata', 'şikâyet', 'şikayet'], '/support-center', 'Ekibimize buradan yazabilirsin.'),
  ];
  final _lines = <_Line>[(text: 'Merhaba. Maçları sorabilir ya da uygulamada aradığın şeyi yazabilirsin, seni yerine götüreyim.', mine: false, route: '')];
  final _text = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<_Line> _matches() async {
    final hide = ref.read(appSettingsProvider).spoilerMode;
    try {
      final all = await FreeSportsApi.footballForDate(turkeyToday());
      final mine = ref.read(userProfileProvider).favoriteTeams;
      bool fav(EspnEvent e) => mine.any((t) => teamKey(t) == teamKey(e.home) || teamKey(t) == teamKey(e.away));
      int rank(EspnEvent e) => fav(e) ? 0 : e.live ? 1 : 2;
      final list = [...all]..sort((a, b) => rank(a).compareTo(rank(b)));
      if (list.isEmpty) return (text: 'Bugün için listelenen bir futbol maçı yok. Diğer sporlara Maçlar ekranından bakabilirsin.', mine: false, route: '/live-scores');
      final lines = [for (final e in list.take(5)) '${e.home} – ${e.away}: ${hide && (e.live || e.completed) ? 'skor gizli' : e.live || e.completed ? '${e.homeScore}–${e.awayScore}, ${matchClock(e, long: true)}' : matchClock(e, long: true)}'];
      return (text: 'Bugün ${all.length} futbol maçı var:\n${lines.join('\n')}', mine: false, route: '/live-scores');
    } catch (_) {
      return (text: 'Maçlara şu an ulaşamadım. Bağlantını kontrol edip tekrar sor.', mine: false, route: '');
    }
  }

  Future<_Line> _answer(String q) async {
    final t = q.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase();
    if (t.contains('maç') || t.contains('skor') || t.contains('fikstür')) return _matches();
    if (t.contains('profil')) {
      final me = ref.read(userProfileProvider), g = ref.read(gameStatsProvider).valueOrNull ?? const GameStats();
      return (text: 'Seviyen ${g.level}, ${g.bp} puanın var ve ${g.streak} gündür üst üste geliyorsun. ${me.favoriteTeams.isEmpty ? 'Henüz takım seçmemişsin.' : 'Takımların: ${me.favoriteTeams.join(', ')}.'}', mine: false, route: '/profile-edit');
    }
    for (final p in _places) {
      if (p.$1.any(t.contains)) return (text: p.$3, mine: false, route: p.$2);
    }
    if (RegExp(r'^(selam|merhaba|naber|nasılsın|sa\b)').hasMatch(t)) return (text: 'Merhaba, buradayım. Ne aramıştın?', mine: false, route: '');
    return (text: 'Bunu bilmiyorum. Maçlar, haberler, mesajlar, topluluklar, antrenman, görevler ve ayarlar konusunda yardımcı olabilirim.', mine: false, route: '');
  }

  Future<void> _ask(String q) async {
    if (q.trim().isEmpty || _busy) return;
    _text.clear();
    setState(() {
      _lines.insert(0, (text: q.trim(), mine: true, route: ''));
      _busy = true;
    });
    final a = await _answer(q);
    if (!mounted) return;
    setState(() {
      _lines.insert(0, a);
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: const PageHeader(title: 'Yardımcı'),
      body: Column(children: [
        Expanded(
          child: ListView.builder(
            reverse: true,
            padding: const EdgeInsets.all(16),
            itemCount: _lines.length,
            itemBuilder: (_, i) {
              final l = _lines[i];
              return Align(
                alignment: l.mine ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .84),
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.fromLTRB(15, 11, 15, 11),
                  decoration: BoxDecoration(color: l.mine ? c.primary : c.surfaceContainerLow, borderRadius: BorderRadius.circular(18)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(l.text, style: TextStyle(fontSize: 16, height: 1.4, color: l.mine ? c.onPrimary : c.onSurface)),
                    if (l.route.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(0, 42)), onPressed: () => context.push(l.route), child: const Text('Beni götür'))),
                  ]),
                ),
              );
            },
          ),
        ),
        if (_busy) const LinearProgressIndicator(),
        SizedBox(
          height: 50,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [for (final q in _quick) Padding(padding: const EdgeInsets.only(right: 8), child: ActionChip(label: Text(q), onPressed: () => _ask(q)))]),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 6, 8),
            child: Row(children: [
              Expanded(child: TextField(controller: _text, textCapitalization: TextCapitalization.sentences, textInputAction: TextInputAction.send, decoration: const InputDecoration(hintText: 'Ne arıyorsun?'), onSubmitted: _ask)),
              const SizedBox(width: 4),
              IconButton.filled(tooltip: 'Sor', onPressed: () => _ask(_text.text), icon: const Icon(Icons.arrow_upward_rounded)),
            ]),
          ),
        ),
      ]),
    );
  }
}
