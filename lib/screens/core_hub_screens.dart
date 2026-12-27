import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../features/profile/data/game_repository.dart';
import '../features/profile/data/store_catalog.dart';
import '../providers/user_provider.dart';

class MissionsScreen extends ConsumerStatefulWidget {
  const MissionsScreen({super.key});
  @override ConsumerState<MissionsScreen> createState()=>_MissionsScreenState();
}
class _MissionsScreenState extends ConsumerState<MissionsScreen> {
  bool busy=false;
  @override Widget build(BuildContext context){
    final s=ref.watch(gameStatsProvider).valueOrNull;
    final missions=<({String id,String title,String desc,int now,int goal,int bp,String period})>[
      (id:'daily_login',title:'Günlük giriş',desc:'Bugün BASEBALL’a giriş yap',now:1,goal:1,bp:10,period:'Günlük'),
      (id:'daily_game',title:'Sporcu ruhu',desc:'Bir mini oyun tamamla',now:s?.gamesPlayed??0,goal:1,bp:15,period:'Günlük'),
      (id:'daily_quiz',title:'Quiz ustası',desc:'Quizde en az 3 doğru yap',now:s?.quizBest??0,goal:3,bp:25,period:'Günlük'),
      (id:'weekly_games',title:'Oyun tutkunu',desc:'Bu hafta 10 oyun tamamla',now:s?.gamesPlayed??0,goal:10,bp:75,period:'Haftalık'),
      (id:'streak_3',title:'Momentum',desc:'Günlük serini 3 güne çıkar',now:s?.streak??0,goal:3,bp:40,period:'Haftalık'),
    ];
    return Scaffold(appBar:AppBar(title:const Text('Görevler & Ödüller')),body:ListView(padding:const EdgeInsets.all(16),children:[
      hero(context,'DAILY DRAFT','Görevleri tamamla, ödülünü kendin al. BP + XP ile profilini geliştir.'),
      const SizedBox(height:14),
      Wrap(spacing:8,runSpacing:8,children:[Chip(label:Text('${s?.bp??0} BP')),Chip(label:Text('${s?.xp??0} XP')),Chip(label:Text('🔥 ${s?.streak??0} Momentum')),FilledButton.icon(onPressed:busy?null:()async{final claimed=ref.read(claimedMissionsProvider).valueOrNull??<String>{};final ready=missions.where((m)=>m.now>=m.goal&&!claimed.contains(m.id)).map((m)=>m.id).toList();if(ready.isEmpty){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Alınabilir günlük ödül yok.')));return;}setState(()=>busy=true);try{await ref.read(gameRepositoryProvider).claimMissions(ready);ref.invalidate(claimedMissionsProvider);ref.invalidate(gameStatsProvider);if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('${ready.length} ödül toplandı.')));}finally{if(mounted)setState(()=>busy=false);}},icon:const Icon(Icons.redeem_rounded),label:const Text('Hazır ödülleri topla'))]),
      const SizedBox(height:18),
      ...missions.map((m)=>missionCard(context,m)),
      const SizedBox(height:12),
      const Text('Sosyal görevler',style:TextStyle(fontSize:20,fontWeight:FontWeight.w900)),
      FutureBuilder<Map<String,int>>(future:ref.read(gameRepositoryProvider).missionProgress(),builder:(context,snap){final p=snap.data??const <String,int>{};final social=<({String id,String title,String desc,int now,int goal,int bp,String period})>[
        (id:'social_post',title:'Sesini duyur',desc:'Bu hafta 3 gönderi paylaş',now:p['posts']??0,goal:3,bp:35,period:'Haftalık'),
        (id:'social_like',title:'Tribün desteği',desc:'5 gönderi beğen',now:p['likes']??0,goal:5,bp:20,period:'Haftalık'),
        (id:'social_comment',title:'Sohbete katıl',desc:'3 yorum yap',now:p['comments']??0,goal:3,bp:25,period:'Haftalık'),
        (id:'social_poll',title:'Oyunu kullan',desc:'2 ankete oy ver',now:p['poll_votes']??0,goal:2,bp:20,period:'Haftalık'),
        (id:'social_follow',title:'Tribünü büyüt',desc:'2 taraftarı takip et',now:p['follows']??0,goal:2,bp:20,period:'Haftalık'),
        (id:'social_match',title:'Fan Match keşfi',desc:'3 Fan Match kararı ver',now:p['fan_match']??0,goal:3,bp:30,period:'Haftalık'),
      ];return Column(children:social.map((m)=>missionCard(context,m)).toList());})
    ]));
  }
  Widget missionCard(BuildContext context,({String id,String title,String desc,int now,int goal,int bp,String period}) m){
    final claimed=ref.watch(claimedMissionsProvider).valueOrNull??<String>{};
    final done=m.now>=m.goal,got=claimed.contains(m.id);final progress=(m.now/m.goal).clamp(0,1).toDouble();
    return Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[Chip(label:Text(m.period)),const SizedBox(width:8),Expanded(child:Text(m.title,style:const TextStyle(fontSize:17,fontWeight:FontWeight.w900))),Text('+${m.bp} BP')]),
      Text(m.desc,style:const TextStyle(color:Colors.grey)),const SizedBox(height:10),LinearProgressIndicator(value:progress),const SizedBox(height:8),
      Row(children:[Text('${m.now.clamp(0,m.goal)}/${m.goal}'),const Spacer(),if(done)FilledButton.icon(onPressed:got||busy?null:()=>claim(m.id),icon:Icon(got?Icons.check:Icons.redeem),label:Text(got?'Alındı':'ÖDÜLÜ AL'))])
    ])));
  }
  Future<void> claim(String id)async{setState(()=>busy=true);try{await ref.read(gameRepositoryProvider).claimMission(id);ref.invalidate(claimedMissionsProvider);ref.invalidate(gameStatsProvider);if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Ödül hesabına eklendi!')));}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Ödül alınamadı: $e')));}finally{if(mounted)setState(()=>busy=false);}}
}

