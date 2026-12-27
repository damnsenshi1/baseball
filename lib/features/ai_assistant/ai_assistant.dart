import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/tokens.dart';
import '../../providers/user_provider.dart';
import '../../providers/app_settings_provider.dart';
import '../profile/data/game_repository.dart';
import '../v23/v23_social_repository.dart';
import '../../services/free_sports_api.dart';

/// Modül 20 — BASEBALL AI asistanı: tool-calling mimarisi.
///
/// `AiTool` arayüzü gerçek bir LLM sağlayıcısına (OpenAI, Gemini vb.)
/// bağlanmaya hazırdır: sağlayıcı yanıtındaki tool çağrıları
/// `AiToolRegistry.dispatch` ile çalıştırılır. API anahtarı
/// `SportsApiConfig` benzeri şekilde config üzerinden verilir.
abstract class AiTool {
  String get name;
  String get description;

  Future<AiToolResult> run(Map<String, String> args, AiToolContext context);
}

class AiToolContext {
  const AiToolContext({required this.ref, required this.buildContext});

  final WidgetRef ref;
  final BuildContext buildContext;
}

class AiToolResult {
  const AiToolResult(this.message, {this.handled = true});

  final String message;
  final bool handled;
}

/// Uygulama içi navigasyon tool'u.
class NavigateTool implements AiTool {
  @override
  String get name => 'navigate';

  @override
  String get description =>
      'Kullanıcıyı uygulama içinde bir ekrana götürür. args: {route}';

  static const routes = <String, String>{
    'profil': '/profile-edit',
    'ayarlar': '/settings',
    'görünüm': '/settings/appearance',
    'tema': '/settings/appearance',
    'mesaj': '/messages',
    'görev': '/daily-quests',
    'başarım': '/achievements',
    'pasaport': '/fan-passport',
    'kimlik': '/fan-passport',
    'topluluk': '/communities',
    'reels': '/reels',
    'arama': '/search',
    'maç': '/football-matches',
    'haber': '/news-hub',
    'mağaza': '/store',
    'destek': '/support',
    'fitness': '/fitness',
    'antrenman': '/fitness',
    'espor': '/news-hub',
    'e-spor': '/news-hub',
    'canlı skor': '/live-scores',
  };

  @override
  Future<AiToolResult> run(
      Map<String, String> args, AiToolContext context) async {
    final route = args['route'];
    if (route == null) {
      return const AiToolResult('Nereye gitmek istediğini anlayamadım.',
          handled: false);
    }
    context.buildContext.push(route);
    return AiToolResult('Seni oraya götürüyorum: $route');
  }
}

/// Profil bilgisi tool'u.
class ProfileInfoTool implements AiTool {
  @override
  String get name => 'profile_info';

  @override
  String get description => 'Kullanıcının profil ve oyun istatistiklerini verir.';

  @override
  Future<AiToolResult> run(
      Map<String, String> args, AiToolContext context) async {
    final profile = context.ref.read(userProfileProvider);
    final game = context.ref.read(gameStatsProvider).valueOrNull;
    return AiToolResult(
      '${profile.displayName.isEmpty ? 'Taraftar' : profile.displayName} '
      '(@${profile.username})\n'
      'Seviye: ${game?.level ?? 1} · XP: ${game?.xp ?? 0} · BP: ${game?.bp ?? 0}\n'
      'Tahmin isabeti: %${profile.accuracy.toStringAsFixed(0)} '
      '(${profile.correctPredictions}/${profile.totalPredictions})\n'
      'Favori takımlar: ${profile.favoriteTeams.isEmpty ? '—' : profile.favoriteTeams.join(', ')}',
    );
  }
}

class AiToolRegistry {
  AiToolRegistry(this.tools);

  final List<AiTool> tools;

  Future<AiToolResult> dispatch(
      String toolName, Map<String, String> args, AiToolContext context) {
    final tool = tools.firstWhere(
      (t) => t.name == toolName,
      orElse: () => throw ArgumentError('Bilinmeyen tool: $toolName'),
    );
    return tool.run(args, context);
  }
}

final aiToolRegistryProvider = Provider<AiToolRegistry>(
  (ref) => AiToolRegistry([NavigateTool(), ProfileInfoTool()]),
);

class _ChatMessage {
  const _ChatMessage(this.text, {required this.fromUser});

