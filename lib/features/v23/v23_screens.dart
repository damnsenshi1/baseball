import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/shared/models/sports_catalog.dart';
import '../../providers/matches_provider.dart';
import '../../core/media/post_media_view.dart';
import '../feed/providers/feed_providers.dart';
import '../reels/reels_screen.dart';
import 'v23_social_repository.dart';

class CloseFriendsScreen extends ConsumerStatefulWidget {
  const CloseFriendsScreen({super.key});
  @override ConsumerState<CloseFriendsScreen> createState() => _CloseFriendsScreenState();
}
class _CloseFriendsScreenState extends ConsumerState<CloseFriendsScreen> {
  final _q = TextEditingController();
  List<Map<String, dynamic>> results = const [];
  bool searching = false;
  @override void dispose(){_q.dispose();super.dispose();}
  Future<void> search() async {setState(()=>searching=true);try{results=await ref.read(v23SocialRepositoryProvider).searchPeople(_q.text);if(mounted)setState((){});}finally{if(mounted)setState(()=>searching=false);}}
  @override Widget build(BuildContext context){final current=ref.watch(closeFriendsProvider);return Scaffold(appBar:AppBar(title:const Text('Yakın Arkadaşlar',style:TextStyle(fontWeight:FontWeight.w900))),body:ListView(padding:const EdgeInsets.all(16),children:[Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(gradient:LinearGradient(colors:[Theme.of(context).colorScheme.primary.withValues(alpha:.24),Theme.of(context).colorScheme.tertiary.withValues(alpha:.10)]),borderRadius:BorderRadius.circular(24)),child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(Icons.star_rounded,size:34),SizedBox(height:8),Text('Yeşil halka senin kontrolünde.',style:TextStyle(fontSize:22,fontWeight:FontWeight.w900)),Text('Yakın arkadaş görünürlüğündeki gönderi ve hikâyeleri yalnız bu listedekiler görebilir.')])) ,const SizedBox(height:14),TextField(controller:_q,onSubmitted:(_)=>search(),decoration:InputDecoration(prefixIcon:const Icon(Icons.search_rounded),hintText:'Kullanıcı ara…',suffixIcon:IconButton(onPressed:search,icon:searching?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.arrow_forward_rounded)))),if(results.isNotEmpty)...[const SizedBox(height:8),...results.map((p)=>_person(context,p,false,()=>_set(p['id'].toString(),true)))],const SizedBox(height:18),const Text('Listen',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),const SizedBox(height:8),...current.when(loading:()=>[const Center(child:CircularProgressIndicator())],error:(e,_)=>[Text('Liste yüklenemedi: $e')],data:(items)=>items.isEmpty?[const Padding(padding:EdgeInsets.all(22),child:Text('Henüz yakın arkadaş eklemedin.'))]:items.map((p)=>_person(context,p,true,()=>_set(p['id'].toString(),false))).toList())]));}
  Widget _person(BuildContext c,Map<String,dynamic> p,bool added,VoidCallback tap){final a=(p['avatar_url']??'').toString();return Card(child:ListTile(leading:CircleAvatar(backgroundImage:a.isEmpty?null:NetworkImage(a),child:a.isEmpty?const Icon(Icons.person_outline):null),title:Text((p['display_name']??p['username']??'Kullanıcı').toString(),style:const TextStyle(fontWeight:FontWeight.w800)),subtitle:Text('@${p['username']??''}'),trailing:added?OutlinedButton(onPressed:tap,child:const Text('Çıkar')):FilledButton.tonal(onPressed:tap,child:const Text('Ekle'))));}
  Future<void> _set(String id,bool enabled)async{await ref.read(v23SocialRepositoryProvider).setCloseFriend(id,enabled);ref.invalidate(closeFriendsProvider);if(enabled&&mounted)setState(()=>results=results.where((e)=>e['id'].toString()!=id).toList());}
}

