import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/feed_item.dart';
import '../../shared/models/sport_category.dart';
import '../data/posts_repository.dart';
import '../providers/feed_providers.dart';
import '../../social/data/social_repository.dart';
import '../../moderation/report_dialog.dart';
import '../../news/news_share_bus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../v23/v23_social_repository.dart';
import '../../../core/social/collection_picker.dart';
import '../../../core/media/post_media_view.dart';

final _repostedByMeProvider=FutureProvider.family<bool,String>((ref,id)=>ref.read(postsRepositoryProvider).isReposted(id));

class FeedItemCard extends ConsumerStatefulWidget {
  final FeedItem item;
  const FeedItemCard({super.key, required this.item});

  @override
  ConsumerState<FeedItemCard> createState() => _FeedItemCardState();
}

class _FeedItemCardState extends ConsumerState<FeedItemCard> {
  late bool _liked;
  late int _likeCount;
  bool? _localReposted;

  FeedItem get item => widget.item;

  @override
  void initState() {
    super.initState();
    _liked = item.isLikedByMe;
    _likeCount = item.likeCount;
  }

  @override
  void didUpdateWidget(covariant FeedItemCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != item.id || oldWidget.item.isLikedByMe != item.isLikedByMe) {
      _liked = item.isLikedByMe;
      _likeCount = item.likeCount;
    }
  }

  Future<void> _toggleLike(BuildContext context, {bool forceLike = false}) async {
    if (forceLike && _liked) return;
    final before = _liked;
    setState(() {
      _liked = forceLike ? true : !before;
      _likeCount = (_likeCount + (before ? -1 : 1)).clamp(0, 1 << 30).toInt();
    });
    try {
      await ref.read(postsRepositoryProvider).toggleLike(item.id, before);
      ref.invalidate(feedItemsProvider);
      ref.invalidate(myLikedPostsProvider);
    } catch (_) {
      if (mounted) {
        setState(() {
          _liked = before;
          _likeCount = item.likeCount;
        });
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Beğeni kaydedilemedi.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext c) {
    final bookmarked =
        ref.watch(bookmarksProvider).valueOrNull?.contains(item.id) ?? false;
    final mine = Supabase.instance.client.auth.currentUser?.id == item.userId;
    final reposted=_localReposted ?? (ref.watch(_repostedByMeProvider(item.id)).valueOrNull??false);
    final news=NewsShareDraft.decode(item.body); final newsComment=NewsShareDraft.comment(item.body);
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: InkWell(
        onTap: () => c.push('/post/${item.id}'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  GestureDetector(
                    onTap: () => c.push('/user/${item.userId}'),
                    child: CircleAvatar(
                      backgroundImage: item.authorAvatarUrl.isEmpty
                          ? null
                          : NetworkImage(item.authorAvatarUrl),
                      child: item.authorAvatarUrl.isEmpty
                          ? Text(item.author.isEmpty ? '?' : item.author[0])
                          : null,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.author,
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                        if(item.collaboratorNames.isNotEmpty) Text('↔ ${item.collaboratorNames.join(', ')} ile ortak',style:TextStyle(color:Theme.of(c).colorScheme.primary,fontSize:11,fontWeight:FontWeight.w800)),
                        Text(
                          '${item.authorUsername.isEmpty ? '' : '@${item.authorUsername} • '}${item.sport==SportCategory.all?'':('${item.sport.title} • ')}${item.timeLabel}',
                          style: const TextStyle(
                            color: Colors.grey,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Gönderi seçenekleri',
                    onSelected: (v) => action(c, ref, v),
                    itemBuilder: (_) => mine ? [
                      PopupMenuItem(value: 'pin', child: Row(children:[Icon(item.isPinned?Icons.push_pin_rounded:Icons.push_pin_outlined),const SizedBox(width:12),Text(item.isPinned?'Sabitlemeyi kaldır':'Profile sabitle')])),
                      const PopupMenuItem(value: 'collection', child: Row(children:[Icon(Icons.bookmarks_outlined),SizedBox(width:12),Text('Koleksiyona ekle')])),
                      const PopupMenuItem(value: 'edit', child: Row(children:[Icon(Icons.edit_outlined),SizedBox(width:12),Text('Düzenle')])),
                      const PopupMenuItem(value: 'hide', child: Row(children:[Icon(Icons.visibility_off_outlined),SizedBox(width:12),Text('Gizle')])),
                      const PopupMenuItem(value: 'delete', child: Row(children:[Icon(Icons.delete_outline),SizedBox(width:12),Text('Sil')])),
                    ] : const [
                      PopupMenuItem(value: 'collection', child: Row(children:[Icon(Icons.bookmarks_outlined),SizedBox(width:12),Text('Koleksiyona ekle')])),
                      PopupMenuItem(value: 'report', child: Row(children:[Icon(Icons.flag_outlined),SizedBox(width:12),Text('Şikayet et')])),
                      PopupMenuItem(value: 'mute', child: Row(children:[Icon(Icons.volume_off_outlined),SizedBox(width:12),Text('Kullanıcıyı sessize al')])),
                    ],
                  ),
                ],
              ),
              if (item.isPinned) ...[
                const SizedBox(height: 7),
                Row(
                  children: [
                    Icon(Icons.push_pin_rounded, size: 15, color: Theme.of(c).colorScheme.primary),
                    const SizedBox(width: 5),
                    Text('Sabitlendi', style: TextStyle(color: Theme.of(c).colorScheme.primary, fontSize: 12, fontWeight: FontWeight.w800)),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              if(item.tags.isNotEmpty) Wrap(spacing:6,runSpacing:6,children:item.tags.map((x)=>ActionChip(label:Text('#$x'),visualDensity:VisualDensity.compact,onPressed:()=>c.push('/topic/${Uri.encodeComponent(x)}'))).toList()),
              const SizedBox(height: 6),
              if(news==null) Text(_cleanLegacyBody(item.body),style: const TextStyle(fontSize: 16, height: 1.4)) else ...[
                if(newsComment.trim().isNotEmpty) Padding(padding:const EdgeInsets.only(bottom:10),child:Text(newsComment,style:const TextStyle(fontSize:16,height:1.4))),
                _SharedNewsCard(news:news),
              ],
              if(item.locationLabel.isNotEmpty || item.audioTitle.isNotEmpty || item.visibility!='public') ...[
                const SizedBox(height:8),
                Wrap(spacing:8,runSpacing:6,children:[
                  if(item.locationLabel.isNotEmpty)Chip(avatar:const Icon(Icons.location_on_outlined,size:16),label:Text(item.locationLabel),visualDensity:VisualDensity.compact),
                  if(item.audioTitle.isNotEmpty)Chip(avatar:const Icon(Icons.music_note_rounded,size:16),label:Text(item.audioTitle),visualDensity:VisualDensity.compact),
                  if(item.visibility!='public')Chip(avatar:Icon(item.visibility=='close_friends'?Icons.star_rounded:item.visibility=='only_me'?Icons.lock_outline:Icons.people_outline,size:16),label:Text(switch(item.visibility){'followers'=>'Takipçiler','close_friends'=>'Yakın arkadaşlar','only_me'=>'Sadece ben',_=>item.visibility}),visualDensity:VisualDensity.compact),
                ]),
              ],
              if(item.pollQuestion.isNotEmpty && item.pollOptions.isNotEmpty) ...[
                const SizedBox(height:14),
                Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:Theme.of(c).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(18)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text(item.pollQuestion,style:const TextStyle(fontWeight:FontWeight.w900,fontSize:16)),const SizedBox(height:10),
                  ...List.generate(item.pollOptions.length,(i){final total=item.pollVotes.fold<int>(0,(a,b)=>a+b);final votes=i<item.pollVotes.length?item.pollVotes[i]:0;final pct=total==0?0:(votes*100/total).round();final selected=item.pollMyChoice==i;return Padding(padding:const EdgeInsets.only(bottom:7),child:SizedBox(width:double.infinity,child:OutlinedButton(onPressed:item.pollMyChoice>=0?null:()async{await ref.read(postsRepositoryProvider).votePoll(item.id,i);ref.invalidate(feedItemsProvider);},child:Row(children:[Expanded(child:Text(item.pollOptions[i])),if(item.pollMyChoice>=0)Text('$pct%'),if(selected)...[const SizedBox(width:6),const Icon(Icons.check_circle,size:18)]]))));}),
                  Text('${item.pollVotes.fold<int>(0,(a,b)=>a+b)} oy',style:const TextStyle(color:Colors.grey,fontSize:12))
                ])),
              ],
              if (item.imageUrl.isNotEmpty) ...[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 520),
                    child: SizedBox(
                      width: double.infinity,
                      child: PostMediaView(
                        url: item.imageUrl,
                        mediaType: _looksLikeVideo(item.imageUrl) ? 'video' : 'image',
                        maxHeight: _looksLikeVideo(item.imageUrl) ? 360 : 520,
                        onDoubleTap: () => _toggleLike(c, forceLike: true),
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  IconButton(
                    icon: Icon(
                      _liked ? Icons.favorite : Icons.favorite_border,
                    ),
                    color: _liked ? Colors.red : null,
                    onPressed: () => _toggleLike(c),
                  ),
                  Text('$_likeCount'),
                  const SizedBox(width: 10),
                  IconButton(
                    icon: const Icon(Icons.chat_bubble_outline),
                    onPressed: () => c.push('/post/${item.id}'),
                  ),
                  Text('${item.commentCount}'),
                  const SizedBox(width:10),
                  IconButton(
                    tooltip:reposted?'Yeniden paylaşımı kaldır':'Yeniden paylaş',
                    color:reposted?Theme.of(c).colorScheme.primary:null,
                    icon:const Icon(Icons.repeat_rounded),
                    onPressed:() async {
                      setState(()=>_localReposted=!reposted);
                      try{
                        await ref.read(postsRepositoryProvider).toggleRepost(item.id);
                        ref.invalidate(_repostedByMeProvider(item.id));
                        ref.invalidate(myRepostsProvider);
                      }catch(e){
                        if (mounted) {
                          setState(()=>_localReposted=reposted);
                        }
                        if(c.mounted) {
                          ScaffoldMessenger.of(c).showSnackBar(SnackBar(content:Text('RT kaydedilemedi: $e')));
                        }
                      }
                    },
                  ),
                  IconButton(tooltip:'Paylaş',icon:const Icon(Icons.ios_share_rounded),onPressed:()=>_share(item)),
                  const Spacer(),
                  IconButton(
                    icon: Icon(
                      bookmarked ? Icons.bookmark : Icons.bookmark_border,
                    ),
                    onPressed: () async {
                      try {
                        await ref.read(socialRepositoryProvider).toggleBookmark(item.id, bookmarked);
                        ref.invalidate(bookmarksProvider);
                        ref.invalidate(myBookmarkedPostsProvider);
                        if (!bookmarked && c.mounted) {
                          final picked = await pickCollection(c, ref);
                          if (picked != null) {
                            await ref.read(v23SocialRepositoryProvider).addUniversalCollectionItem(
                              collectionId: picked['id'].toString(),
                              itemType: 'post',
                              sourceId: item.id,
                              metadata: {
                                'author': item.author,
                                'body': _cleanLegacyBody(item.body),
                                'media_url': item.imageUrl,
                              },
                            );
                            ref.invalidate(collectionsProvider);
                            if (c.mounted) {
                              ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('${picked['name']} koleksiyonuna eklendi.')));
                            }
                          }
                        }
                      } catch (e) {
                        if (c.mounted) {
                          ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('Kaydetme işlemi başarısız: $e')));
                        }
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> action(BuildContext c, WidgetRef ref, String v) async {
    if(v=='pin'){await ref.read(postsRepositoryProvider).setPinned(item.id,!item.isPinned);ref.invalidate(feedItemsProvider);ref.invalidate(myPostsProvider);if(c.mounted)ScaffoldMessenger.of(c).showSnackBar(SnackBar(content:Text(item.isPinned?'Sabitleme kaldırıldı.':'Gönderi profilinde en üste sabitlendi.')));return;}
    if(v=='collection'){await _chooseCollection(c,ref);return;}
    if (v == 'report') {
      final input=await showReportDialog(c,target:'Gönderi',reasons:const ['Spam veya yanıltıcı','Taciz / nefret','Uygunsuz içerik','Taklit / yanıltıcı kimlik','Diğer']);
      if(input!=null){final ok=await ref.read(postsRepositoryProvider).reportPost(item.id,input.reason,details:input.details);if(c.mounted)ScaffoldMessenger.of(c).showSnackBar(SnackBar(content:Text(ok?'Şikâyet dosyan oluşturuldu. Destek & Taleplerim bölümünden durumunu takip edebilirsin.':'Şikâyet şu anda gönderilemedi. Lütfen tekrar dene.')));}
      return;
    }
    if (v == 'mute') { await ref.read(v23SocialRepositoryProvider).setUserMuted(item.userId,true); ref.invalidate(feedItemsProvider); if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content: Text('Kullanıcı sessize alındı.'))); return; }
    if (v == 'hide') { await ref.read(postsRepositoryProvider).hidePost(item.id); ref.invalidate(feedItemsProvider); ref.invalidate(myPostsProvider); return; }
    if (v == 'delete') {
      final ok =
          await showDialog<bool>(
            context: c,
            builder: (_) => AlertDialog(
              title: const Text('Gönderiyi sil?'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('Vazgeç'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('Sil'),
                ),
              ],
            ),
          ) ??
          false;
      if (ok) {
        await ref.read(postsRepositoryProvider).deletePost(item.id);
        ref.invalidate(feedItemsProvider);
        ref.invalidate(myPostsProvider);
        ref.invalidate(profileStatsProvider);
      }
    } else if(v=='edit') {
      final textController=TextEditingController(text:_cleanLegacyBody(item.body));
      final locationController=TextEditingController(text:item.locationLabel);
      var sport=item.sport;
      var visibility=item.visibility;
      var allowComments=item.allowComments;
      final result=await showModalBottomSheet<Map<String,dynamic>>(
        context:c,
        isScrollControlled:true,
        showDragHandle:true,
        builder:(sheet)=>StatefulBuilder(builder:(sheet,setSheet)=>SafeArea(
          child:Padding(
            padding:EdgeInsets.fromLTRB(16,4,16,16+MediaQuery.viewInsetsOf(sheet).bottom),
            child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              const Text('Gönderiyi düzenle',style:TextStyle(fontSize:22,fontWeight:FontWeight.w900)),
              const SizedBox(height:4),
              const Text('Medya ayrı kalır; burada yalnız gönderi metni ve bilgileri düzenlenir.'),
              const SizedBox(height:14),
              TextField(controller:textController,autofocus:true,minLines:3,maxLines:7,maxLength:2000,decoration:const InputDecoration(labelText:'Gönderi metni')),
              const SizedBox(height:10),
              DropdownButtonFormField<SportCategory>(
                initialValue:sport,
                isExpanded:true,
                decoration:const InputDecoration(labelText:'Spor (isteğe bağlı)',prefixIcon:Icon(Icons.sports_rounded)),
                items:[const DropdownMenuItem(value:SportCategory.all,child:Text('Spor seçme')),for(final x in SportCategory.values.where((e)=>e!=SportCategory.all))DropdownMenuItem(value:x,child:Text(x.title,overflow:TextOverflow.ellipsis))],
                onChanged:(v)=>setSheet(()=>sport=v??SportCategory.all),
              ),
              const SizedBox(height:10),
              DropdownButtonFormField<String>(
                initialValue:visibility,
                decoration:const InputDecoration(labelText:'Görünürlük',prefixIcon:Icon(Icons.visibility_outlined)),
                items:const [DropdownMenuItem(value:'public',child:Text('Herkese açık')),DropdownMenuItem(value:'followers',child:Text('Takipçiler')),DropdownMenuItem(value:'close_friends',child:Text('Yakın arkadaşlar')),DropdownMenuItem(value:'only_me',child:Text('Sadece ben'))],
                onChanged:(v)=>setSheet(()=>visibility=v??'public'),
              ),
              const SizedBox(height:10),
              TextField(controller:locationController,maxLength:120,decoration:const InputDecoration(labelText:'Konum (isteğe bağlı)',prefixIcon:Icon(Icons.location_on_outlined))),
              SwitchListTile(contentPadding:EdgeInsets.zero,value:allowComments,onChanged:(v)=>setSheet(()=>allowComments=v),title:const Text('Yorumlara izin ver'),secondary:const Icon(Icons.mode_comment_outlined)),
              const SizedBox(height:8),
              FilledButton.icon(onPressed:()=>Navigator.pop(sheet,{'content':textController.text,'sport':sport,'visibility':visibility,'location':locationController.text,'allow_comments':allowComments}),icon:const Icon(Icons.check_rounded),label:const Text('Değişiklikleri kaydet')),
              TextButton(onPressed:()=>Navigator.pop(sheet),child:const Text('Vazgeç')),
            ])),
          ),
        )),
      );
      textController.dispose();locationController.dispose();
      if(result!=null&&(result['content']??'').toString().trim().isNotEmpty){
        try{
          await ref.read(postsRepositoryProvider).updatePost(item.id,(result['content']??'').toString(),sport:result['sport'] as SportCategory?,visibility:(result['visibility']??'public').toString(),locationLabel:(result['location']??'').toString(),allowComments:result['allow_comments']==true);
          ref.invalidate(feedItemsProvider);ref.invalidate(myPostsProvider);
          if(c.mounted) {
            ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('Gönderi güncellendi.')));
          }
        }catch(e){if(c.mounted)ScaffoldMessenger.of(c).showSnackBar(SnackBar(content:Text('Gönderi güncellenemedi: $e')));}
      }
    }
  }

  Future<void> _chooseCollection(BuildContext c,WidgetRef ref) async {
    try {
      final picked = await pickCollection(c, ref);
      if (picked == null) {
        return;
      }
      await ref.read(v23SocialRepositoryProvider).addUniversalCollectionItem(
        collectionId: picked['id'].toString(),
        itemType: 'post',
        sourceId: item.id,
        metadata: {
          'author': item.author,
          'body': _cleanLegacyBody(item.body),
          'media_url': item.imageUrl,
        },
      );
      ref.invalidate(collectionsProvider);
      if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('${picked['name']} koleksiyonuna eklendi.')));
    } catch (e) {
      if (c.mounted) {
        ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('Koleksiyona eklenemedi: $e')));
      }
    }
  }

  Future<void> _share(FeedItem item) async {final link='${Uri.base.origin}/#/post/${item.id}';await Share.share('${item.author}: ${_cleanLegacyBody(item.body)}\n$link');}

}

