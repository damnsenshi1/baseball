import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../features/social/data/social_repository.dart';
import '../features/feed/data/posts_repository.dart';
import '../features/feed/models/feed_item.dart';
import '../features/feed/widgets/feed_item_card.dart';

class GlobalSearchScreen extends ConsumerStatefulWidget {
  const GlobalSearchScreen({super.key});
  @override ConsumerState<GlobalSearchScreen> createState()=>_GlobalSearchScreenState();
}
class _GlobalSearchScreenState extends ConsumerState<GlobalSearchScreen> {
  final c=TextEditingController(); Timer? d; bool loading=false;
  List<SocialUser> users=[]; List<FeedItem> posts=[]; String q='';
  final topics=const ['Transfer','Maç Günü','Tartışma','İstatistik','Tahmin','Mizah','Forma','Derbi'];
  @override void dispose(){d?.cancel();c.dispose();super.dispose();}
  void changed(String v){d?.cancel();q=v.trim(); if(q.length<2){setState((){users=[];posts=[];loading=false;});return;}
    d=Timer(const Duration(milliseconds:350),search);}
  Future<void> search() async {setState(()=>loading=true); try{
    final r=await Future.wait([ref.read(socialRepositoryProvider).searchUsers(q),ref.read(postsRepositoryProvider).searchPosts(q)]);
    if(!mounted)return; setState((){users=r[0] as List<SocialUser>;posts=r[1] as List<FeedItem>;});
  }finally{if(mounted)setState(()=>loading=false);}}
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('BASEBALL Arama')),
    body:ListView(padding:const EdgeInsets.all(16),children:[
      SearchBar(controller:c,autoFocus:true,hintText:'Kullanıcı, gönderi veya konu ara...',leading:const Icon(Icons.search),onChanged:changed,
        trailing:[if(c.text.isNotEmpty)IconButton(onPressed:(){c.clear();changed('');},icon:const Icon(Icons.close))]),
      const SizedBox(height:16),
      if(q.length<2)...[
        const Text('Konu Odaları',style:TextStyle(fontSize:20,fontWeight:FontWeight.w900)),
        const SizedBox(height:10),
        Wrap(spacing:8,runSpacing:8,children:topics.map((x)=>ActionChip(label:Text('#$x'),onPressed:(){c.text=x;changed(x);})).toList()),
        const SizedBox(height:22),
        _pulse(context),
      ] else if(loading) const LinearProgressIndicator() else ...[
        Text('Kullanıcılar • ${users.length}',style:const TextStyle(fontSize:19,fontWeight:FontWeight.w900)),
        if(users.isEmpty) const ListTile(title:Text('Kullanıcı bulunamadı.')),
        ...users.take(8).map((u)=>ListTile(onTap:()=>context.push('/user/${u.id}'),leading:CircleAvatar(backgroundImage:u.avatarUrl.isEmpty?null:NetworkImage(u.avatarUrl),child:u.avatarUrl.isEmpty?const Icon(Icons.person):null),title:Text(u.displayName.isEmpty?u.username:u.displayName),subtitle:Text('@${u.username}'),trailing:const Icon(Icons.chevron_right))),
        const SizedBox(height:14),
        Text('Gönderiler • ${posts.length}',style:const TextStyle(fontSize:19,fontWeight:FontWeight.w900)),
        if(posts.isEmpty) const ListTile(title:Text('Gönderi bulunamadı.')),
        ...posts.take(20).map((x)=>FeedItemCard(item:x)),
      ]
    ]));
  Widget _pulse(BuildContext c)=>Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(
    gradient:LinearGradient(colors:[Theme.of(c).colorScheme.primaryContainer,Theme.of(c).colorScheme.surfaceContainerHighest]),
    borderRadius:BorderRadius.circular(24)),child:const Row(children:[Icon(Icons.monitor_heart_outlined,size:34),SizedBox(width:14),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('Fan Pulse',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),Text('Topluluğun yükselen başlıklarını burada yakala. Canlı veri API katmanıyla beslenecek.')]))]));
}