class CollectionsScreen extends ConsumerWidget {
  const CollectionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(collectionsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Koleksiyonlar', style: TextStyle(fontWeight: FontWeight.w900)),
        actions: [
          IconButton(
            onPressed: () => _new(context, ref),
            icon: const Icon(Icons.create_new_folder_outlined),
          ),
        ],
      ),
      body: data.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Koleksiyonlar yüklenemedi: $e')),
        data: (items) {
          if (items.isEmpty) {
            return Center(
              child: FilledButton.icon(
                onPressed: () => _new(context, ref),
                icon: const Icon(Icons.add),
                label: const Text('İlk koleksiyonunu oluştur'),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (_, i) {
              final item = items[i];
              return Card(
                child: ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.bookmarks_rounded)),
                  title: Text(item['name'].toString(), style: const TextStyle(fontWeight: FontWeight.w900)),
                  subtitle: Text('${item['count'] ?? 0} kayıt'),
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == 'delete') {
                        await ref.read(v23SocialRepositoryProvider).deleteCollection(item['id'].toString());
                        ref.invalidate(collectionsProvider);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'delete', child: Text('Koleksiyonu sil')),
                    ],
                  ),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CollectionDetailScreen(
                        id: item['id'].toString(),
                        title: item['name'].toString(),
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _new(BuildContext context, WidgetRef ref) async {
    final ctl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Yeni koleksiyon'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Örn. Transfer, Fitness, İzlenecekler'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialog, ctl.text.trim()), child: const Text('Oluştur')),
        ],
      ),
    );
    ctl.dispose();
    if (name != null && name.isNotEmpty) {
      await ref.read(v23SocialRepositoryProvider).createCollection(name);
      ref.invalidate(collectionsProvider);
    }
  }
}

class CollectionDetailScreen extends ConsumerStatefulWidget{const CollectionDetailScreen({super.key,required this.id,required this.title});final String id,title;@override ConsumerState<CollectionDetailScreen> createState()=>_CollectionDetailState();}
class _CollectionDetailState extends ConsumerState<CollectionDetailScreen>{late Future<List<Map<String,dynamic>>> future;@override void initState(){super.initState();future=ref.read(v23SocialRepositoryProvider).collectionItems(widget.id);}@override Widget build(BuildContext c)=>Scaffold(appBar:AppBar(title:Text(widget.title)),body:FutureBuilder<List<Map<String,dynamic>>>(future:future,builder:(c,s){final items=s.data??const[];if(s.connectionState==ConnectionState.waiting)return const Center(child:CircularProgressIndicator());if(items.isEmpty)return const Center(child:Text('Bu koleksiyon henüz boş.'));return ListView.separated(padding:const EdgeInsets.all(16),itemCount:items.length,separatorBuilder:(_,__)=>const Divider(),itemBuilder:(_,i){final x=items[i],meta=(x['metadata'] as Map?)??const{};return ListTile(leading:Icon(switch(x['item_type']){'reel'=>Icons.movie_rounded,'news'=>Icons.newspaper_rounded,'culture'=>Icons.auto_stories_rounded,'match'=>Icons.sports_score_rounded,_=>Icons.bookmark_rounded}),title:Text((meta['title']??x['item_id']).toString()),subtitle:Text(x['item_type'].toString()),trailing:IconButton(onPressed:()async{await ref.read(v23SocialRepositoryProvider).removeCollectionItem(x['id'].toString());setState(()=>future=ref.read(v23SocialRepositoryProvider).collectionItems(widget.id));},icon:const Icon(Icons.delete_outline)));});}));}