class _SharedNewsCard extends StatelessWidget{const _SharedNewsCard({required this.news});final NewsShareDraft news;@override Widget build(BuildContext context)=>Material(color:Theme.of(context).colorScheme.surfaceContainerHigh,borderRadius:BorderRadius.circular(20),clipBehavior:Clip.antiAlias,child:InkWell(onTap:()async{final u=Uri.tryParse(news.url);if(u!=null)await launchUrl(u,mode:LaunchMode.externalApplication);},child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[if(news.imageUrl.isNotEmpty)CachedNetworkImage(imageUrl:news.imageUrl,width:double.infinity,height:210,fit:BoxFit.cover,memCacheHeight:700,placeholder:(_,__)=>const SizedBox(height:210,child:Center(child:CircularProgressIndicator(strokeWidth:2))),errorWidget:(_,__,___)=>const SizedBox.shrink()),Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[Icon(Icons.newspaper_rounded,size:17,color:Theme.of(context).colorScheme.primary),const SizedBox(width:7),Expanded(child:Text('${news.source} • ${news.category}',style:TextStyle(color:Theme.of(context).colorScheme.primary,fontWeight:FontWeight.w800,fontSize:12))),const Icon(Icons.open_in_new_rounded,size:16)]),const SizedBox(height:7),Text(news.title,style:const TextStyle(fontSize:17,fontWeight:FontWeight.w900)),if(news.description.isNotEmpty)...[const SizedBox(height:5),Text(news.description,maxLines:3,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.bodySmall)]]))])));}


String _cleanLegacyBody(String raw){
  final v=raw.trim();
  if(!v.contains('|||')) {
    return v;
  }
  final parts=v.split('|||').map((e)=>e.trim()).where((e)=>e.isNotEmpty).toList();
  if(parts.isEmpty) {
    return v;
  }
  return parts.last;
}

bool _looksLikeVideo(String url){final u=url.toLowerCase().split('?').first;return u.endsWith('.mp4')||u.endsWith('.webm')||u.endsWith('.mov')||u.endsWith('.m4v')||u.endsWith('.m3u8');}
