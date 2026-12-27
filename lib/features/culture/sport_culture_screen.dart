import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../feed/data/posts_repository.dart';
import '../feed/providers/feed_providers.dart';
import '../shared/models/sport_category.dart';
import '../../core/social/collection_picker.dart';
import '../../core/qa/qa_diagnostics.dart';
import '../v23/v23_social_repository.dart';

class _CultureItem {
  const _CultureItem(this.key,this.title,this.type,this.sport,this.summary,this.start,this.details,{this.tags=const[]});
  final String key,title,type,sport,summary,start,details;
  final List<String> tags;
}

const _cultureCatalog=< _CultureItem>[
  _CultureItem('blue-lock','Blue Lock','Anime • Manga','Futbol','Ego, rekabet ve golcü psikolojisini yüksek tempoda işler.','Anime ile başla; devam etmek istersen mangaya geç.','Takım oyunundan çok bireysel gelişim ve golcü zihniyetini merkeze alır. Futbol taktiğini karakter rekabetiyle harmanlayan hızlı bir giriş.',tags:['anime','forvet','Japonya']),
  _CultureItem('ao-ashi','Ao Ashi','Anime • Manga','Futbol','Taktik, saha görüşü ve altyapı gelişimi.','Daha gerçekçi futbol gelişimi arıyorsan iyi başlangıç.','Altyapı futbolu, pozisyon bilgisi ve oyun görüşüne daha gerçekçi yaklaşır. Blue Lock sonrası farklı bir futbol tonu isteyenlere iyi gider.',tags:['anime','taktik','altyapı']),
  _CultureItem('captain-tsubasa','Captain Tsubasa','Anime • Manga','Futbol','Spor anime tarihinin en ikonik futbol serilerinden.','Klasiklere meraklıysan anime/mangadan başlayabilirsin.','Futbol sevgisi, rekabet ve büyük hedefler üzerine kurulu klasik bir spor serisidir.',tags:['klasik','anime']),
  _CultureItem('haikyuu','Haikyuu!!','Anime • Manga','Voleybol','Takım oyunu, gelişim ve güçlü maç temposu.','Anime başlangıç için çok erişilebilir.','Pozisyonlar, iletişim ve çalışma disiplinini eğlenceli biçimde anlatır. Voleybola yeni merak salanlar için güçlü giriş kapısı.',tags:['anime','takım']),
  _CultureItem('slam-dunk','Slam Dunk','Anime • Manga','Basketbol','Klasik lise basketbolu ve karakter gelişimi.','Klasik spor hikâyesi arıyorsan buradan başla.','Basketbol sevgisinin oluşmasını, takım olmayı ve rekabeti daha gerçekçi bir tonda işler.',tags:['anime','klasik']),
  _CultureItem('kuroko','Kuroko no Basket','Anime • Manga','Basketbol','Stilize yetenekler ve yüksek tempolu rekabet.','Gösterişli maçlar istiyorsan uygun.','Gerçekçilikten ziyade tempo ve karakter yetenekleri ön plandadır.',tags:['anime','rekabet']),
  _CultureItem('hajime','Hajime no Ippo','Anime • Manga','Dövüş Sporları','Boks tekniği, disiplin ve uzun karakter yolculuğu.','Uzun soluklu seri isteyenlere.','Antrenman, teknik gelişim ve ring psikolojisini güçlü karakter hikâyeleriyle birleştirir.',tags:['boks','anime']),
  _CultureItem('megalo-box','Megalo Box','Anime','Dövüş Sporları','Retro-fütüristik boks atmosferi ve underdog hikâyesi.','Kısa ve sert bir seri isteyenlere.','Boksu stilize bir dünyada, kimlik ve sınıf temalarıyla işler.',tags:['boks','anime']),
  _CultureItem('initial-d','Initial D','Anime • Manga','Motor Sporları','Touge yarışları, sürüş tekniği ve otomobil kültürü.','Otomobil kültürü seviyorsan direkt gir.','Japon otomobil kültürü, sürüş çizgisi ve mekanik merakını dramatik yarışlarla harmanlar.',tags:['otomobil','anime']),
  _CultureItem('yowamushi','Yowamushi Pedal','Anime • Manga','Bisiklet','Yol bisikleti, takım rolleri ve dayanıklılık.','Bisiklet sporuna eğlenceli giriş için.','Uzun etapların takım dinamiklerini ve yarış psikolojisini anlatır.',tags:['bisiklet','anime']),
  _CultureItem('major','Major','Anime • Manga','Baseball','Çocukluktan profesyonelliğe uzanan baseball yolculuğu.','Uzun karakter gelişimi seviyorsan.','Baseball kurallarını karakter gelişimiyle birlikte öğrenmek isteyenler için güçlü seçenek.',tags:['baseball','anime']),
  _CultureItem('one-outs','One Outs','Anime • Manga','Baseball','Baseball, psikolojik oyunlar ve strateji.','Daha yetişkin ve zihin oyunu ağırlıklı seri arıyorsan.','Saha içi stratejiyi pazarlık, psikoloji ve risk yönetimiyle birleştirir.',tags:['baseball','strateji']),
  _CultureItem('eyeshield21','Eyeshield 21','Anime • Manga','Amerikan Futbolu','Hız, takım rolleri ve Amerikan futboluna eğlenceli giriş.','Kuralları serinin içinde öğrenmek isteyenlere.','Pozisyonları ve oyunun temel dinamiklerini anime temposuyla tanıtır.',tags:['nfl','anime']),
  _CultureItem('ping-pong','Ping Pong the Animation','Anime','Masa Tenisi','Yetenek, motivasyon ve kimlik üzerine kısa ama yoğun bir seri.','Kısa ve karakter odaklı bir spor işi isteyenlere.','Spor başarısının psikolojik tarafını farklı görsel diliyle işler.',tags:['anime','psikoloji']),
  _CultureItem('free','Free!','Anime','Yüzme','Takım bağı, rekabet ve yüzme kültürü.','Karakter ilişkisi ağırlıklı spor anime isteyenlere.','Yüzmeyi takım ve bireysel hedefler üzerinden anlatır.',tags:['yüzme','anime']),
  _CultureItem('yuri-ice','Yuri!!! on Ice','Anime','Buz Pateni','Performans baskısı ve artistik buz pateni dünyası.','Kısa ve karakter merkezli seri arıyorsan.','Sahne performansı, koç-sporcu ilişkisi ve rekabeti işler.',tags:['buz pateni','anime']),
  _CultureItem('fever-pitch','Fever Pitch','Kitap','Futbol','Taraftarlık kültürünü kişisel bir hikâyeyle anlatır.','Tribün kültürüne meraklıysan oku.','Futbolun sadece 90 dakika değil, gündelik hayat ve kimlik üzerindeki etkisini anlamak için iyi bir başlangıç.',tags:['kitap','taraftar']),
  _CultureItem('inverting-pyramid','Inverting the Pyramid','Kitap','Futbol','Futbol taktiklerinin tarihsel gelişimi.','Taktik tarihine meraklıysan.','Dizilişlerin ve futbol düşüncesinin nasıl evrildiğini tarihsel bağlamla inceler.',tags:['kitap','taktik']),
  _CultureItem('moneyball','Moneyball','Film • Kitap','Baseball','Veriyle takım kurma ve geleneksel scouting çatışması.','İstatistik seviyorsan buradan başla.','Spor yönetiminde veri kullanımını erişilebilir biçimde anlatır; baseball bilmeyenlere de hitap eder.',tags:['film','veri']),
  _CultureItem('last-dance','The Last Dance','Belgesel','Basketbol','Jordan dönemi Bulls ve elit rekabet psikolojisi.','NBA tarihine girmek için güçlü seçim.','Takım içi gerilim, liderlik ve 90’lar NBA atmosferini birlikte sunar.',tags:['belgesel','NBA']),
  _CultureItem('senna','Senna','Belgesel','Motor Sporları','Ayrton Senna’nın kariyeri ve Formula 1 rekabeti.','F1 tarihine meraklıysan izle.','Sporcu karakteri, güvenlik tartışmaları ve pist üstü rekabet üzerinden önemli bir dönemi anlatır.',tags:['F1','belgesel']),
  _CultureItem('drive-survive','Formula 1: Drive to Survive','Belgesel • Dizi','Motor Sporları','F1 paddock dünyasını ve sezon rekabetini dramatik anlatımla sunar.','Modern F1’e yeni giriyorsan erişilebilir başlangıç.','Takımlar, pilotlar ve sezon içi gerilimleri takip etmeyi kolaylaştırır.',tags:['F1','dizi']),
  _CultureItem('friday-night','Friday Night Lights','Dizi','Amerikan Futbolu','Takım, kasaba kültürü ve genç sporcuların baskısı.','Karakter odaklı spor dizisi arayanlara.','Saha dışındaki hayatı spor kadar önemseyen uzun soluklu takım hikâyesidir.',tags:['dizi','amerikan futbolu']),
  _CultureItem('free-solo','Free Solo','Belgesel','Outdoor','Risk, hazırlık ve zihinsel dayanıklılık.','Spor psikolojisi meraklılarına.','Performansın fiziksel tarafı kadar odak, korku yönetimi ve hazırlık sürecini merkeze alır.',tags:['belgesel','outdoor']),
  _CultureItem('creed','Creed','Film','Dövüş Sporları','Boks mirası, antrenman ve yeni nesil bir sporcu hikâyesi.','Dram + boks filmi isteyenlere.','Klasik boks filmi formülünü modern karakter hikâyesiyle birleştirir.',tags:['film','boks']),
];