class SportsFollowingScreen extends ConsumerWidget{
  const SportsFollowingScreen({super.key});
  @override Widget build(BuildContext context,WidgetRef ref){
    final followed=ref.watch(followedEntitiesProvider).valueOrNull??const<Map<String,dynamic>>[];
    final keys=followed.map((e)=>'${e['entity_type']}:${e['entity_key']}').toSet();
    final sports=<String>[];
    for(final league in fullSportsCatalog){if(!sports.contains(league.sport))sports.add(league.sport);}
    Future<void> toggle(String type,String key,String label)async{
      await ref.read(v23SocialRepositoryProvider).toggleEntity(type:type,key:key,label:label);
      ref.invalidate(followedEntitiesProvider);
      ref.invalidate(feedItemsProvider);
    }
    return Scaffold(
      appBar:AppBar(title:const Text('Takip Ettiğin Sporlar',style:TextStyle(fontWeight:FontWeight.w900))),
      body:ListView(padding:const EdgeInsets.all(16),children:[
        Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(gradient:LinearGradient(colors:[Theme.of(context).colorScheme.primary.withValues(alpha:.18),Theme.of(context).colorScheme.surfaceContainerHigh]),borderRadius:BorderRadius.circular(22)),child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('Akışını sen belirle',style:TextStyle(fontSize:20,fontWeight:FontWeight.w900)),SizedBox(height:5),Text('Takip ettiğin spor, lig ve takımlar Sana Özel akışında daha güçlü ağırlık alır. Seçim zorunlu değil.')])) ,
        const SizedBox(height:18),
        const Text('Sporlar',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),const SizedBox(height:8),
        Wrap(spacing:7,runSpacing:7,children:[for(final sport in sports)FilterChip(selected:keys.contains('sport:$sport'),avatar:const Icon(Icons.sports_score_rounded,size:17),label:Text(sport),onSelected:(_)=>toggle('sport',sport,sport))]),
        const SizedBox(height:22),
        const Text('Ligler ve organizasyonlar',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),const SizedBox(height:8),
        Wrap(spacing:7,runSpacing:7,children:[for(final league in fullSportsCatalog)FilterChip(selected:keys.contains('league:${league.league}'),label:Text(league.league),onSelected:(_)=>toggle('league',league.league,league.league))]),
        const SizedBox(height:22),
        const Text('Takımlar / alt konular',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),const SizedBox(height:10),
        for(final league in fullSportsCatalog)...[
          ExpansionTile(tilePadding:EdgeInsets.zero,title:Text(league.league,style:const TextStyle(fontWeight:FontWeight.w900)),subtitle:Text(league.sport),children:[Align(alignment:Alignment.centerLeft,child:Padding(padding:const EdgeInsets.only(bottom:14),child:Wrap(spacing:7,runSpacing:7,children:[for(final t in league.teams)FilterChip(selected:keys.contains('team:$t'),label:Text(t),onSelected:(_)=>toggle('team',t,t))])))]),
        ]
      ]),
    );
  }
}


class CreatorInsightsScreen extends ConsumerWidget{const CreatorInsightsScreen({super.key});@override Widget build(BuildContext c,WidgetRef ref){final x=ref.watch(creatorInsightsProvider);return Scaffold(appBar:AppBar(title:const Text('İçerik İstatistikleri',style:TextStyle(fontWeight:FontWeight.w900))),body:x.when(loading:()=>const Center(child:CircularProgressIndicator()),error:(e,_)=>Center(child:Text('İstatistikler yüklenemedi: $e')),data:(m){final cards=[('Gönderi',m['posts']??0,Icons.article_outlined),('Hikâye',m['stories']??0,Icons.auto_stories_outlined),('Takipçi',m['followers']??0,Icons.people_alt_outlined),('Beğeni',m['likes']??0,Icons.favorite_border),('Yorum',m['comments']??0,Icons.mode_comment_outlined),('Kaydetme',m['saves']??0,Icons.bookmark_border)];return GridView.builder(padding:const EdgeInsets.all(16),gridDelegate:const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent:300,mainAxisExtent:150,crossAxisSpacing:12,mainAxisSpacing:12),itemCount:cards.length,itemBuilder:(_,i){final a=cards[i];return Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(a.$3),const Spacer(),Text('${a.$2}',style:const TextStyle(fontSize:32,fontWeight:FontWeight.w900)),Text(a.$1)])));});}));}}

