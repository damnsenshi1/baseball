import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../providers/user_provider.dart';
import '../features/profile/data/game_repository.dart';
import '../features/profile/data/store_catalog.dart';

class FanIdentityHubScreen extends ConsumerWidget {
  const FanIdentityHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = ref.watch(userProfileProvider);
    final g = ref.watch(gameStatsProvider).valueOrNull;
    final badge = storeItemById(g?.teamBadge ?? '');
    final card = storeItemById(g?.featuredCard ?? '');
    final trophies = <({IconData icon,String title,String detail,bool unlocked})>[
      (icon:Icons.local_fire_department_outlined,title:'Momentum III',detail:'3 günlük seri',unlocked:(g?.streak??0)>=3),
      (icon:Icons.psychology_alt_outlined,title:'Quiz Ustası',detail:'Quizde 3+ doğru',unlocked:(g?.quizBest??0)>=3),
      (icon:Icons.sports_esports_outlined,title:'Oyun Tutkunu',detail:'10 mini oyun',unlocked:(g?.gamesPlayed??0)>=10),
      (icon:Icons.palette_outlined,title:'Stil Sahibi',detail:'Profil stüdyosunu kullan',unlocked:g!=null&&g.theme!='night_stand'),
    ];
    final rivalry=(35+(u.favoriteTeams.length*8)+(g?.level??1)*3).clamp(35,96);

