import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../features/profile/data/game_repository.dart';
import '../providers/user_provider.dart';
import '../providers/app_settings_provider.dart';
import 'package:go_router/go_router.dart';

class GameCenterScreen extends ConsumerWidget {
  const GameCenterScreen({super.key});
  @override
  Widget build(BuildContext c, WidgetRef ref) {
    final g = ref.watch(gameStatsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Oyun Merkezi'),actions:[IconButton(onPressed:()=>c.push('/store'),tooltip:'Mağaza',icon:const Icon(Icons.shopping_bag_outlined)),IconButton(onPressed:()=>c.push('/profile-customize'),tooltip:'Stüdyo',icon:const Icon(Icons.auto_awesome_outlined))]),
      body: g.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Oyun verisi yüklenemedi: $e')),
        data: (x) => RefreshIndicator(
          onRefresh: () async => ref.invalidate(gameStatsProvider),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Theme.of(c).colorScheme.primary,
                      Theme.of(c).colorScheme.tertiary,
                    ],
                  ),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 28,
                          backgroundColor: Colors.white24,
                          child: Text(
                            '${x.level}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'SEVİYE',
                                style: TextStyle(color: Colors.white70),
                              ),
                              Text(
                                '${x.xp} XP',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 24,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '${x.nextLevelXp} XP kaldı',
                          style: const TextStyle(color: Colors.white),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: LinearProgressIndicator(
                        value: x.progress,
                        minHeight: 12,
                        backgroundColor: Colors.white24,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '🪙 ${x.bp} BP',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '🔥 ${x.streak} günlük seri',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              LayoutBuilder(builder:(context,b){final compact=b.maxWidth<700;final actions=[(Icons.storefront_rounded,'Mağaza','BP ile kozmetik al','/store'),(Icons.auto_awesome_rounded,'Stüdyo','Profilini tasarla','/profile-customize'),(Icons.task_alt_rounded,'Görevler','BP ve XP kazan','/missions')];Widget card(dynamic a)=>Padding(padding:const EdgeInsets.symmetric(horizontal:5,vertical:4),child:Material(color:Theme.of(context).colorScheme.surfaceContainerHigh,borderRadius:BorderRadius.circular(20),clipBehavior:Clip.antiAlias,child:InkWell(onTap:()=>context.push(a.$4),child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Container(width:44,height:44,decoration:BoxDecoration(color:Theme.of(context).colorScheme.primary.withValues(alpha:.14),borderRadius:BorderRadius.circular(14)),child:Icon(a.$1,color:Theme.of(context).colorScheme.primary)),const SizedBox(height:12),Text(a.$2,style:const TextStyle(fontWeight:FontWeight.w900,fontSize:16)),Text(a.$3,style:TextStyle(fontSize:11,color:Theme.of(context).colorScheme.onSurfaceVariant))])))));if(compact)return Column(children:[for(final a in actions)SizedBox(width:double.infinity,child:card(a))]);return Row(children:[for(final a in actions)Expanded(child:card(a))]);}),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: _metric(
                      Icons.bolt,
                      'En iyi refleks',
                      x.bestReaction == 0 ? '—' : '${x.bestReaction} ms',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _metric(
                      Icons.quiz,
                      'Quiz rekoru',
                      '${x.quizBest}/5',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _metric(
                      Icons.sports_esports,
                      'Oyun',
                      '${x.gamesPlayed}',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('Mini oyunlar',style:TextStyle(fontSize:22,fontWeight:FontWeight.w900)),Text('Oyna, görevleri tamamla ve mağaza için BP biriktir.',style:TextStyle(color:Theme.of(c).colorScheme.onSurfaceVariant,fontSize:12))])),FilledButton.tonalIcon(onPressed:()=>c.push('/missions'),icon:const Icon(Icons.bolt_rounded),label:const Text('BP Kazan'))]),
              const SizedBox(height: 10),
              _game(
                c,
                Icons.quiz_outlined,
                'Spor Quiz',
                '5 soru • seri yap • XP ve BP kazan',
                () => Navigator.push(
                  c,
                  MaterialPageRoute(builder: (_) => const SportsQuizScreen()),
                ),
              ),
              _game(
                c,
                Icons.bolt,
                'Refleks Arenası',
                'Işığı bekle • rekorunu kır • ödül kazan',
                () => Navigator.push(
                  c,
                  MaterialPageRoute(builder: (_) => const ReactionGameScreen()),
                ),
              ),
              _game(c, Icons.stadium_outlined, 'Canlı Futbol / Skor Tahmini', 'BASEBALL Sports Data • gerçek günlük maçlar • Avrupa elemeleri', () => c.push('/football-matches')),
              _game(c, Icons.person_search_outlined, 'Sporcuyu Tahmin Et', 'İpuçlarından doğru seçeneği bul', () => Navigator.push(c, MaterialPageRoute(builder: (_) => const QuickPickGame(title:'Sporcuyu Tahmin Et', icon:Icons.person_search_outlined)))),
              _game(c, Icons.shield_outlined, 'Takımı Tahmin Et', 'Kulüp kültürünü ne kadar biliyorsun?', () => Navigator.push(c, MaterialPageRoute(builder: (_) => const QuickPickGame(title:'Takımı Tahmin Et', icon:Icons.shield_outlined)))),
              const SizedBox(height: 18),
              Row(children:[Expanded(child:FilledButton.icon(onPressed:()=>c.push('/missions'),icon:const Icon(Icons.task_alt),label:const Text('Görevler'))),const SizedBox(width:10),Expanded(child:OutlinedButton.icon(onPressed:()=>c.push('/store'),icon:const Icon(Icons.storefront),label:const Text('Mağaza')))]),
              const SizedBox(height: 18),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: const Text('Football-Data bağlantısı hazır'),
                  subtitle: const Text(
                    'Gerçek maçlar Football-Data üzerinden çekilir. API anahtarını --dart-define ile ver; oyun ödülleri günlük limitli kalır.',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _metric(IconData i, String a, String b) => Card(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 10),
      child: Column(
        children: [
          Icon(i),
          const SizedBox(height: 8),
          Text(
            b,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
          Text(
            a,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11, color: Colors.grey),
          ),
        ],
      ),
    ),
  );
  static Widget _game(
    BuildContext c,
    IconData i,
    String t,
    String s,
    VoidCallback tap,
  ) => Card(
    child: ListTile(
      contentPadding: const EdgeInsets.all(14),
      leading: CircleAvatar(radius: 26, child: Icon(i)),
      title: Text(
        t,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
      ),
      subtitle: Text(s),
      trailing: const Icon(Icons.chevron_right),
      onTap: tap,
    ),
  );
}

