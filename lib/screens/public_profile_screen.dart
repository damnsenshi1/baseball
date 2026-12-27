import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../features/moderation/report_dialog.dart';
import '../features/moderation/report_service.dart';
import 'package:go_router/go_router.dart';
import '../features/profile/data/profile_repository.dart';
import '../features/profile/data/game_repository.dart';
import '../features/profile/data/store_catalog.dart';
import '../features/social/data/social_repository.dart';
import '../features/feed/widgets/feed_item_card.dart';
import '../features/feed/models/feed_item.dart';
import '../features/feed/data/posts_repository.dart';
import '../features/stories/stories_providers.dart';
import '../features/stories/story_widgets.dart';
import '../core/media/post_media_view.dart';

class PublicProfileScreen extends ConsumerStatefulWidget {
  final String userId;
  const PublicProfileScreen({super.key, required this.userId});
  @override ConsumerState<PublicProfileScreen> createState()=>_PublicProfileState();
}
class _PublicProfileState extends ConsumerState<PublicProfileScreen> with SingleTickerProviderStateMixin {
  Map<String,dynamic>? p; ProfileStats? stats; String followState='none'; bool incomingRequest=false; bool loading=true,busy=false;
  List<Story> profileStories=const []; Set<String> viewedStoryIds=<String>{};
  late final TabController tabs;
  @override void initState(){super.initState();tabs=TabController(length:2,vsync:this);load();}
  @override void dispose(){tabs.dispose();super.dispose();}
  Future<void> load() async {
    final mine=Supabase.instance.client.auth.currentUser?.id==widget.userId;
    final social=ref.read(socialRepositoryProvider);
    final results=await Future.wait<dynamic>([
      ref.read(profileRepositoryProvider).getProfileById(widget.userId),
      social.getStats(widget.userId),
      if(!mine) social.followState(widget.userId),
      if(!mine) social.hasIncomingFollowRequest(widget.userId),
    ]);
    p=results[0] as Map<String,dynamic>?; stats=results[1] as ProfileStats;
    if(!mine){followState=results[2] as String; incomingRequest=results[3] as bool;}
    try{
      final x=p??const <String,dynamic>{};
      dynamic storyRows;
      try{
        storyRows=await Supabase.instance.client.from('stories').select('id,user_id,media_url,caption,visibility,match_external_id,location_label,music_label,media_type,audio_url,audio_title,created_at,expires_at').eq('user_id',widget.userId).gt('expires_at',DateTime.now().toUtc().toIso8601String()).order('created_at');
      }catch(_){storyRows=await Supabase.instance.client.from('stories').select('id,user_id,media_url,caption,created_at').eq('user_id',widget.userId).order('created_at');}
      profileStories=List<Map<String,dynamic>>.from(storyRows as List).map((r)=>Story(
        id:(r['id']??'').toString(),userId:widget.userId,
        authorName:(x['display_name']??x['username']??'BASEBALL kullanıcısı').toString(),
        authorAvatarUrl:(x['avatar_url']??'').toString(),avatarFrame:(x['avatar_frame']??'classic').toString(),
        createdAt:DateTime.tryParse((r['created_at']??'').toString())??DateTime.now(),
        imageUrl:(r['media_url']??'').toString(),text:(r['caption']??'').toString(),
        closeFriendsOnly:(r['visibility']??'')=='close_friends',matchTag:(r['match_external_id']??'').toString(),
        locationLabel:(r['location_label']??'').toString(),musicLabel:(r['music_label']??'').toString(),mediaType:(r['media_type']??'image').toString(),
        audioUrl:(r['audio_url']??'').toString(),audioTitle:(r['audio_title']??'').toString(),
      )).where((story)=>!story.expired).toList();
      viewedStoryIds=await ref.read(storiesRepositoryProvider).viewedStoryIds();
    }catch(_){profileStories=const [];viewedStoryIds=<String>{};}
    if(mounted)setState(()=>loading=false);
  }
  Future<void> resolveIncoming(bool accept) async {
    if(busy)return; setState(()=>busy=true);
    try{
      await ref.read(socialRepositoryProvider).resolveFollowRequestFrom(widget.userId,accept);
      incomingRequest=false;
      stats=await ref.read(socialRepositoryProvider).getStats(widget.userId);
      ref.invalidate(notificationsProvider);
      if(mounted){setState((){});ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(accept?'Takip isteği kabul edildi.':'Takip isteği reddedildi.')));}
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('İstek işlenemedi: $e')));}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> follow() async {if(busy)return;setState(()=>busy=true);final r=ref.read(socialRepositoryProvider);try{if(followState=='following'){await r.toggleFollow(widget.userId,true);followState='none';}else if(followState=='requested'){await r.cancelFollowRequest(widget.userId);followState='none';}else{followState=await r.requestFollow(widget.userId);}stats=await r.getStats(widget.userId);if(mounted)setState((){});}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Takip işlemi tamamlanamadı: $e')));}finally{if(mounted)setState(()=>busy=false);}}
  Future<void> profileAction(String action) async {
    if(action=='report'){
      final input=await showReportDialog(context,target:'Profil',reasons:const ['Spam / sahte hesap','Taciz / hakaret','Uygunsuz içerik','Taklit / kimliğe bürünme','Diğer']);
      if(input!=null){final id=await ReportService().submit(targetType:'user',targetId:widget.userId,reason:input.reason,details:input.details,snapshot:p);if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(id!=null?'Şikâyetin alındı. Durumunu Destek & Taleplerim ekranından takip edebilirsin.':'Şikâyet şu anda gönderilemedi. Lütfen tekrar dene.')));}
    }else if(action=='block'){await ref.read(socialRepositoryProvider).blockUser(widget.userId);if(mounted)Navigator.maybePop(context);}
  }

  @override Widget build(BuildContext c){
    if(loading)return const Scaffold(body:Center(child:CircularProgressIndicator()));
    final x=p??{};final badge=storeItemById((x['team_badge']??'').toString());final mine=Supabase.instance.client.auth.currentUser?.id==widget.userId;final privateAccount=x['is_private']==true;final canSee=mine||!privateAccount||followState=='following';
    return Scaffold(appBar:AppBar(title:Text((x['display_name']??x['username']??'Profil').toString()),actions:[if(!mine)PopupMenuButton<String>(onSelected:profileAction,itemBuilder:(_)=>const [PopupMenuItem(value:'report',child:Text('Profili şikayet et')),PopupMenuItem(value:'block',child:Text('Engelle'))])]),body:NestedScrollView(headerSliverBuilder:(c,_)=><Widget>[
      SliverToBoxAdapter(child:Column(children:[
        Stack(clipBehavior:Clip.none,children:[Container(height:150,width:double.infinity,clipBehavior:Clip.antiAlias,decoration:BoxDecoration(gradient:LinearGradient(colors:switch((x['profile_theme']??'Mor Gece').toString()){'Ateş'=>[const Color(0xff7f1d1d),const Color(0xfff97316)],'fire_frame'=>[const Color(0xff7f1d1d),const Color(0xfff97316)],'Stadyum'=>[const Color(0xff064e3b),const Color(0xff22c55e)],'stadium_lights'=>[const Color(0xff064e3b),const Color(0xff22c55e)],'fb_theme'=>[const Color(0xff071a52),const Color(0xffffd500)],'gs_theme'=>[const Color(0xffa90432),const Color(0xffffb511)],'bjk_theme'=>[Colors.black,const Color(0xff777777)],'pulse_bg'=>[const Color(0xff172554),const Color(0xff8b5cf6)],_=>[const Color(0xff312e81),const Color(0xff2563eb)]})),child:(x['cover_url']??'').toString().isEmpty?null:Image.network(x['cover_url'],fit:BoxFit.cover,alignment:Alignment.center,filterQuality:FilterQuality.high)),Positioned(
          left:22,
          bottom:-44,
          child:GestureDetector(
            onTap:()async{final avatar=(x['avatar_url']??'').toString();if(avatar.isNotEmpty){await showPostMediaViewer(c,url:avatar,mediaType:'image');}else if(profileStories.isNotEmpty){await Navigator.push(c,MaterialPageRoute(builder:(_)=>StoryViewerScreen(stories:profileStories)));viewedStoryIds=await ref.read(storiesRepositoryProvider).viewedStoryIds();if(mounted)setState((){});}},
            onLongPress:profileStories.isEmpty?null:()async{await Navigator.push(c,MaterialPageRoute(builder:(_)=>StoryViewerScreen(stories:profileStories)));viewedStoryIds=await ref.read(storiesRepositoryProvider).viewedStoryIds();if(mounted)setState((){});},
            child:Container(
            padding:EdgeInsets.all(profileStories.isNotEmpty?4:(GameRepository.normalizeFrame((x['avatar_frame']??'classic').toString())=='classic'?3:5)),
            decoration:BoxDecoration(
              shape:BoxShape.circle,
              gradient:LinearGradient(colors:profileStories.isEmpty?_publicFrameColors((x['avatar_frame']??'classic').toString()):(profileStories.every((story)=>viewedStoryIds.contains(story.id))?[Colors.grey.shade600,Colors.grey.shade800]:[Theme.of(c).colorScheme.primary,Theme.of(c).colorScheme.tertiary])),
              boxShadow:const [BoxShadow(blurRadius:14,color:Colors.black38)],
            ),
            child:Container(
              padding:EdgeInsets.all(profileStories.isNotEmpty?2:0),
              decoration:BoxDecoration(shape:BoxShape.circle,gradient:profileStories.isNotEmpty?LinearGradient(colors:_publicFrameColors((x['avatar_frame']??'classic').toString())):null),
              child:CircleAvatar(
              radius:43,
              backgroundColor:Theme.of(c).scaffoldBackgroundColor,
              backgroundImage:(x['avatar_url']??'').toString().isEmpty?null:NetworkImage(x['avatar_url']),
              child:(x['avatar_url']??'').toString().isEmpty?Text(((x['display_name']??x['username']??'?').toString().isEmpty?'?':(x['display_name']??x['username']??'?').toString()[0]).toUpperCase(),style:const TextStyle(fontWeight:FontWeight.w900,fontSize:26)):null,
            ),
            ),
          ),
          ),
        )]),
        Padding(padding:const EdgeInsets.fromLTRB(22,58,22,12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text((x['display_name']??'BASEBALL kullanıcısı').toString(),style:const TextStyle(fontSize:25,fontWeight:FontWeight.w900)),Row(children:[Text('@${x['username']??''}',style:TextStyle(color:Theme.of(c).colorScheme.onSurfaceVariant)),if(badge!=null)...[const SizedBox(width:8),Container(padding:const EdgeInsets.symmetric(horizontal:8,vertical:3),decoration:BoxDecoration(gradient:LinearGradient(colors:badge.colors),borderRadius:BorderRadius.circular(999)),child:Text(badge.label,style:const TextStyle(color:Colors.white,fontSize:11,fontWeight:FontWeight.w900)))]] )])),if(mine)OutlinedButton.icon(onPressed:()=>c.push('/profile-edit'),icon:const Icon(Icons.edit_outlined),label:const Text('Düzenle'))]),if((x['bio']??'').toString().isNotEmpty)...[const SizedBox(height:10),Text(x['bio'])],
        if(profileStories.isNotEmpty)...[const SizedBox(height:12),OutlinedButton.icon(onPressed:()async{await Navigator.push(c,MaterialPageRoute(builder:(_)=>StoryViewerScreen(stories:profileStories)));viewedStoryIds=await ref.read(storiesRepositoryProvider).viewedStoryIds();if(mounted)setState((){});},icon:const Icon(Icons.auto_stories_rounded),label:const Text('Hikâyeyi izle'))],
        const SizedBox(height:16),Row(children:[_Stat('${stats?.posts??0}','Gönderi',null),const SizedBox(width:24),_Stat('${stats?.followers??0}','Takipçi',()=>c.push('/connections/${widget.userId}/followers')),const SizedBox(width:24),_Stat('${stats?.following??0}','Takip',()=>c.push('/connections/${widget.userId}/following'))]),if(!mine)...[const SizedBox(height:16),if(incomingRequest)...[Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:Theme.of(c).colorScheme.primaryContainer.withValues(alpha:.22),borderRadius:BorderRadius.circular(16)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('Sana takip isteği gönderdi',style:TextStyle(fontWeight:FontWeight.w800)),const SizedBox(height:10),Row(children:[Expanded(child:OutlinedButton(onPressed:busy?null:()=>resolveIncoming(false),child:const Text('Reddet'))),const SizedBox(width:8),Expanded(child:FilledButton(onPressed:busy?null:()=>resolveIncoming(true),child:const Text('Kabul Et')))])])),const SizedBox(height:10)],Row(children:[Expanded(child:FilledButton.icon(onPressed:busy?null:follow,icon:Icon(followState=='following'?Icons.person_remove_outlined:followState=='requested'?Icons.schedule:Icons.person_add_alt_1),label:Text(followState=='following'?'Takibi bırak':followState=='requested'?'İstek gönderildi':'Takip et'))),const SizedBox(width:10),Expanded(child:OutlinedButton.icon(onPressed:()=>c.push('/messages/${widget.userId}'),icon:const Icon(Icons.chat_bubble_outline),label:const Text('Mesaj')))])]])),
        if(canSee) TabBar(controller:tabs,tabs:const [Tab(text:'Gönderiler'),Tab(text:'Yeniden paylaşımlar')]) else const Divider(height:1),
      ]))
    ],body:!canSee?const Center(child:Column(mainAxisSize:MainAxisSize.min,children:[Icon(Icons.lock_outline,size:48),SizedBox(height:10),Text('Bu hesap gizli',style:TextStyle(fontWeight:FontWeight.w900,fontSize:19)),SizedBox(height:5),Text('İçerikleri görmek için takip isteğinin kabul edilmesi gerekir.')])):TabBarView(controller:tabs,children:[_ProfileFeed(provider:userPostsProvider(widget.userId)),_ProfileFeed(provider:userRepostsProvider(widget.userId))])));
  }
}