class DraftsScreen extends ConsumerWidget {
  const DraftsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data=ref.watch(draftsProvider);
    return Scaffold(
      appBar:AppBar(title:const Text('Taslaklar',style:TextStyle(fontWeight:FontWeight.w900))),
      body:data.when(
        loading:()=>const Center(child:CircularProgressIndicator()),
        error:(e,_)=>Center(child:Text('Taslaklar yüklenemedi: $e')),
        data:(items){
          if(items.isEmpty)return const Center(child:Text('Kaydedilmiş taslak yok.'));
          return ListView.separated(
            padding:const EdgeInsets.all(16),
            itemCount:items.length,
            separatorBuilder:(_,__)=>const SizedBox(height:10),
            itemBuilder:(_,i){
              final d=Map<String,dynamic>.from(items[i] as Map);
              final payload=Map<String,dynamic>.from(d['payload'] is Map?d['payload'] as Map:const{});
              final kind=(d['kind']??'post').toString();
              final media=_draftMedia(payload,kind);
              final mediaType=_draftMediaType(payload,kind);
              final text=_draftText(payload,kind);
              final detail=_draftDetail(payload,kind);
              final mediaState=(payload['media_state']??'').toString();
              final mediaError=(payload['media_error']??'').toString();
              return Card(
                clipBehavior:Clip.antiAlias,
                child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                  if(media.isNotEmpty)SizedBox(height:190,child:PostMediaView(url:media,mediaType:mediaType)),
                  Padding(
                    padding:const EdgeInsets.fromLTRB(14,13,8,12),
                    child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      CircleAvatar(child:Icon(kind=='reel'?Icons.movie_outlined:kind=='story'?Icons.auto_stories_outlined:Icons.article_outlined)),
                      const SizedBox(width:11),
                      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                        Row(children:[
                          Expanded(child:Text(kind=='reel'?'Reels taslağı':kind=='story'?'Story taslağı':'Gönderi taslağı',style:const TextStyle(fontWeight:FontWeight.w900,fontSize:16))),
                          if(media.isNotEmpty)const Chip(label:Text('Medya korundu'),visualDensity:VisualDensity.compact)
                          else if(mediaState=='local_pending')const Chip(label:Text('Video bekliyor'),visualDensity:VisualDensity.compact),
                        ]),
                        if(text.isNotEmpty)...[const SizedBox(height:4),Text(text,maxLines:3,overflow:TextOverflow.ellipsis)],
                        if(detail.isNotEmpty)...[const SizedBox(height:6),Text(detail,maxLines:2,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.bodySmall)],
                        if(mediaError.isNotEmpty)...[const SizedBox(height:6),Text('Video: $mediaError',maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(color:Theme.of(context).colorScheme.error,fontSize:12))],
                        const SizedBox(height:5),
                        Text(d['scheduled_for']==null?'Taslak':'Zamanlanmış',style:TextStyle(color:Theme.of(context).colorScheme.primary,fontSize:12,fontWeight:FontWeight.w800)),
                      ])),
                      if(kind=='reel')IconButton(tooltip:'Taslağı düzenle',onPressed:()async{await Navigator.push(context,MaterialPageRoute(builder:(_)=>ReelComposerScreen(initialDraft:d)));ref.invalidate(draftsProvider);},icon:const Icon(Icons.edit_outlined)),
                      IconButton(tooltip:'Taslağı sil',onPressed:()async{await ref.read(v23SocialRepositoryProvider).deleteDraft(d['id'].toString());ref.invalidate(draftsProvider);},icon:const Icon(Icons.delete_outline)),
                    ]),
                  ),
                ]),
              );
            },
          );
        },
      ),
    );
  }

  String _draftMedia(Map<String,dynamic> payload,String kind){
    if(kind=='story'){
      final items=payload['items'];
      if(items is List){for(final raw in items){if(raw is Map){final u=(raw['media_url']??'').toString();if(u.isNotEmpty)return u;}}}
      return '';
    }
    return (payload['media_url']??'').toString();
  }

  String _draftMediaType(Map<String,dynamic> payload,String kind){
    if(kind=='story'){
      final items=payload['items'];
      if(items is List){for(final raw in items){if(raw is Map&&(raw['media_url']??'').toString().isNotEmpty)return (raw['media_type']??'auto').toString();}}
    }
    return (payload['media_type']??(kind=='reel'?'video':'auto')).toString();
  }

  String _draftText(Map<String,dynamic> payload,String kind){
    if(kind=='story'){
      final items=payload['items'];
      if(items is List&&items.isNotEmpty&&items.first is Map)return ((items.first as Map)['text']??'').toString();
    }
    return (payload['caption']??payload['content']??'').toString();
  }

  String _draftDetail(Map<String,dynamic> payload,String kind){
    final parts=<String>[];
    final visibility=(payload['visibility']??'').toString();if(visibility.isNotEmpty)parts.add(visibility);
    final location=(payload['location']??'').toString();if(location.isNotEmpty)parts.add(location);
    final sport=(payload['sport']??'').toString();if(sport.isNotEmpty&&sport!='all')parts.add(sport);
    if(kind=='story'&&payload['items'] is List)parts.add('${(payload['items'] as List).length} hikâye');
    return parts.join(' • ');
  }
}