class SportsQuizScreen extends ConsumerStatefulWidget {
  const SportsQuizScreen({super.key});
  @override
  ConsumerState<SportsQuizScreen> createState() => _Quiz();
}

class _Quiz extends ConsumerState<SportsQuizScreen> {
  static const qs = [
    (
      'Bir basketbol takımında sahada kaç oyuncu bulunur?',
      ['5', '6', '7', '11'],
      0,
    ),
    (
      'Baseball oyununda bir inning kaç yarıdan oluşur?',
      ['1', '2', '3', '4'],
      1,
    ),
    (
      'Teniste 40-40 skoruna ne denir?',
      ['Tie-break', 'Deuce', 'Set point', 'Ace'],
      1,
    ),
    (
      'Futbolda normal maç süresi kaç dakikadır?',
      ['80', '90', '100', '120'],
      1,
    ),
    (
      'Formula 1’de damalı bayrak neyi belirtir?',
      ['Pit girişi', 'Yarışın bitişi', 'Ceza', 'Güvenlik aracı'],
      1,
    ),
  ];
  int index = 0, score = 0;
  int? picked;
  bool busy = false;
  Future<void> answer(int i) async {
    if (busy) return;
    setState(() {
      picked = i;
      busy = true;
      if (i == qs[index].$3) score++;
    });
    await Future.delayed(const Duration(milliseconds: 650));
    if (!mounted) return;
    if (index < qs.length - 1) {
      setState(() {
        index++;
        picked = null;
        busy = false;
      });
    } else {
      await finish();
    }
  }