  final String text;
  final bool fromUser;
}

/// BASEBALL AI sohbet ekranı. LLM anahtarı yapılandırılmadığında
/// kural tabanlı yerel asistan çalışır; tool çağrıları aynı mimariden geçer.
class AiAssistantScreen extends ConsumerStatefulWidget {
  const AiAssistantScreen({super.key});

  @override
  ConsumerState<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends ConsumerState<AiAssistantScreen> {
  final _messages = <_ChatMessage>[
    const _ChatMessage(
      'Selam! Ben BASEBALL AI. Spor gündemi, maçlar, profilin ve uygulama içinde ihtiyacın olan yerde yanındayım.',
      fromUser: false,
    ),
  ];
  final _input = TextEditingController();
  final _scroll = ScrollController();

  Future<List<Map<String,dynamic>>> _followed() async {
    try{return await ref.read(v23SocialRepositoryProvider).followedEntities();}catch(_){return const [];}
  }

  Future<String> _personalBrief() async {
    final profile=ref.read(userProfileProvider);
    final followed=await _followed();
    final labels=<String>{...profile.interests,...followed.take(6).map((e)=>(e['label']??e['entity_key']??'').toString()).where((e)=>e.isNotEmpty)}.toList();
    final focus=labels.isEmpty?'henüz spor seçmedin':labels.take(5).join(', ');
    return 'Sana göre odak: $focus. İstersen canlı maç, gündem, spor kültürü, fitness veya topluluklardan birine bakalım.';
  }

  Future<String> _liveBrief() async {
    final spoiler=ref.read(appSettingsProvider).spoilerMode;
    final followed=await _followed();
    final sportLabels=followed.where((e)=>(e['entity_type']??'')=='sport').map((e)=>(e['label']??'').toString().toLowerCase()).join(' ');
    String sport='soccer',league='tur.1';
    if(sportLabels.contains('basket')){sport='basketball';league='nba';}
    else if(sportLabels.contains('baseball')){sport='baseball';league='mlb';}
    else if(sportLabels.contains('formula')||sportLabels.contains('motor')){sport='racing';league='f1';}
    try{
      final events=await FreeSportsApi.scoreboard(sport,league);
      if(events.isEmpty)return 'Şu an seçili spor odağında listelenecek karşılaşma bulamadım. Canlı Merkezi’nden diğer liglere de bakabiliriz.';
      final lines=events.take(4).map((e){
        final started=e.live||e.completed||e.homeScore.isNotEmpty||e.awayScore.isNotEmpty;
        final score=spoiler&&started?' • skor gizli':e.homeScore.isEmpty&&e.awayScore.isEmpty?'':' ${e.homeScore}-${e.awayScore}';
        return '• ${e.home} – ${e.away}$score • ${e.statusDetail.isEmpty?e.status:e.statusDetail}';
      }).join('\n');
      return 'Şu an öne çıkanlar:\n$lines\n\nCanlı Merkezi’ni açmamı istersen “canlı skorları aç” yaz.';
    }catch(_){return 'Canlı skor servisine şu an ulaşamadım; son önbellek de yok. Canlı Merkezi’nden tekrar deneyebilirsin.';}
  }

  Future<void> _handle(String text) async {
    final query = text.trim();
    if (query.isEmpty) return;
    setState(() => _messages.add(_ChatMessage(query, fromUser: true)));
    _input.clear();

    final registry = ref.read(aiToolRegistryProvider);
    final ctx = AiToolContext(ref: ref, buildContext: context);
    final lower = query.toLowerCase();

    String reply;
    try {
      if (lower.contains('profil') &&
          (lower.contains('göster') ||
              lower.contains('bilgi') ||
              lower.contains('istatistik'))) {
        reply = (await registry.dispatch('profile_info', const {}, ctx)).message;
      } else {
        final routeKey = NavigateTool.routes.keys
            .where((k) => lower.contains(k))
            .toList();
        if (routeKey.isNotEmpty &&
            (lower.contains('git') ||
                lower.contains('aç') ||
                lower.contains('göster') ||
                lower.contains('götür'))) {
          reply = (await registry.dispatch(
            'navigate',
            {'route': NavigateTool.routes[routeKey.first]!},
            ctx,
          ))
              .message;
        } else if (lower.contains('maç') || lower.contains('skor') || lower.contains('canlı')) {
          reply = await _liveBrief();
        } else if (lower.contains('merhaba') || lower.contains('selam') || lower.contains('naber') || lower.contains('nasılsın')) {
          reply = 'Selam 👋 ${await _personalBrief()}';
        } else {
          reply = _localSportsReply(query);
        }
      }
    } catch (_) {
      reply = 'İşlem şu anda tamamlanamadı. Biraz sonra tekrar deneyebilirsin.';
    }

    if (!mounted) return;
    setState(() => _messages.add(_ChatMessage(reply, fromUser: false)));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: AppTokens.animNormal, curve: Curves.easeOut);
      }
    });
  }

  String _localSportsReply(String query) {
    final q=query.toLowerCase();
    if(q.length<4)return 'Buradayım 😄 Spor gündemi, maçlar, fitness, e-spor, topluluklar veya uygulamadaki özellikler hakkında sorabilirsin.';
    if(q.contains('fitness')||q.contains('protein')||q.contains('antrenman'))return 'Fitness Lab tarafında program, hareket ve beslenme rehberini birlikte kullanabiliriz. Hedefini (kas, güç, yağ kaybı veya kondisyon) yazarsan sana uygun başlangıç yolunu anlatırım; “Fitness Lab’i aç” dersen doğrudan götürürüm.';
    if(q.contains('espor')||q.contains('e-spor')||q.contains('valorant')||q.contains('cs2')||q.contains('lol'))return 'E-spor gündemini takip edebilir, Valorant/CS2/LoL gibi oyunlar hakkında konuşabiliriz. “E-spor gündemini aç” dersen haber merkezini açarım.';
    if(q.contains('futbol')||q.contains('basketbol')||q.contains('tenis')||q.contains('ufc'))return 'Bu spor hakkında gündem, maç ve topluluk tarafında yardımcı olabilirim. Takım, sporcu veya organizasyon adını da yazarsan ne aradığını daha iyi daraltırım.';
    if(q.contains('ne yapabili')||q.contains('yardım'))return 'Ben sadece menü açan bir bot değilim: spor konularında sohbet ederim, profil istatistiklerini yorumlarım ve gerektiğinde seni maçlar, gündem, topluluk, fitness, mağaza veya görevler gibi uygulama ekranlarına götürürüm.';
    return 'Seni anladım. “${query.length>80?query.substring(0,80):query}” konusunda biraz daha bağlam verirsen spor tarafında yorumlayayım; istersen ilgili BASEBALL ekranına da götürebilirim.';
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('BASEBALL AI')),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: scheme.outlineVariant))),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              ActionChip(avatar: const Icon(Icons.sports_score, size: 18), label: const Text('Bugünkü maçlar'), onPressed: () => _handle('maçlara git')),
              ActionChip(avatar: const Icon(Icons.newspaper, size: 18), label: const Text('Gündemi aç'), onPressed: () => _handle('haberlere git')),
              ActionChip(avatar: const Icon(Icons.person_search, size: 18), label: const Text('Profilimi analiz et'), onPressed: () => _handle('profil bilgilerimi göster')),
              ActionChip(avatar: const Icon(Icons.groups_2_outlined, size: 18), label: const Text('Topluluklar'), onPressed: () => _handle('topluluklara git')),
              ActionChip(avatar: const Icon(Icons.sports_esports_outlined, size: 18), label: const Text('Görevler'), onPressed: () => _handle('görevlere git')),
            ]),
          ),
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.all(AppTokens.s16),
              itemCount: _messages.length,
              itemBuilder: (_, i) {
                final m = _messages[i];
                return Align(
                  alignment: m.fromUser
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    padding: const EdgeInsets.all(AppTokens.s12),
                    constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(context).width * .78),
                    decoration: BoxDecoration(
                      color: m.fromUser
                          ? scheme.primaryContainer
                          : scheme.surfaceContainerHigh,
                      borderRadius: AppTokens.brMd,
                    ),
                    child: Text(m.text),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(AppTokens.s8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      decoration: const InputDecoration(
                          hintText: 'BASEBALL AI\'a sor...'),
                      onSubmitted: _handle,
                    ),
                  ),
                  const SizedBox(width: AppTokens.s8),
                  IconButton.filled(
                    onPressed: () => _handle(_input.text),
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