    return Scaffold(
      appBar: AppBar(title: const Text('Fan Identity'), actions:[IconButton(onPressed:()=>context.push('/store'),tooltip:'Mağaza',icon:const Icon(Icons.storefront_rounded))]),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(child:ListTile(leading:const Icon(Icons.badge_outlined),title:const Text('Spor Kimliği / Taraftar Pasaportu'),subtitle:const Text('Paylaşılabilir kartını görüntüle'),trailing:const Icon(Icons.chevron_right),onTap:()=>context.push('/fan-passport'))),
          Card(child:ListTile(leading:const Icon(Icons.emoji_events_outlined),title:const Text('Başarımlar'),subtitle:const Text('Rozetlerini ve ilerlemeni gör'),trailing:const Icon(Icons.chevron_right),onTap:()=>context.push('/achievements'))),
          Card(child:ListTile(leading:const Icon(Icons.task_alt_outlined),title:const Text('Günlük Görevler'),subtitle:const Text('XP ve BP kazan'),trailing:const Icon(Icons.chevron_right),onTap:()=>context.push('/daily-quests'))),
          const SizedBox(height:12),
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(gradient:LinearGradient(colors:[Theme.of(context).colorScheme.primary,Theme.of(context).colorScheme.tertiary]),borderRadius:BorderRadius.circular(28)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (badge != null) ...[_badgePreview(badge), const SizedBox(width:14)],
                Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  const Text('TARAFTAR KİMLİĞİ',style:TextStyle(color:Colors.white70,fontWeight:FontWeight.w900)),
                  const SizedBox(height:10),
                  Text(u.displayName.isEmpty?'BASEBALL Taraftarı':u.displayName,style:const TextStyle(color:Colors.white,fontSize:25,fontWeight:FontWeight.w900)),
                  Text('@${u.username} • LV.${g?.level??1}',style:const TextStyle(color:Colors.white70)),
                  const SizedBox(height:14),
                  Wrap(spacing:7,runSpacing:7,children:[...u.favoriteTeams.take(3).map((x)=>Chip(label:Text(x))),...u.interests.take(2).map((x)=>Chip(label:Text(x)))])
                ])),
              ],
            ),
          ),
          const SizedBox(height:18),
          Row(children:[const Expanded(child:Text('Koleksiyon vitrini',style:TextStyle(fontSize:20,fontWeight:FontWeight.w900))),TextButton.icon(onPressed:()=>context.push('/store'),icon:const Icon(Icons.storefront_rounded),label:const Text('Mağaza'))]),
          const SizedBox(height:8),
          LayoutBuilder(builder:(context,b){
            final children=<Widget>[
              _identitySlot(context,title:'Takım Logosu',item:badge,empty:'Bir takım rozeti seç',icon:Icons.shield_outlined),
              _identitySlot(context,title:'Öne Çıkan Oyuncu Kartı',item:card,empty:'Bir oyuncu kartını vitrine al',icon:Icons.style_outlined),
            ];
            if(b.maxWidth<700)return Column(children:[for(final x in children)...[x,const SizedBox(height:10)]]);
            return Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Expanded(child:children[0]),const SizedBox(width:10),Expanded(child:children[1])]);
          }),
          const SizedBox(height:18),
          const Text('Rivalry Meter',style:TextStyle(fontSize:20,fontWeight:FontWeight.w900)),
          const SizedBox(height:8),
          Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[const Icon(Icons.bolt),const SizedBox(width:8),Text('%$rivalry rekabet enerjisi',style:const TextStyle(fontWeight:FontWeight.w900))]),const SizedBox(height:10),LinearProgressIndicator(value:rivalry/100),const SizedBox(height:7),const Text('Takım bağlılığı, oyun seviyesi ve Momentum arttıkça yükselir.',style:TextStyle(color:Colors.grey))]))),
          const SizedBox(height:18),
          const Text('Trophy Cabinet',style:TextStyle(fontSize:20,fontWeight:FontWeight.w900)),
          const SizedBox(height:8),
          ...trophies.map((x)=>Card(child:ListTile(leading:CircleAvatar(child:Icon(x.unlocked?x.icon:Icons.lock_outline)),title:Text(x.title),subtitle:Text(x.detail),trailing:Icon(x.unlocked?Icons.check_circle:Icons.lock_outline)))),
          const SizedBox(height:18),
          const Text('Matchday Mode',style:TextStyle(fontSize:20,fontWeight:FontWeight.w900)),
          const SizedBox(height:8),
          Card(child:ListTile(leading:const Icon(Icons.stadium_outlined),title:const Text('Canlı maç merkezine geç'),subtitle:const Text('Skorları, maç odalarını ve maç günü etkileşimlerini tek yerden aç.'),trailing:const Icon(Icons.chevron_right_rounded),onTap:()=>context.push('/live-scores'))),
        ],
      ),
    );
  }

  Widget _identitySlot(BuildContext context,{required String title,required StoreItemSpec? item,required String empty,required IconData icon}) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: ()=>context.push('/store'),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children:[
            Container(width:58,height:58,decoration:BoxDecoration(gradient:item==null?null:LinearGradient(colors:item.colors),color:item==null?Theme.of(context).colorScheme.surfaceContainerHighest:null,borderRadius:BorderRadius.circular(16)),child:Center(child:item==null?Icon(icon):item.type=='Takım Logosu'?Text(item.label,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w900,fontSize:17)):Text(item.label,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w900,fontSize:22)))),
            const SizedBox(width:12),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:const TextStyle(fontWeight:FontWeight.w900)),const SizedBox(height:3),Text(item?.name??empty,style:TextStyle(color:Theme.of(context).colorScheme.onSurfaceVariant)),if(item!=null&&item.rarity!='Standart')Text('${item.sport} • ${item.rarity}',style:TextStyle(color:Theme.of(context).colorScheme.primary,fontSize:11,fontWeight:FontWeight.w800))])),
            const Icon(Icons.chevron_right_rounded),
          ]),
        ),
      ),
    );
  }

  Widget _badgePreview(StoreItemSpec item) => Container(
    width:58,
    height:58,
    decoration:BoxDecoration(shape:BoxShape.circle,gradient:LinearGradient(colors:item.colors),border:Border.all(color:Colors.white70,width:2)),
    child:Center(child:Text(item.label,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w900,fontSize:17))),
  );
}