  Future<void> finish() async {
    try {
      await ref.read(gameRepositoryProvider).recordQuiz(score);
      ref.invalidate(gameStatsProvider);
    } catch (_) {}
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (_) => AlertDialog(
        icon: Icon(
          score >= 4 ? Icons.emoji_events : Icons.sports_esports,
          size: 42,
        ),
        title: const Text('Tur tamamlandı'),
        content: Text(
          '$score / 5 doğru\n${score >= 3 ? 'XP ve BP ödülün işlendi.' : 'Bir tur daha dene, 3+ doğruyla ödül kazan.'}',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Tamam'),
          ),
        ],
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext c) {
    final q = qs[index];
    return Scaffold(
      appBar: AppBar(title: const Text('Spor Quiz')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Row(
            children: [
              Text(
                'Soru ${index + 1}/5',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              const Spacer(),
              Text('⭐ $score'),
            ],
          ),
          const SizedBox(height: 10),
          LinearProgressIndicator(value: (index + 1) / 5, minHeight: 8),
          const SizedBox(height: 28),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Text(
                q.$1,
                style: const TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w900,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
          const SizedBox(height: 18),
          ...List.generate(q.$2.length, (i) {
            final correct = picked != null && i == q.$3;
            final wrong = picked == i && i != q.$3;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: FilledButton.tonal(
                onPressed: busy ? null : () => answer(i),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.all(18),
                ),
                child: Row(
                  children: [
                    Expanded(child: Text(q.$2[i])),
                    if (correct) const Icon(Icons.check_circle),
                    if (wrong) const Icon(Icons.cancel),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

class ReactionGameScreen extends ConsumerStatefulWidget {
  const ReactionGameScreen({super.key});
  @override
  ConsumerState<ReactionGameScreen> createState() => _Reaction();
}

class _Reaction extends ConsumerState<ReactionGameScreen> {
  bool waiting = false, ready = false;
  DateTime? start;
  int? result;
  Timer? timer;
  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void begin() {
    timer?.cancel();
    setState(() {
      waiting = true;
      ready = false;
      result = null;
    });
    timer = Timer(Duration(milliseconds: 1200 + Random().nextInt(2200)), () {
      if (!mounted || !waiting) return;
      setState(() {
        ready = true;
        start = DateTime.now();
      });
    });
  }

  Future<void> tap() async {
    if (!waiting) {
      begin();
      return;
    }
    if (!ready) {
      timer?.cancel();
      setState(() {
        waiting = false;
        result = -1;
      });
      return;
    }
    final ms = DateTime.now().difference(start!).inMilliseconds;
    setState(() {
      waiting = false;
      ready = false;
      result = ms;
    });
    try {
      await ref.read(gameRepositoryProvider).recordReaction(ms);
      ref.invalidate(gameStatsProvider);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext c) {
    final scheme = Theme.of(c).colorScheme;
    final text = !waiting
        ? (result == null
              ? 'BAŞLA'
              : result == -1
              ? 'ÇOK ERKEN!'
              : '$result ms')
        : (ready ? 'ŞİMDİ!' : 'BEKLE…');
    return Scaffold(
      appBar: AppBar(title: const Text('Refleks Arenası')),
      body: InkWell(
        onTap: tap,
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                ready ? scheme.primaryContainer : scheme.surface,
                scheme.surface,
              ],
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 150,
                height: 150,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: ready
                      ? scheme.primary
                      : scheme.surfaceContainerHighest,
                ),
                child: Icon(
                  ready ? Icons.bolt : Icons.touch_app,
                  size: 72,
                  color: ready ? scheme.onPrimary : scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 28),
              Text(
                text,
                style: const TextStyle(
                  fontSize: 36,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                result != null && result! > 0
                    ? 'Dokun ve tekrar dene'
                    : waiting && !ready
                    ? 'Sinyal gelmeden dokunma'
                    : 'Ekrana dokun',
                style: const TextStyle(color: Colors.grey),
              ),
              if (result != null && result! > 0) ...[
                const SizedBox(height: 20),
                Text(
                  result! < 200
                      ? 'İnanılmaz refleks! ⚡'
                      : result! < 300
                      ? 'Çok hızlı! 🔥'
                      : result! < 450
                      ? 'Gayet iyi 👏'
                      : 'Bir tur daha! 🎯',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class ProfileCustomizeScreen extends ConsumerStatefulWidget{const ProfileCustomizeScreen({super.key});@override ConsumerState<ProfileCustomizeScreen> createState()=>_ProfileCustomizeScreenState();}
class _ProfileCustomizeScreenState extends ConsumerState<ProfileCustomizeScreen>{String theme='Gece Tribünü',frame='Klasik';bool loaded=false,saving=false;final themeMap=const {'BASEBALL':'baseball','Gece Tribünü':'night_stand','Saha Işıkları':'stadium_lights','Fenerbahçe':'fb_theme','Galatasaray':'gs_theme','Beşiktaş':'bjk_theme'};
 List<Color> colors()=>switch(theme){'Saha Işıkları'=>[const Color(0xff041713),const Color(0xff0b5d4b)],'Mavi Nabız'=>[const Color(0xff06162b),const Color(0xff0b63ce)],'Gece Tribünü'=>[const Color(0xff050a12),const Color(0xff102744)],_=>[const Color(0xff050a12),const Color(0xff0b4f6c)]};
 @override
 Widget build(BuildContext context) {
   final stats = ref.watch(gameStatsProvider).valueOrNull;
   final inv = ref.watch(inventoryProvider).valueOrNull ?? const <String>[];
   final user = ref.watch(userProfileProvider);
   final appPack = ref.watch(appSettingsProvider).themePack;
   if (!loaded && stats != null) {
     theme = stats.theme;
     frame = stats.frame;
     loaded = true;
   }

   final preview = Container(
     height: 430,
     padding: const EdgeInsets.all(22),
     decoration: BoxDecoration(
       gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors()),
       borderRadius: BorderRadius.circular(30),
     ),
     child: Stack(
       children: [
         Positioned(
           right: -20,
           top: -10,
           child: Icon(Icons.sports_soccer_rounded, size: 190, color: Colors.white.withValues(alpha: .055)),
         ),
         Column(
           crossAxisAlignment: CrossAxisAlignment.start,
           children: [
             const Row(children: [Icon(Icons.auto_awesome_rounded, color: Colors.white), SizedBox(width: 8), Text('CANLI PROFİL ÖNİZLEMESİ', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w900, letterSpacing: .8))]),
             const SizedBox(height: 118),
             Container(
               padding: EdgeInsets.all(frame == 'Klasik' ? 3 : 6),
               decoration: BoxDecoration(
                 shape: BoxShape.circle,
                 gradient: LinearGradient(colors: switch (frame) {
                   'Streak' => [Colors.cyanAccent, Colors.purpleAccent],
                   'Şampiyon' => [Colors.amber, Colors.orange],
                   'Ateş Serisi' => [Colors.deepOrange, Colors.yellow],
                   _ => [Colors.white70, Colors.white24],
                 }),
               ),
               child: CircleAvatar(
                 radius: 52,
                 backgroundImage: user.avatarUrl.isEmpty ? null : NetworkImage(user.avatarUrl),
                 child: user.avatarUrl.isEmpty ? Text(user.displayName.isEmpty ? '?' : user.displayName[0], style: const TextStyle(fontSize: 34)) : null,
               ),
             ),
             const SizedBox(height: 14),
             Text(user.displayName.isEmpty ? 'BASEBALL Taraftarı' : user.displayName, style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900)),
             Text('@${user.username}', style: const TextStyle(color: Colors.white70)),
             const SizedBox(height: 14),
             Wrap(spacing: 7, runSpacing: 7, children: [_glass(frame), _glass(theme), if (stats != null) _glass('LV.${stats.level} • ${stats.bp} BP')]),
           ],
         ),
       ],
     ),
   );

   final controls = Column(
     crossAxisAlignment: CrossAxisAlignment.start,
     children: [
       _section('Uygulama paketi', 'Tüm uygulamanın vurgu rengini ve yüzey karakterini değiştir.', Wrap(spacing: 8, runSpacing: 8, children: themeMap.entries.map((e) {
         final owned = e.value == 'baseball' || inv.contains(e.value);
         return ChoiceChip(avatar: Icon(owned ? Icons.palette_rounded : Icons.lock_rounded, size: 17), label: Text(e.key), selected: appPack == e.value, onSelected: owned ? (_) => ref.read(appSettingsProvider.notifier).setThemePack(e.value) : (_) => context.push('/store'));
       }).toList())),
       _section('Profil atmosferi', 'Kapak ve profil vitrininin havasını seç.', Wrap(spacing: 8, runSpacing: 8, children: ['Gece Tribünü', 'Saha Işıkları', 'Mavi Nabız'].map((x) => ChoiceChip(label: Text(x), selected: theme == x, onSelected: (_) => setState(() => theme = x))).toList())),
       _section('Avatar çerçevesi', 'Profil fotoğrafını koleksiyon çerçeveleriyle öne çıkar.', Wrap(spacing: 8, runSpacing: 8, children: ['Klasik', 'Streak', 'Şampiyon', 'Ateş Serisi'].map((x) => ChoiceChip(label: Text(x), selected: frame == x, onSelected: (_) => setState(() => frame = x))).toList())),
       const SizedBox(height: 8),
       SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: saving ? null : save, icon: const Icon(Icons.check_circle_rounded), label: Text(saving ? 'Kaydediliyor…' : 'Görünümü uygula'))),
       const SizedBox(height: 8),
       SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: () => context.push('/store'), icon: const Icon(Icons.storefront_rounded), label: const Text('Yeni kozmetikler keşfet'))),
     ],
   );

   return Scaffold(
     appBar: AppBar(title: const Text('Profil Stüdyosu'), actions: [IconButton(onPressed: () => context.push('/fan-card'), icon: const Icon(Icons.badge_rounded))]),
     body: LayoutBuilder(
       builder: (c, b) => SingleChildScrollView(
         padding: const EdgeInsets.all(18),
         child: b.maxWidth > 900
             ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(flex: 5, child: preview), const SizedBox(width: 18), Expanded(flex: 6, child: controls)])
             : Column(children: [preview, const SizedBox(height: 18), controls]),
       ),
     ),
   );
 }
 Widget _glass(String x)=>Container(padding:const EdgeInsets.symmetric(horizontal:11,vertical:7),decoration:BoxDecoration(color:Colors.black.withValues(alpha:.18),borderRadius:BorderRadius.circular(99),border:Border.all(color:Colors.white24)),child:Text(x,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w700,fontSize:12)));
 Widget _section(String title,String sub,Widget child)=>Container(width:double.infinity,margin:const EdgeInsets.only(bottom:12),padding:const EdgeInsets.all(18),decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerLow,borderRadius:BorderRadius.circular(22),border:Border.all(color:Theme.of(context).colorScheme.outlineVariant.withValues(alpha:.45))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:const TextStyle(fontSize:18,fontWeight:FontWeight.w900)),const SizedBox(height:3),Text(sub,style:TextStyle(color:Theme.of(context).colorScheme.onSurfaceVariant,fontSize:12)),const SizedBox(height:12),child]));
 Future<void> save()async{setState(()=>saving=true);try{await ref.read(gameRepositoryProvider).saveStyle(theme,frame);ref.invalidate(gameStatsProvider);if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Stüdyo görünümü uygulandı.')));}finally{if(mounted)setState(()=>saving=false);}}
}

class FanCardScreen extends ConsumerWidget {
  const FanCardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProfileProvider);
    final stats = ref.watch(gameStatsProvider).valueOrNull;
    final name = user.displayName.trim().isNotEmpty
        ? user.displayName.trim()
        : (user.username.trim().isNotEmpty
              ? user.username.trim()
              : 'Kullanıcı');

    return Scaffold(
      appBar: AppBar(title: const Text('Fan Card')),
      body: Center(
        child: Container(
          width: 340,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF4C1D95), Color(0xFF1D4ED8)],
            ),
            borderRadius: BorderRadius.circular(30),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'BASEBALL',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  CircleAvatar(
                    radius: 32,
                    backgroundImage: user.avatarUrl.isEmpty
                        ? null
                        : NetworkImage(user.avatarUrl),
                    child: user.avatarUrl.isEmpty
                        ? Text(name[0].toUpperCase())
                        : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        if (user.username.trim().isNotEmpty)
                          Text(
                            '@${user.username}${stats == null ? '' : ' • LV.${stats.level}'}',
                            style: const TextStyle(color: Colors.white70),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              if (user.interests.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text(
                  user.interests.take(3).join(' • '),
                  style: const TextStyle(color: Colors.white),
                ),
              ],
              if (stats != null) ...[
                const SizedBox(height: 12),
                Text(
                  '${stats.xp} XP • ${stats.bp} BP • 🔥 ${stats.streak}',
                  style: const TextStyle(color: Colors.white),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class NewsHubScreen extends StatelessWidget {
  const NewsHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('BASEBALL Gündem')),
      body: const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.api_outlined, size: 52),
              SizedBox(height: 12),
              Text(
                'Haber API bağlantısı bekleniyor',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
              ),
              SizedBox(height: 8),
              Text(
                'Sahte haber göstermiyoruz. Dış kaynaklar API turunda buraya bağlanacak.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}


class QuickPickGame extends StatefulWidget{final String title;final IconData icon;const QuickPickGame({super.key,required this.title,required this.icon});@override State<QuickPickGame> createState()=>_QuickPickGameState();}
class _QuickPickGameState extends State<QuickPickGame>{
 int round=0,score=0; bool locked=false;
 static const playerQs=[
  ('Arjantinli, 10 numara, Dünya Kupası 2022 şampiyonu kim?',['Lionel Messi','Luka Modrić','Neymar','Harry Kane'],0),
  ('NBA tarihinde skyhook ile özdeşleşen efsane kim?',['Kobe Bryant','Kareem Abdul-Jabbar','Larry Bird','Steve Nash'],1),
  ('Formula 1’de “The Iceman” lakabıyla bilinen pilot kim?',['Kimi Räikkönen','Fernando Alonso','Jenson Button','Sebastian Vettel'],0),
  ('Teniste “King of Clay” lakabı kime aittir?',['Roger Federer','Rafael Nadal','Novak Djokovic','Andy Murray'],1),
  ('Beyzbolda New York Yankees ile özdeşleşen “The Captain” kim?',['Derek Jeter','Barry Bonds','Mike Trout','Shohei Ohtani'],0),
 ];
 static const teamQs=[
  ('Camp Nou ile özdeşleşen kulüp hangisi?',['Barcelona','Milan','Ajax','Benfica'],0),
  ('TD Garden’da iç saha maçlarını oynayan NBA takımı?',['Boston Celtics','Miami Heat','Phoenix Suns','Dallas Mavericks'],0),
  ('Anfield hangi kulübün evidir?',['Arsenal','Liverpool','Chelsea','Everton'],1),
  ('MLB’de “Bronx Bombers” lakabı hangi takıma aittir?',['Yankees','Dodgers','Cubs','Red Sox'],0),
  ('Sarı-lacivert renkleriyle bilinen İstanbul kulübü?',['Fenerbahçe','Beşiktaş','Başakşehir','Kasımpaşa'],0),
 ];
 static const scoreQs=[
  ('Bir futbol maçında 2-1 skorunda toplam kaç gol vardır?',['1','2','3','4'],2),
  ('Basketbolda üç sayılık iki isabet kaç sayı getirir?',['4','5','6','7'],2),
  ('Teniste 40-40 durumunun adı nedir?',['Ace','Deuce','Break','Set'],1),
  ('Futbolda hat-trick kaç gol demektir?',['2','3','4','5'],1),
  ('Beyzbolda bir home run en az kaç run getirir?',['1','2','3','4'],0),
 ];
 List<(String,List<String>,int)> get qs=>widget.title.contains('Sporcu')?playerQs:widget.title.contains('Takım')?teamQs:scoreQs;
 @override Widget build(BuildContext c){final q=qs[round%qs.length];return Scaffold(appBar:AppBar(title:Text(widget.title)),body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:620),child:ListView(shrinkWrap:true,padding:const EdgeInsets.all(20),children:[
  Icon(widget.icon,size:68),const SizedBox(height:12),Text('Tur ${round+1} / ${qs.length} • $score puan',textAlign:TextAlign.center,style:const TextStyle(fontWeight:FontWeight.w900)),const SizedBox(height:14),Text(q.$1,style:const TextStyle(fontSize:23,fontWeight:FontWeight.w900),textAlign:TextAlign.center),const SizedBox(height:18),
  ...List.generate(q.$2.length,(i)=>Padding(padding:const EdgeInsets.only(bottom:9),child:FilledButton.tonal(onPressed:locked?null:()=>pick(i,q.$3),child:Padding(padding:const EdgeInsets.symmetric(vertical:14),child:Text(q.$2[i])))))
 ]))));}
 void pick(int i,int correct){if(locked)return;setState(()=>locked=true);final ok=i==correct;if(ok)score++;ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(ok?'Doğru! +1':'Yanlış. Doğru cevap: ${qs[round].$2[correct]}'),duration:const Duration(milliseconds:650)));Future.delayed(const Duration(milliseconds:700),(){if(!mounted)return;if(round+1>=qs.length){showDialog(context:context,builder:(d)=>AlertDialog(icon:const Icon(Icons.emoji_events_outlined,size:44),title:const Text('Tur tamamlandı'),content:Text('$score / ${qs.length} doğru'),actions:[FilledButton(onPressed:(){Navigator.pop(d);Navigator.pop(context);},child:const Text('Bitir'))]));}else {
   setState((){round++;locked=false;});
 }});}
}