class StoreScreen extends ConsumerStatefulWidget {
  const StoreScreen({super.key});
  @override
  ConsumerState<StoreScreen> createState() => _StoreScreenState();
}

class _StoreScreenState extends ConsumerState<StoreScreen> {
  String cat = 'Tümü';
  bool busy = false;

  static const _categories = <String>[
    'Tümü', 'Takım Logosu', 'Oyuncu Kartı', 'Çerçeve',
    'Takım', 'Tema', 'Arka Plan', 'Fan Card', 'Rozet',
  ];

  @override
  Widget build(BuildContext context) {
    final stats = ref.watch(gameStatsProvider).valueOrNull;
    final bp = stats?.bp ?? 0;
    final inventory = ref.watch(inventoryProvider).valueOrNull ?? const <String>[];
    final list = (cat == 'Tümü' ? storeCatalog : storeCatalog.where((x) => x.type == cat)).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mağaza'),
        actions: [
          IconButton(
            onPressed: () => context.push('/profile-customize'),
            icon: const Icon(Icons.auto_awesome_rounded),
            tooltip: 'Stüdyo',
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          final columns = box.maxWidth >= 1120 ? 4 : box.maxWidth >= 820 ? 3 : box.maxWidth >= 560 ? 2 : 1;
          final compact = box.maxWidth < 560;
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                sliver: SliverToBoxAdapter(child: _marketHero(context, bp, compact)),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 52,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: _categories.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, i) {
                      final x = _categories[i];
                      return ChoiceChip(
                        label: Text(x),
                        selected: cat == x,
                        onSelected: (_) => setState(() => cat = x),
                      );
                    },
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 30),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    mainAxisExtent: columns == 1 ? 172 : 258,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, i) {
                      final item = list[i];
                      final owned = item.isFree || inventory.contains(item.id);
                      final active = _active(item, stats);
                      return _storeCard(context, item, bp, owned, active, columns == 1);
                    },
                    childCount: list.length,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  bool _active(StoreItemSpec item, GameStats? stats) {
    if (stats == null) {
      return false;
    }
    if (item.type == 'Çerçeve') {
      return GameRepository.normalizeFrame(stats.frame) == item.id;
    }
    if (item.type == 'Takım Logosu') {
      return stats.teamBadge == item.id;
    }
    if (item.type == 'Oyuncu Kartı') {
      return stats.featuredCard == item.id;
    }
    if (const ['Tema','Takım','Arka Plan'].contains(item.type)) {
      return GameRepository.normalizeTheme(stats.theme) == item.id;
    }
    return false;
  }