class SportCultureScreen extends ConsumerStatefulWidget{const SportCultureScreen({super.key});@override ConsumerState<SportCultureScreen> createState()=>_SportCultureScreenState();}
class _SportCultureScreenState extends ConsumerState<SportCultureScreen>{
 String sport='Tümü',type='Tümü',query=''; bool onlySaved=false; Map<String,Map<String,dynamic>> state={}; Set<String> followedSports={}; bool loading=true;
 @override void initState(){super.initState();_load();}
 Future<void> _load()async{final uid=Supabase.instance.client.auth.currentUser?.id;if(uid==null){setState(()=>loading=false);return;}try{final rows=await Supabase.instance.client.from('culture_user_state').select('item_key,saved,status,rating').eq('user_id',uid);state={for(final r in List<Map<String,dynamic>>.from(rows as List))r['item_key'].toString():r};}catch(_){state={};}try{final rows=await Supabase.instance.client.from('followed_entities').select('entity_type,label,entity_key').eq('user_id',uid).eq('entity_type','sport');followedSports={for(final r in rows as List)(r['label']??r['entity_key']??'').toString().toLowerCase().trim()};followedSports.removeWhere((e)=>e.trim().isEmpty);}catch(_){followedSports={};}if(mounted)setState(()=>loading=false);}
 Future<void> _saveState(_CultureItem x,{bool? saved,String? status,int? rating})async{final uid=Supabase.instance.client.auth.currentUser?.id;if(uid==null)return;final old=state[x.key]??{};final data={'user_id':uid,'item_key':x.key,'saved':saved??old['saved']??false,'status':status??old['status']??'plan','rating':rating??old['rating'],'updated_at':DateTime.now().toUtc().toIso8601String()};await Supabase.instance.client.from('culture_user_state').upsert(data,onConflict:'user_id,item_key');if(mounted)setState(()=>state[x.key]=data);}
 bool _saved(_CultureItem x)=>state[x.key]?['saved']==true;
 @override Widget build(BuildContext context){final sports=['Tümü',...{for(final x in _cultureCatalog)x.sport}],types=['Tümü',...{for(final x in _cultureCatalog)x.type}];final q=query.toLowerCase();final list=_cultureCatalog.where((x)=>(sport=='Tümü'||x.sport==sport)&&(type=='Tümü'||x.type==type)&&(!onlySaved||_saved(x))&&(q.isEmpty||('${x.title} ${x.summary} ${x.tags.join(' ')}').toLowerCase().contains(q))).toList();return Scaffold(appBar:AppBar(title:const Text('Spor Kültürü',style:TextStyle(fontWeight:FontWeight.w900))),body:CustomScrollView(slivers:[SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.fromLTRB(18,18,18,8),child:Container(padding:const EdgeInsets.all(24),decoration:BoxDecoration(gradient:LinearGradient(colors:[Theme.of(context).colorScheme.primary.withValues(alpha:.28),Theme.of(context).colorScheme.tertiary.withValues(alpha:.13)]),borderRadius:BorderRadius.circular(30)),child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(Icons.auto_stories_rounded,size:40),SizedBox(height:10),Text('İzle • Oku • Keşfet',style:TextStyle(fontSize:30,fontWeight:FontWeight.w900)),SizedBox(height:4),Text('Anime, manga, kitap, film ve belgesel. Spoilersız başlangıç rehberleri, kişisel liste ve BASEBALL tartışmaları.')])))),SliverToBoxAdapter(child:_discoveryGuide(context)),SliverToBoxAdapter(child:Padding(padding:const EdgeInsets.all(18),child:LayoutBuilder(builder:(c,b){final wide=b.maxWidth>720;final sportDrop=DropdownButtonFormField<String>(initialValue:sport,decoration:const InputDecoration(labelText:'Spor',prefixIcon:Icon(Icons.sports_rounded)),items:[for(final x in sports)DropdownMenuItem(value:x,child:Text(x))],onChanged:(v)=>setState(()=>sport=v??'Tümü'));final typeDrop=DropdownButtonFormField<String>(initialValue:type,decoration:const InputDecoration(labelText:'İçerik türü',prefixIcon:Icon(Icons.category_outlined)),items:[for(final x in types)DropdownMenuItem(value:x,child:Text(x))],onChanged:(v)=>setState(()=>type=v??'Tümü'));return Column(children:[TextField(onChanged:(v)=>setState(()=>query=v),decoration:const InputDecoration(prefixIcon:Icon(Icons.search_rounded),hintText:'Blue Lock, F1, taktik, boks…')),const SizedBox(height:10),if(wide)Row(children:[Expanded(child:sportDrop),const SizedBox(width:10),Expanded(child:typeDrop)])else Column(children:[sportDrop,const SizedBox(height:10),typeDrop]),SwitchListTile(contentPadding:EdgeInsets.zero,value:onlySaved,onChanged:(v)=>setState(()=>onlySaved=v),title:const Text('Sadece listemdekiler'),secondary:const Icon(Icons.bookmark_outline_rounded))]);}))),if(loading)const SliverToBoxAdapter(child:Center(child:CircularProgressIndicator()))else if(list.isEmpty)const SliverToBoxAdapter(child:Padding(padding:EdgeInsets.all(40),child:Center(child:Text('Bu filtrelerde içerik bulunamadı.'))))else SliverPadding(padding:const EdgeInsets.fromLTRB(18,0,18,24),sliver:SliverLayoutBuilder(builder:(context,c){final cols=c.crossAxisExtent>1120?3:c.crossAxisExtent>720?2:1;return SliverGrid(gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:cols,crossAxisSpacing:12,mainAxisSpacing:12,mainAxisExtent:310),delegate:SliverChildBuilderDelegate((_,i)=>_card(context,list[i]),childCount:list.length));}))]));}
 Widget _discoveryGuide(BuildContext context){
   final personalized=_cultureCatalog.where((x)=>followedSports.any((s){final a=x.sport.toLowerCase(),b=s.toLowerCase();return a.contains(b)||b.contains(a)||(_normalizeSport(b)==_normalizeSport(a));})).take(5).toList();
   final picks=personalized.isNotEmpty?personalized:_cultureCatalog.take(5).toList();
   const routes=<String,String>{'Futbola giriş':'Futbol','Basketbola giriş':'Basketbol','F1 / motor sporları':'Motor Sporları','Baseball öğren':'Baseball','Dövüş sporları':'Dövüş Sporları'};
   return Padding(padding:const EdgeInsets.fromLTRB(18,8,18,4),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
     Row(children:[const Expanded(child:Text('Bugün ne keşfet?',style:TextStyle(fontSize:20,fontWeight:FontWeight.w900))),if(followedSports.isNotEmpty)const Chip(label:Text('Takiplerine göre'))]),
     const SizedBox(height:8),
     SizedBox(height:116,child:ListView.separated(scrollDirection:Axis.horizontal,itemCount:picks.length,separatorBuilder:(_,__)=>const SizedBox(width:9),itemBuilder:(_,i){final x=picks[i];return SizedBox(width:230,child:Card(child:InkWell(borderRadius:BorderRadius.circular(14),onTap:()=>_open(context,x),child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(x.title,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w900)),const SizedBox(height:4),Text('${x.type} • ${x.sport}',maxLines:1,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.labelSmall),const SizedBox(height:7),Text(x.summary,maxLines:2,overflow:TextOverflow.ellipsis)])))));})) ,
     const SizedBox(height:16),
     const Text('Başlangıç rotaları',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),const SizedBox(height:8),
     Wrap(spacing:8,runSpacing:8,children:[for(final e in routes.entries)ActionChip(avatar:const Icon(Icons.route_rounded,size:18),label:Text(e.key),onPressed:()=>_openStarterRoute(e.key,e.value))]),
     const SizedBox(height:4),
   ]));
 }
 String _normalizeSport(String value){final v=value.toLowerCase();if(v.contains('futbol')&&!v.contains('amerikan'))return'futbol';if(v.contains('basket'))return'basketbol';if(v.contains('motor')||v=='f1'||v.contains('formula'))return'motor sporları';if(v.contains('baseball'))return'baseball';if(v.contains('dövüş')||v.contains('boks')||v.contains('mma'))return'dövüş sporları';return v;}
 Future<void> _openStarterRoute(String title,String target) async {
   final items=_cultureCatalog.where((x)=>_normalizeSport(x.sport)==_normalizeSport(target)).take(5).toList();
   await showModalBottomSheet<void>(
     context: context,
     isScrollControlled: true,
     showDragHandle: true,
     builder: (ctx) => DraggableScrollableSheet(
       expand: false,
       initialChildSize: .72,
       maxChildSize: .92,
       builder: (ctx,scroll) => ListView(
         controller: scroll,
         padding: const EdgeInsets.fromLTRB(20,0,20,28),
         children: [
           Text(title,style:const TextStyle(fontSize:26,fontWeight:FontWeight.w900)),
           const SizedBox(height:6),
           const Text('Spoiler vermeden temel kültürü öğrenmek için kısa bir rota. Sırayla ilerleyebilir, ilgini çekenleri listene ekleyebilirsin.'),
           const SizedBox(height:16),
           for(var i=0;i<items.length;i++)
             Card(
               child: ListTile(
                 leading: CircleAvatar(child:Text('${i+1}')),
                 title: Text(items[i].title,style:const TextStyle(fontWeight:FontWeight.w800)),
                 subtitle: Text(items[i].start,maxLines:2,overflow:TextOverflow.ellipsis),
                 trailing: const Icon(Icons.chevron_right),
                 onTap: () {
                   Navigator.pop(ctx);
                   _open(context,items[i]);
                 },
               ),
             ),
         ],
       ),
     ),
   );
 }

 Widget _card(BuildContext context,_CultureItem x){final s=state[x.key]??{},status=(s['status']??'plan').toString(),rating=(s['rating'] as num?)?.toInt();return Card(clipBehavior:Clip.antiAlias,child:InkWell(onTap:()=>_open(context,x),child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[Container(width:50,height:50,decoration:BoxDecoration(color:Theme.of(context).colorScheme.primary.withValues(alpha:.14),borderRadius:BorderRadius.circular(16)),child:Icon(_icon(x.type))),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(x.title,style:const TextStyle(fontSize:18,fontWeight:FontWeight.w900)),Text('${x.type} • ${x.sport}',style:Theme.of(context).textTheme.labelMedium)])),IconButton(tooltip:'Kaydet / koleksiyona ekle',onPressed:()=>_toggleSaved(x),icon:Icon(_saved(x)?Icons.bookmark_rounded:Icons.bookmark_add_outlined))]),const SizedBox(height:12),Text(x.summary,maxLines:3,overflow:TextOverflow.ellipsis),const Spacer(),Wrap(spacing:5,runSpacing:5,children:[Chip(label:Text(_statusLabel(status)),visualDensity:VisualDensity.compact),if(rating!=null)Chip(label:Text('★ $rating/5'),visualDensity:VisualDensity.compact),for(final t in x.tags.take(2))Chip(label:Text(t),visualDensity:VisualDensity.compact)]),const SizedBox(height:8),Row(children:[Expanded(child:FilledButton.tonalIcon(onPressed:()=>_open(context,x),icon:const Icon(Icons.expand_more),label:const Text('Rehberi aç'))),const SizedBox(width:8),IconButton(tooltip:'Tartışma aç',onPressed:()=>_discussion(x),icon:const Icon(Icons.forum_outlined))])]))));}
 IconData _icon(String t)=>t.contains('Anime')?Icons.animation_rounded:t.contains('Kitap')?Icons.menu_book_rounded:t.contains('Belgesel')?Icons.video_library_rounded:t.contains('Film')||t.contains('Dizi')?Icons.movie_filter_rounded:Icons.auto_stories_rounded;
 String _statusLabel(String s)=>switch(s){'watching'=>'İzliyorum','reading'=>'Okuyorum','done'=>'Tamamlandı','dropped'=>'Bıraktım',_=>'Planımda'};
 Future<void> _open(BuildContext context, _CultureItem x) async {
   await showModalBottomSheet<void>(
     context: context,
     isScrollControlled: true,
     showDragHandle: true,
     builder: (sheetContext) => DraggableScrollableSheet(
       expand: false,
       initialChildSize: .78,
       maxChildSize: .94,
       builder: (sheetContext, scroll) {
         final current = state[x.key] ?? const <String, dynamic>{};
         final status = (current['status'] ?? 'plan').toString();
         final rating = (current['rating'] as num?)?.toInt();
         return ListView(
           controller: scroll,
           padding: const EdgeInsets.fromLTRB(22, 4, 22, 30),
           children: [
             Text(x.title, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
             Text('${x.type} • ${x.sport}', style: TextStyle(color: Theme.of(sheetContext).colorScheme.primary, fontWeight: FontWeight.w800)),
             const SizedBox(height: 18),
             Text(x.summary, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
             const SizedBox(height: 14),
             Text(x.details, style: const TextStyle(fontSize: 16, height: 1.55)),
             const SizedBox(height: 18),
             Card(
               child: ListTile(
                 leading: const Icon(Icons.route_rounded),
                 title: const Text('Nereden başlamalı?', style: TextStyle(fontWeight: FontWeight.w900)),
                 subtitle: Text(x.start),
               ),
             ),
             const SizedBox(height: 12),
             DropdownButtonFormField<String>(
               initialValue: status,
               decoration: const InputDecoration(labelText: 'Listemdeki durum'),
               items: const [
                 DropdownMenuItem(value: 'plan', child: Text('Planımda')),
                 DropdownMenuItem(value: 'watching', child: Text('İzliyorum')),
                 DropdownMenuItem(value: 'reading', child: Text('Okuyorum')),
                 DropdownMenuItem(value: 'done', child: Text('Tamamlandı')),
                 DropdownMenuItem(value: 'dropped', child: Text('Bıraktım')),
               ],
               onChanged: (v) {
                 if (v != null) _saveState(x, status: v, saved: true);
               },
             ),
             const SizedBox(height: 12),
             Wrap(
               crossAxisAlignment: WrapCrossAlignment.center,
               spacing: 2,
               children: [
                 const Padding(
                   padding: EdgeInsets.only(right: 6),
                   child: Text('Puanım', style: TextStyle(fontWeight: FontWeight.w900)),
                 ),
                 for (var i = 1; i <= 5; i++)
                   IconButton(
                     visualDensity: VisualDensity.compact,
                     constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                     onPressed: () => _saveState(x, rating: i, saved: true),
                     icon: Icon(i <= (rating ?? 0) ? Icons.star_rounded : Icons.star_border_rounded),
                   ),
               ],
             ),
             const SizedBox(height: 12),
             Wrap(
               spacing: 8,
               runSpacing: 8,
               children: [
                 FilledButton.icon(
                   onPressed: () => _toggleSaved(x),
                   icon: Icon(_saved(x) ? Icons.bookmark_remove_outlined : Icons.bookmark_add_outlined),
                   label: Text(_saved(x) ? 'Listeden çıkar' : 'Listeme ekle'),
                 ),
                 OutlinedButton.icon(
                   onPressed: () => _discussion(x),
                   icon: const Icon(Icons.forum_outlined),
                   label: const Text('Tartışma aç'),
                 ),
                 OutlinedButton.icon(
                   onPressed: () => _legal(x),
                   icon: const Icon(Icons.open_in_new_rounded),
                   label: const Text('Yasal izleme/okuma ara'),
                 ),
               ],
             ),
           ],
         );
       },
     ),
   );
   if (mounted) setState(() {});
 }

 Future<void> _toggleSaved(_CultureItem x) async {
   final next = !_saved(x);
   try {
     await _saveState(x, saved: next);
     if (!next || !mounted) return;
     final picked = await pickCollection(context, ref);
     if (picked == null) return;
     await ref.read(v23SocialRepositoryProvider).addUniversalCollectionItem(
       collectionId: picked['id'].toString(),
       itemType: 'culture',
       sourceId: x.key,
       metadata: {
         'title': x.title,
         'type': x.type,
         'sport': x.sport,
         'summary': x.summary,
       },
     );
     ref.invalidate(collectionsProvider);
     QaDiagnostics.markEvent('culture_collection_saved');
     if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${picked['name']} koleksiyonuna eklendi.')));
   } catch (e) {
     QaDiagnostics.record(e, kind: 'culture_collection', context: 'Spor Kültürü');
     if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Kaydetme başarısız: $e')));
   }
 }

 Future<void> _discussion(_CultureItem x) async {
   QaDiagnostics.markArea('Spor Kültürü • Tartışma aç');
   final text = await showDialog<String>(
     context: context,
     builder: (_) => _CultureDiscussionDialog(title: x.title),
   );
   if (text == null || text.trim().isEmpty) return;
   try {
     await ref.read(postsRepositoryProvider).createPost(
       content: '${text.trim()}\n#${x.title.replaceAll(' ', '')} #SporKültürü',
       sport: _sportFor(x.sport),
       topic: 'Spor Kültürü',
     );
     ref.invalidate(feedItemsProvider);
     QaDiagnostics.markEvent('culture_discussion_created');
     if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Tartışma akışta yayınlandı.')));
   } catch (e, st) {
     QaDiagnostics.record(e, stack: st, kind: 'culture_discussion', context: 'Spor Kültürü');
     if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Tartışma açılamadı: $e')));
   }
 }
 SportCategory _sportFor(String s){final v=s.toLowerCase();if(v.contains('basket'))return SportCategory.basketbol;if(v.contains('baseball'))return SportCategory.baseball;if(v.contains('voley'))return SportCategory.voleybol;if(v.contains('motor'))return SportCategory.f1;if(v.contains('tenis'))return SportCategory.tenis;return SportCategory.futbol;}
 Future<void> _legal(_CultureItem x)async{final uri=Uri.parse('https://www.justwatch.com/tr/arama?q=${Uri.encodeComponent(x.title)}');if(!await launchUrl(uri,mode:LaunchMode.externalApplication)&&mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Yasal kaynak araması açılamadı.')));}
}

class _CultureDiscussionDialog extends StatefulWidget {
  const _CultureDiscussionDialog({required this.title});
  final String title;

  @override
  State<_CultureDiscussionDialog> createState() => _CultureDiscussionDialogState();
}

class _CultureDiscussionDialogState extends State<_CultureDiscussionDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: '${widget.title} hakkında ne düşünüyorsunuz?');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('${widget.title} tartışması'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLines: 4,
        maxLength: 500,
        textInputAction: TextInputAction.newline,
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
        FilledButton(
          onPressed: () {
            final value = _controller.text.trim();
            if (value.isNotEmpty) Navigator.pop(context, value);
          },
          child: const Text('Akışta yayınla'),
        ),
      ],
    );
  }
}