class HighlightsManagerScreen extends ConsumerWidget {
  const HighlightsManagerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlights = ref.watch(highlightsProvider);
    final repo = ref.read(v23SocialRepositoryProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Öne Çıkanlar', style: TextStyle(fontWeight: FontWeight.w900)),
        actions: [
          IconButton(
            tooltip: 'Yeni öne çıkan',
            onPressed: () => _new(context, ref),
            icon: const Icon(Icons.add_circle_outline_rounded),
          ),
        ],
      ),
      body: highlights.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Öne çıkanlar yüklenemedi: $e')),
        data: (items) => FutureBuilder<List<Map<String, dynamic>>>(
          future: repo.ownStoryArchive(),
          builder: (context, archiveSnapshot) {
            final archive = archiveSnapshot.data ?? const <Map<String, dynamic>>[];
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    gradient: LinearGradient(colors: [
                      Theme.of(context).colorScheme.primary.withValues(alpha: .20),
                      Theme.of(context).colorScheme.surfaceContainerHigh,
                    ]),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.auto_awesome_rounded, size: 32),
                      SizedBox(height: 8),
                      Text('Hikâyelerini profilinde kalıcı tut.', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                      SizedBox(height: 5),
                      Text('Aktif veya süresi dolmuş kendi hikâyelerini Story Arşivi’nden seçip Öne Çıkanlar’a ekleyebilirsin.'),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                if (archiveSnapshot.connectionState == ConnectionState.waiting)
                  const LinearProgressIndicator()
                else
                  Text('${archive.length} arşiv hikâyesi kullanılabilir', style: Theme.of(context).textTheme.labelMedium),
                const SizedBox(height: 12),
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 34),
                    child: Column(children: [
                      const Icon(Icons.auto_awesome_outlined, size: 46),
                      const SizedBox(height: 10),
                      const Text('Henüz Öne Çıkan yok.', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 5),
                      const Text('Eski veya mevcut bir hikâyeyi seçerek ilk koleksiyonunu oluştur.', textAlign: TextAlign.center),
                      const SizedBox(height: 14),
                      FilledButton.icon(onPressed: () => _new(context, ref), icon: const Icon(Icons.add_rounded), label: const Text('Öne Çıkan oluştur')),
                    ]),
                  )
                else
                  for (final item in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Card(
                        child: ListTile(
                          contentPadding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
                          leading: _highlightPreview(context, item),
                          title: Text(item['title'].toString(), style: const TextStyle(fontWeight: FontWeight.w900)),
                          subtitle: Text('${item['count'] ?? 0} hikâye • dokun ve yönet'),
                          onTap: () => _manage(context, ref, item, archive),
                          trailing: PopupMenuButton<String>(
                            onSelected: (value) async {
                              if (value == 'delete') {
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (d) => AlertDialog(
                                    title: const Text('Öne Çıkanı sil?'),
                                    content: const Text('Hikâyeler arşivden silinmez; yalnız profilindeki bu koleksiyon kaldırılır.'),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Vazgeç')),
                                      FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Sil')),
                                    ],
                                  ),
                                ) ?? false;
                                if (ok) {
                                  await repo.deleteHighlight(item['id'].toString());
                                  ref.invalidate(highlightsProvider);
                                }
                              }
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'delete', child: Text('Öne Çıkanı sil')),
                            ],
                          ),
                        ),
                      ),
                    ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _highlightPreview(BuildContext context, Map<String, dynamic> item) {
    final url = (item['cover_url'] ?? item['preview_url'] ?? '').toString();
    final type = (item['preview_media_type'] ?? 'image').toString();
    return Container(
      width: 54,
      height: 54,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(colors: [Theme.of(context).colorScheme.primary, Theme.of(context).colorScheme.tertiary]),
      ),
      child: ClipOval(
        child: url.isEmpty
            ? ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest, child: const Icon(Icons.auto_awesome_rounded))
            : type == 'video'
                ? Stack(fit: StackFit.expand, children: [
                    ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest),
                    const Center(child: Icon(Icons.play_arrow_rounded)),
                  ])
                : Image.network(url, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.auto_awesome_rounded)),
      ),
    );
  }

  Future<void> _new(BuildContext context, WidgetRef ref) async {
    final ctl = TextEditingController();
    final title = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Öne Çıkan adı'),
        content: TextField(controller: ctl, autofocus: true, maxLength: 40, decoration: const InputDecoration(hintText: 'Örn. Maç Günleri')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(d, ctl.text.trim()), child: const Text('Devam')),
        ],
      ),
    );
    ctl.dispose();
    if (title == null || title.trim().isEmpty || !context.mounted) return;

    final repo = ref.read(v23SocialRepositoryProvider);
    final id = await repo.createHighlight(title);
    ref.invalidate(highlightsProvider);
    final archive = await repo.ownStoryArchive();
    if (context.mounted) await _pickArchiveStory(context, ref, id, archive);
  }

  Future<void> _manage(BuildContext context, WidgetRef ref, Map<String, dynamic> highlight, List<Map<String, dynamic>> archive) async {
    final repo = ref.read(v23SocialRepositoryProvider);
    final id = (highlight['id'] ?? '').toString();
    if (id.isEmpty) return;
    var rows = await repo.highlightStoryRows(id);
    if (!context.mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheet) => FractionallySizedBox(
        heightFactor: .82,
        child: StatefulBuilder(
          builder: (sheet, setSheet) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                Row(children: [
                  Expanded(child: Text(highlight['title'].toString(), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900))),
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      final added = await _pickArchiveStory(sheet, ref, id, archive);
                      if (added) {
                        rows = await repo.highlightStoryRows(id);
                        setSheet(() {});
                      }
                    },
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Hikâye ekle'),
                  ),
                ]),
                const SizedBox(height: 6),
                const Text('Buradaki hikâyeler 24 saat dolsa da profilindeki Öne Çıkanlar bölümünde kalır.'),
                const SizedBox(height: 14),
                if (rows.isEmpty)
                  const Padding(padding: EdgeInsets.all(28), child: Center(child: Text('Bu Öne Çıkan henüz boş. Arşivden hikâye ekle.')))
                else
                  for (final row in rows)
                    Card(
                      child: ListTile(
                        leading: _archiveThumb(row),
                        title: Text((row['caption'] ?? '').toString().trim().isEmpty ? 'Hikâye' : row['caption'].toString(), maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(_archiveDate(row)),
                        trailing: IconButton(
                          tooltip: 'Öne Çıkandan çıkar',
                          onPressed: () async {
                            await repo.removeStoryFromHighlight(id, row['id'].toString());
                            rows = await repo.highlightStoryRows(id);
                            ref.invalidate(highlightsProvider);
                            setSheet(() {});
                          },
                          icon: const Icon(Icons.remove_circle_outline_rounded),
                        ),
                      ),
                    ),
              ],
            );
          },
        ),
      ),
    );
    ref.invalidate(highlightsProvider);
  }

  Future<bool> _pickArchiveStory(BuildContext context, WidgetRef ref, String highlightId, List<Map<String, dynamic>> archive) async {
    if (archive.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Arşivinde eklenebilecek hikâye yok.')));
      return false;
    }
    final row = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheet) => FractionallySizedBox(
        heightFactor: .72,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 24),
          children: [
            const ListTile(
              title: Text('Story Arşivi', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
              subtitle: Text('Mevcut veya süresi dolmuş bir hikâyeyi seç.'),
            ),
            for (final story in archive)
              Card(
                child: ListTile(
                  leading: _archiveThumb(story),
                  title: Text((story['caption'] ?? '').toString().trim().isEmpty ? ((story['media_type'] ?? '') == 'video' ? 'Video hikâye' : 'Hikâye') : story['caption'].toString(), maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(_archiveDate(story)),
                  onTap: () => Navigator.pop(sheet, story),
                ),
              ),
          ],
        ),
      ),
    );
    if (row == null) return false;
    await ref.read(v23SocialRepositoryProvider).addStoryToHighlight(highlightId, row['id'].toString());
    ref.invalidate(highlightsProvider);
    return true;
  }

  Widget _archiveThumb(Map<String, dynamic> row) {
    final url = (row['media_url'] ?? '').toString();
    final type = (row['media_type'] ?? 'image').toString();
    if (url.isEmpty) return const CircleAvatar(child: Icon(Icons.text_fields_rounded));
    if (type == 'video') return const CircleAvatar(child: Icon(Icons.play_arrow_rounded));
    return CircleAvatar(backgroundImage: NetworkImage(url), onBackgroundImageError: (_, __) {});
  }

  String _archiveDate(Map<String, dynamic> row) {
    final created = DateTime.tryParse((row['created_at'] ?? '').toString())?.toLocal();
    final expires = DateTime.tryParse((row['expires_at'] ?? '').toString());
    final state = expires != null && expires.isBefore(DateTime.now().toUtc()) ? 'Arşiv' : 'Aktif';
    if (created == null) return state;
    return '$state • ${created.day}.${created.month}.${created.year}';
  }
}