  Widget _marketHero(BuildContext context, int bp, bool compact) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: const [
        Text('FAN MARKET', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w900, letterSpacing: 1.2)),
        Text('Kulübünü ve oyuncu koleksiyonunu göster', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
        SizedBox(height: 2),
        Text('Takım rozetleri, oyuncu kartları ve profile özel çerçeveler.', style: TextStyle(color: Colors.white70)),
      ],
    );
    final balance = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .18), borderRadius: BorderRadius.circular(16)),
      child: Text('$bp BP', style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900)),
    );
    return Container(
      padding: EdgeInsets.all(compact ? 18 : 24),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [Theme.of(context).colorScheme.primary, Theme.of(context).colorScheme.tertiary]),
        borderRadius: BorderRadius.circular(26),
      ),
      child: compact
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children:[const Icon(Icons.local_mall_rounded,color:Colors.white,size:28),const SizedBox(width:10),Expanded(child:text)]),const SizedBox(height:12),balance])
          : Row(children:[Container(width:64,height:64,decoration:BoxDecoration(color:Colors.white.withValues(alpha:.16),borderRadius:BorderRadius.circular(20)),child:const Icon(Icons.local_mall_rounded,color:Colors.white,size:32)),const SizedBox(width:16),Expanded(child:text),balance]),
    );
  }

  Widget _storeCard(BuildContext context, StoreItemSpec item, int bp, bool owned, bool active, bool compact) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => preview(context, item),
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: compact
              ? Row(children:[SizedBox(width:102,child:_previewTile(item)),const SizedBox(width:13),Expanded(child:_storeInfo(context,item,bp,owned,active))])
              : Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[Expanded(child:_previewTile(item)),const SizedBox(height:10),_storeInfo(context,item,bp,owned,active)]),
        ),
      ),
    );
  }

  Widget _previewTile(StoreItemSpec item) {
    final gradient = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: item.colors);
    if (item.type == 'Oyuncu Kartı') {
      return Container(
        decoration: BoxDecoration(gradient: gradient, borderRadius: BorderRadius.circular(18)),
        padding: const EdgeInsets.all(12),
        child: Stack(children:[
          Positioned(right:-8,bottom:-12,child:Icon(item.icon,color:Colors.white.withValues(alpha:.16),size:86)),
          Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(item.rarity.toUpperCase(),style:const TextStyle(color:Colors.white70,fontSize:10,fontWeight:FontWeight.w900,letterSpacing:1.1)),
            const Spacer(),
            Text(item.label,style:const TextStyle(color:Colors.white,fontSize:35,fontWeight:FontWeight.w900,height:.9)),
            Text(item.sport,style:const TextStyle(color:Colors.white70,fontSize:11,fontWeight:FontWeight.w800)),
          ]),
        ]),
      );
    }
    if (item.type == 'Takım Logosu') {
      return Container(
        decoration: BoxDecoration(gradient: gradient, borderRadius: BorderRadius.circular(18)),
        child: Center(child:Container(width:72,height:72,decoration:BoxDecoration(shape:BoxShape.circle,color:Colors.white.withValues(alpha:.18),border:Border.all(color:Colors.white70,width:2)),child:Center(child:Text(item.label,style:const TextStyle(color:Colors.white,fontSize:21,fontWeight:FontWeight.w900))))),
      );
    }
    if (item.type == 'Çerçeve') {
      return Container(
        decoration: BoxDecoration(gradient: gradient, borderRadius: BorderRadius.circular(18)),
        child: Center(child:Container(width:78,height:78,padding:const EdgeInsets.all(6),decoration:BoxDecoration(shape:BoxShape.circle,gradient:gradient),child:const CircleAvatar(backgroundColor:Color(0xff111827),child:Icon(Icons.person_rounded,color:Colors.white,size:34)))),
      );
    }
    return Container(
      decoration: BoxDecoration(gradient: gradient, borderRadius: BorderRadius.circular(18)),
      child: Icon(item.icon, color: Colors.white, size: 34),
    );
  }

  Widget _storeInfo(BuildContext context, StoreItemSpec item, int bp, bool owned, bool active) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(children:[Expanded(child:Text(item.name,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:16,fontWeight:FontWeight.w900))),if(active)const Padding(padding:EdgeInsets.only(left:6),child:Icon(Icons.check_circle_rounded,size:18,color:Colors.green))]),
        const SizedBox(height:3),
        Text('${item.sport}${item.rarity == 'Standart' ? '' : ' • ${item.rarity}'}',style:TextStyle(fontSize:10.5,fontWeight:FontWeight.w800,color:Theme.of(context).colorScheme.primary)),
        const SizedBox(height:2),
        Text(item.desc,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:11.5,color:Theme.of(context).colorScheme.onSurfaceVariant)),
        const SizedBox(height:8),
        Row(children:[
          Expanded(child:Text(item.isFree?'ÜCRETSİZ':'${item.price} BP',style:TextStyle(color:Theme.of(context).colorScheme.primary,fontWeight:FontWeight.w900))),
          SizedBox(height:38,child:FilledButton.tonal(
            onPressed: busy || active || (owned && !item.isEquipable) ? null : owned ? () => apply(item) : bp < item.price ? null : () => buy(item),
            child:Text(active?'Aktif':owned?(item.isEquipable?'Kullan':'Koleksiyonda'):'Al'),
          )),
        ]),
      ],
    );
  }

  void preview(BuildContext context, StoreItemSpec item) {
    final u = ref.read(userProfileProvider);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 22),
          child: Column(mainAxisSize:MainAxisSize.min,children:[
            SizedBox(height:250,width:double.infinity,child:_previewTile(item)),
            const SizedBox(height:14),
            Align(alignment:Alignment.centerLeft,child:Text(item.name,style:const TextStyle(fontSize:21,fontWeight:FontWeight.w900))),
            const SizedBox(height:4),
            Align(alignment:Alignment.centerLeft,child:Text(item.desc)),
            const SizedBox(height:8),
            Align(alignment:Alignment.centerLeft,child:Text('${u.displayName.isEmpty?'BASEBALL Taraftarı':u.displayName} üzerinde önizleme • ${item.sport}${item.rarity=='Standart'?'':' • ${item.rarity}'}',style:TextStyle(color:Theme.of(sheet).colorScheme.onSurfaceVariant,fontSize:12))),
            const SizedBox(height:16),
            SizedBox(width:double.infinity,child:FilledButton(onPressed:()=>Navigator.pop(sheet),child:const Text('Önizlemeyi kapat'))),
          ]),
        ),
      ),
    );
  }

  Future<void> apply(StoreItemSpec item) async {
    if (busy) {
      return;
    }
    setState(() => busy = true);
    try {
      final repo = ref.read(gameRepositoryProvider);
      final stats = await repo.get();
      if (item.type == 'Çerçeve') {
        await repo.saveStyle(stats.theme, item.id);
      } else if (item.type == 'Takım Logosu') {
        await repo.equipTeamBadge(item.id);
      } else if (item.type == 'Oyuncu Kartı') {
        await repo.equipFeaturedCard(item.id);
      } else if (const ['Tema','Takım','Arka Plan'].contains(item.type)) {
        await repo.saveStyle(item.id, stats.frame);
      }
      ref.invalidate(gameStatsProvider);
      await ref.read(userProfileProvider.notifier).load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('${item.name} profiline uygulandı.')));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Uygulanamadı: $e')));
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> buy(StoreItemSpec item) async {
    if (busy) {
      return;
    }
    setState(() => busy = true);
    try {
      await ref.read(gameRepositoryProvider).purchaseStoreItem(item.id);
      ref.invalidate(inventoryProvider);
      ref.invalidate(gameStatsProvider);
      if (item.isEquipable) {
        await applyAfterPurchase(item);
      }
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(item.isEquipable?'${item.name} satın alındı ve profiline uygulandı.':'${item.name} koleksiyonuna eklendi.')));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Satın alma başarısız: $e')));
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> applyAfterPurchase(StoreItemSpec item) async {
    final repo=ref.read(gameRepositoryProvider);
    final stats=await repo.get();
    if(item.type=='Çerçeve') {
      await repo.saveStyle(stats.theme,item.id);
    }
    else if(item.type=='Takım Logosu') {
      await repo.equipTeamBadge(item.id);
    }
    else if(item.type=='Oyuncu Kartı') {
      await repo.equipFeaturedCard(item.id);
    }
    else if(const ['Tema','Takım','Arka Plan'].contains(item.type)) {
      await repo.saveStyle(item.id,stats.frame);
    }
    ref.invalidate(gameStatsProvider);
    await ref.read(userProfileProvider.notifier).load();
  }
}