List<Color> _publicFrameColors(String raw) => switch (GameRepository.normalizeFrame(raw)) {
  'streak_frame' => [Colors.cyanAccent, Colors.purpleAccent],
  'champ_frame' => [Colors.amber, Colors.orange],
  'fire_frame' => [Colors.deepOrange, Colors.yellow],
  'fb_frame' => [const Color(0xff071a52), const Color(0xffffd500)],
  'gs_frame' => [const Color(0xffa90432), const Color(0xffffb511)],
  'bjk_frame' => [Colors.black, Colors.white70],
  'basket_frame' => [const Color(0xff1c1917), const Color(0xfff97316)],
  _ => [Colors.white70, Colors.white24],
};

class _ProfileFeed extends ConsumerWidget{final ProviderListenable<AsyncValue<List<FeedItem>>> provider;const _ProfileFeed({required this.provider});@override Widget build(BuildContext c,WidgetRef ref){final a=ref.watch(provider);return a.when(loading:()=>const Center(child:CircularProgressIndicator()),error:(e,_)=>Center(child:Text('İçerikler yüklenemedi: $e')),data:(items)=>items.isEmpty?const Center(child:Text('Henüz içerik yok.')):ListView.separated(padding:const EdgeInsets.all(12),itemCount:items.length,separatorBuilder:(_,__)=>const SizedBox(height:8),itemBuilder:(_,i)=>FeedItemCard(item:items[i])));}}
class _Stat extends StatelessWidget{final String value,label;final VoidCallback? onTap;const _Stat(this.value,this.label,this.onTap);@override Widget build(BuildContext c)=>InkWell(onTap:onTap,child:Row(children:[Text(value,style:const TextStyle(fontWeight:FontWeight.w900)),const SizedBox(width:5),Text(label,style:TextStyle(color:Theme.of(c).colorScheme.onSurfaceVariant))]));}