class SportsCalendarScreen extends ConsumerWidget{const SportsCalendarScreen({super.key});@override Widget build(BuildContext c,WidgetRef ref){final matches=ref.watch(upcomingMatchesProvider),followed=ref.watch(followedEntitiesProvider).valueOrNull??const<Map<String,dynamic>>[];return Scaffold(appBar:AppBar(title:const Text('Spor Takvimi',style:TextStyle(fontWeight:FontWeight.w900)),actions:[IconButton(onPressed:()=>c.push('/live-scores'),icon:const Icon(Icons.live_tv_rounded))]),body:ListView(padding:const EdgeInsets.all(16),children:[if(followed.isNotEmpty)...[const Text('Takiplerin',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),const SizedBox(height:8),Wrap(spacing:7,runSpacing:7,children:[for(final x in followed)Chip(label:Text(x['label'].toString()))]),const SizedBox(height:18)],const Text('Yaklaşan karşılaşmalar',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),const SizedBox(height:8),if(matches.isEmpty)Card(child:ListTile(leading:const Icon(Icons.event_busy_outlined),title:const Text('Şu an yerel takvim verisi yok'),subtitle:const Text('Canlı Merkezi çoklu lig akışını açmak için dokun.'),onTap:()=>c.push('/live-scores')))else for(final m in matches)Card(child:ListTile(leading:const Icon(Icons.sports_baseball_rounded),title:Text('${m.homeTeam} — ${m.awayTeam}',style:const TextStyle(fontWeight:FontWeight.w800)),subtitle:Text('${m.league} • ${m.dateTime.toLocal()}')))]));}}