class SupportScreen extends StatefulWidget{const SupportScreen({super.key});@override State<SupportScreen> createState()=>_SupportScreenState();}
class _SupportScreenState extends State<SupportScreen>{
 final controller=TextEditingController();@override void dispose(){controller.dispose();super.dispose();}
 void openForm(String title){controller.clear();showModalBottomSheet(context:context,showDragHandle:true,isScrollControlled:true,builder:(sheet)=>Padding(padding:EdgeInsets.fromLTRB(24,8,24,24+MediaQuery.viewInsetsOf(sheet).bottom),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:const TextStyle(fontSize:22,fontWeight:FontWeight.w900)),const SizedBox(height:12),TextField(controller:controller,minLines:4,maxLines:7,decoration:const InputDecoration(hintText:'Sorunu veya önerini ayrıntılı anlat...')),const SizedBox(height:12),SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:(){if(controller.text.trim().length<5)return;Navigator.pop(sheet);ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Geri bildirimin hazırlandı. Destek backend’i API aşamasında bağlanacak.')));},icon:const Icon(Icons.send_outlined),label:const Text('Gönder')))])));}
 @override Widget build(BuildContext context){final entries=<({IconData icon,String title})>[(icon:Icons.login,title:'Giriş ve hesap sorunları'),(icon:Icons.lock_outline,title:'Şifre ve güvenlik'),(icon:Icons.person_outline,title:'Profil / kullanıcı adı'),(icon:Icons.flag_outlined,title:'İçerik veya kullanıcı bildir'),(icon:Icons.bug_report_outlined,title:'Hata bildir'),(icon:Icons.lightbulb_outline,title:'Öneri gönder')];return Scaffold(appBar:AppBar(title:const Text('Destek Merkezi')),body:ListView(padding:const EdgeInsets.all(16),children:[hero(context,'Nasıl yardımcı olabiliriz?','Hesap, güvenlik ve uygulama sorunları için hızlı yardım.'),const SizedBox(height:16),...entries.map((e)=>Card(child:ListTile(leading:Icon(e.icon),title:Text(e.title),trailing:const Icon(Icons.chevron_right),onTap:()=>openForm(e.title))))]));}
}

Widget hero(BuildContext context,String title,String subtitle)=>Container(padding:const EdgeInsets.all(22),decoration:BoxDecoration(gradient:LinearGradient(colors:[Theme.of(context).colorScheme.primary,Theme.of(context).colorScheme.tertiary]),borderRadius:BorderRadius.circular(26)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:const TextStyle(color:Colors.white,fontSize:26,fontWeight:FontWeight.w900)),const SizedBox(height:7),Text(subtitle,style:const TextStyle(color:Colors.white70))]));
