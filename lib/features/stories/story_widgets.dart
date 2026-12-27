import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/qa/qa_diagnostics.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';
import 'package:audioplayers/audioplayers.dart';

import '../../core/location/location_picker.dart';
import '../../core/music/music_picker.dart';
import '../../core/music/music_service.dart';
import '../../core/social/mention_text_field.dart';
import '../../core/social/people_picker.dart';
import '../../core/social/story_action_policy.dart';
import '../../core/media/local_video_controller.dart';
import '../../core/media/xfile_upload.dart';
import '../../providers/user_provider.dart';
import '../v23/v23_social_repository.dart';
import '../social/data/messages_repository.dart';
import '../profile/data/game_repository.dart';
import 'stories_providers.dart';

class StoryBar extends ConsumerWidget {
  const StoryBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stories = ref.watch(storiesProvider);
    final viewed = ref.watch(viewedStoryIdsProvider).valueOrNull ?? <String>{};
    final me = Supabase.instance.client.auth.currentUser?.id;
    return SizedBox(
      height: 112,
      child: stories.when(
        loading: () => const Center(child: SizedBox(width:22,height:22,child:CircularProgressIndicator(strokeWidth:2))),
        error: (_, __) => const SizedBox.shrink(),
        data: (items) {
          final byUser = <String, List<Story>>{};
          for (final story in items) {
            byUser.putIfAbsent(story.userId, () => <Story>[]).add(story);
          }
          final mine = me == null ? <Story>[] : (byUser.remove(me) ?? <Story>[]);
          final groups = byUser.values.toList();
          Widget bubble(List<Story> group, {required bool own}) {
            group.sort((a,b)=>a.createdAt.compareTo(b.createdAt));
            final first=group.first;
            final seen=!own && group.every((story)=>viewed.contains(story.id));
            final ringColors=seen
                ? [Theme.of(context).colorScheme.outlineVariant,Theme.of(context).colorScheme.outline]
                : _storyFrameColors(first.avatarFrame,Theme.of(context).colorScheme);
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal:7,vertical:8),
              child: InkWell(
                borderRadius: BorderRadius.circular(42),
                onTap: () async {await Navigator.push(context, MaterialPageRoute(builder:(_)=>StoryViewerScreen(stories:group)));ref.invalidate(viewedStoryIdsProvider);},
                child: Column(children:[
                  Container(
                    padding:const EdgeInsets.all(3),
                    decoration:BoxDecoration(shape:BoxShape.circle,gradient:LinearGradient(colors:ringColors)),
                    child:CircleAvatar(
                      radius:29,
                      backgroundColor:Theme.of(context).colorScheme.surfaceContainerHigh,
                      backgroundImage:first.authorAvatarUrl.isEmpty?null:NetworkImage(first.authorAvatarUrl),
                      child:first.authorAvatarUrl.isEmpty?Text(first.authorName.isEmpty?'?':first.authorName[0].toUpperCase(),style:const TextStyle(fontWeight:FontWeight.w900,fontSize:18)):null,
                    ),
                  ),
                  const SizedBox(height:5),
                  SizedBox(width:70,child:Text(own?'Hikayen':first.authorName,maxLines:1,overflow:TextOverflow.ellipsis,textAlign:TextAlign.center,style:Theme.of(context).textTheme.labelSmall)),
                ]),
              ),
            );
          }
          return ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal:10),
            children:[
              if(mine.isEmpty) _AddStoryButton(onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const StoryComposerScreen()))) else Stack(children:[bubble(mine,own:true),Positioned(right:5,bottom:28,child:InkWell(onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const StoryComposerScreen())),child:CircleAvatar(radius:10,backgroundColor:Theme.of(context).colorScheme.primary,child:const Icon(Icons.add_rounded,size:15,color:Colors.white))))]),
              ...groups.map((g)=>bubble(g,own:false)),
            ],
          );
        },
      ),
    );
  }
}


List<Color> _storyFrameColors(String raw, ColorScheme scheme) => switch (GameRepository.normalizeFrame(raw)) {
  'streak_frame' => [Colors.cyanAccent, Colors.purpleAccent],
  'champ_frame' => [Colors.amber, Colors.orange],
  'fire_frame' => [Colors.deepOrange, Colors.yellow],
  _ => [scheme.primary, scheme.tertiary],
};

class _AddStoryButton extends StatelessWidget {
  const _AddStoryButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(42),
        onTap: onTap,
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                CircleAvatar(
                  radius: 32,
                  backgroundColor:
                      Theme.of(context).colorScheme.surfaceContainerHigh,
                  child: const Icon(Icons.person_outline_rounded, size: 31),
                ),
                Positioned(
                  right: -1,
                  bottom: -1,
                  child: CircleAvatar(
                    radius: 11,
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    child: const Icon(Icons.add_rounded,
                        size: 16, color: Colors.white),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text('Hikayen', style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
      ),
    );
  }
}

class StoryComposerScreen extends ConsumerStatefulWidget {
  const StoryComposerScreen({super.key});
  @override
  ConsumerState<StoryComposerScreen> createState() => _StoryComposerState();
}

enum _OverlayKind { text, mention, location, music, hashtag, link, poll, question, match }

class _EditorOverlay {
  _EditorOverlay({required this.kind, required this.text})
      : x = .5, y = .5, scale = 1, rotation = 0;
  final _OverlayKind kind;
  String text;
  double x, y, scale, rotation;
}

class _StoryDraft {
  _StoryDraft({this.file, this.bytes, this.mediaType='text', this.backgroundIndex=0});
  final XFile? file;
  final Uint8List? bytes;
  final String mediaType;
  int backgroundIndex;
  final List<_EditorOverlay> overlays=[];
  String locationLabel='';
  MusicTrack? music;
  double mediaScale=1, mediaX=0, mediaY=0;
}


class _StoryComposerState extends ConsumerState<StoryComposerScreen> {
  final List<_StoryDraft> _drafts=[];
  int _selected=0;
  bool _closeFriends=false;
  bool _publishing=false;

  _StoryDraft? get _draft => _drafts.isEmpty ? null : _drafts[_selected];

  void _textStory() {
    final d=_StoryDraft(mediaType:'text',backgroundIndex:DateTime.now().millisecond%5);
    setState((){_drafts.add(d);_selected=_drafts.length-1;});
    WidgetsBinding.instance.addPostFrameCallback((_)=>_add(_OverlayKind.text));
  }

  Future<void> _pickMany() async {
    final files=await ImagePicker().pickMultiImage(imageQuality:92,maxWidth:2200);
    if(files.isEmpty) {
      return;
    }
    final added=< _StoryDraft>[];
    for(final f in files){added.add(_StoryDraft(file:f,bytes:await f.readAsBytes(),mediaType:'image'));}
    if(!mounted) {
      return;
    }
    setState((){_drafts.addAll(added);_selected=_drafts.length-added.length;});
  }

  Future<void> _camera() async {
    final mode=await showModalBottomSheet<String>(
      context:context,
      showDragHandle:true,
      builder:(sheet)=>SafeArea(child:Column(mainAxisSize:MainAxisSize.min,children:[
        const ListTile(title:Text('Kamera',style:TextStyle(fontSize:20,fontWeight:FontWeight.w900)),subtitle:Text('Hikâyene fotoğraf veya kısa video çek.')),
        ListTile(leading:const Icon(Icons.photo_camera_outlined),title:const Text('Fotoğraf çek'),onTap:()=>Navigator.pop(sheet,'photo')),
        ListTile(leading:const Icon(Icons.videocam_outlined),title:const Text('Video çek'),subtitle:const Text('En fazla 60 saniye'),onTap:()=>Navigator.pop(sheet,'video')),
        const SizedBox(height:8),
      ])),
    );
    if(mode==null) {
      return;
    }
    if(mode=='video'){
      final f=await ImagePicker().pickVideo(source:ImageSource.camera,maxDuration:const Duration(seconds:60));
      if(f==null) {
        return;
      }
      final size=await f.length();
      final limit=kIsWeb?40*1024*1024:80*1024*1024;
      if(size>limit){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Story videosu ${kIsWeb?'Chrome’da 40 MB':'Android’de 80 MB'} sınırını aşıyor.')));return;}
      if(mounted)setState((){_drafts.add(_StoryDraft(file:f,mediaType:'video'));_selected=_drafts.length-1;});
      return;
    }
    final f=await ImagePicker().pickImage(source:ImageSource.camera,imageQuality:92,maxWidth:2200);
    if(f==null) {
      return;
    }
    final d=_StoryDraft(file:f,bytes:await f.readAsBytes(),mediaType:'image');
    if(mounted)setState((){_drafts.add(d);_selected=_drafts.length-1;});
  }

  Future<void> _video() async {
    final f=await ImagePicker().pickVideo(source:ImageSource.gallery,maxDuration:const Duration(seconds:60));
    if(f==null) {
      return;
    }
    final size=await f.length();
    final limit=kIsWeb?40*1024*1024:80*1024*1024;
    if(size>limit){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Story videosu ${kIsWeb?'Chrome’da 40 MB':'Android’de 80 MB'} sınırını aşıyor.')));return;}
    final d=_StoryDraft(file:f,mediaType:'video');
    if(mounted)setState((){_drafts.add(d);_selected=_drafts.length-1;});
  }

  Future<String?> _ask(String title,{String hint=''}) async {
    // Dialog kapanış animasyonu devam ederken dışarıda oluşturulmuş bir
    // TextEditingController'ı dispose etmek web/mobile'da kırmızı ekran
    // üretebiliyordu. Bu alan controller'sız ve dialog-local state kullanır.
    var draft='';
    return showDialog<String>(
      context:context,
      builder:(ctx)=>AlertDialog(
        title:Text(title),
        content:TextFormField(
          autofocus:true,
          maxLines:5,
          maxLength:180,
          initialValue:'',
          onChanged:(v)=>draft=v,
          decoration:InputDecoration(hintText:hint),
        ),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Vazgeç')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,draft.trim()),child:const Text('Ekle')),
        ],
      ),
    );
  }

  Future<void> _pickMention() async {
    if (_draft == null) {
      return;
    }
    final picked = await showMentionPicker(context);
    if (picked == null || !mounted) {
      return;
    }
    final username = (picked['username'] ?? '').toString().trim();
    if (username.isEmpty) {
      return;
    }
    setState(() => _draft!.overlays.add(_EditorOverlay(kind: _OverlayKind.mention, text: '@$username')));
  }

  Future<void> _add(_OverlayKind kind) async {
    if(_draft==null){_textStory();return;}
    if(kind==_OverlayKind.mention){await _pickMention();return;}
    if(kind==_OverlayKind.location){final p=await showLocationPicker(context,initialQuery:_draft!.locationLabel);if(p!=null&&mounted){setState((){_draft!.locationLabel=p.label;_draft!.overlays.removeWhere((e)=>e.kind==_OverlayKind.location);_draft!.overlays.add(_EditorOverlay(kind:kind,text:p.label));});}return;}
    if(kind==_OverlayKind.music){final m=await showMusicPicker(context);if(m!=null&&mounted){setState((){_draft!.music=m;_draft!.overlays.removeWhere((e)=>e.kind==_OverlayKind.music);_draft!.overlays.add(_EditorOverlay(kind:kind,text:m.title));});}return;}
    final meta={
      _OverlayKind.text:('Metin ekle','Bir şeyler yaz…'),_OverlayKind.mention:('Bahset','@kullanici'),
      _OverlayKind.location:('Konum','Denizli'),_OverlayKind.music:('Müzik','Şarkı / sanatçı'),
      _OverlayKind.hashtag:('Hashtag','#BASEBALL'),_OverlayKind.link:('Bağlantı','https://…'),
      _OverlayKind.poll:('Anket','Soru • Seçenek 1 • Seçenek 2'),_OverlayKind.question:('Soru','Bana soru sor…'),
      _OverlayKind.match:('Maç / canlı skor','Takım veya karşılaşma adını yaz…'),
    }[kind]!;
    final value=await _ask(meta.$1,hint:meta.$2); if(value==null||value.isEmpty)return;
    setState(()=>_draft!.overlays.add(_EditorOverlay(kind:kind,text:value)));
  }

  String _caption(_StoryDraft d){
    final visible=d.overlays.where((e)=>const [_OverlayKind.text,_OverlayKind.mention,_OverlayKind.hashtag,_OverlayKind.link,_OverlayKind.poll,_OverlayKind.question].contains(e.kind)).map((e)=>e.text.trim()).where((e)=>e.isNotEmpty).toList();
    return visible.join('\n');
  }
  String _first(_StoryDraft d,_OverlayKind k){for(final e in d.overlays){if(e.kind==k)return e.text;}return '';}

  Future<void> _requestExit() async {
    if(_publishing) {
      return;
    }
    if(_drafts.isEmpty){if(mounted)Navigator.pop(context);return;}
    final action=await showModalBottomSheet<String>(
      context:context,showDragHandle:true,
      builder:(sheet)=>SafeArea(child:Padding(padding:const EdgeInsets.fromLTRB(16,4,16,18),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const Text('Hikâyeden çık?',style:TextStyle(fontSize:21,fontWeight:FontWeight.w900)),
        const SizedBox(height:6),const Text('Değişikliklerini taslağa kaydedebilir veya silebilirsin.'),const SizedBox(height:16),
        FilledButton.icon(onPressed:()=>Navigator.pop(sheet,'draft'),icon:const Icon(Icons.save_outlined),label:const Text('Taslağa kaydet')),
        const SizedBox(height:8),OutlinedButton.icon(onPressed:()=>Navigator.pop(sheet,'discard'),icon:const Icon(Icons.delete_outline),label:const Text('Sil ve çık')),
        TextButton(onPressed:()=>Navigator.pop(sheet,'continue'),child:const Text('Düzenlemeye devam et')),
      ])))
    );
    if(!mounted||action==null||action=='continue') {
      return;
    }
    if(action=='draft'){
      try{
        final items=<Map<String,dynamic>>[];
        for(final d in _drafts){
          var mediaUrl='';
          if(d.file!=null){
            final ext=d.file!.name.contains('.')?d.file!.name.split('.').last:(d.mediaType=='video'?'mp4':'jpg');
            if(d.mediaType=='video'){
              final size=await d.file!.length();
              // Web taslağında büyük videoyu RAM'e alıp ekranı kilitleme.
              if(!kIsWeb||size<=24*1024*1024){
                mediaUrl=await uploadXFileToStorage(
                  file:d.file!,bucket:'post-media',
                  folder:'${Supabase.instance.client.auth.currentUser?.id ?? ''}/story-drafts',
                  extension:ext,maxBytes:kIsWeb?24*1024*1024:80*1024*1024,
                ).timeout(const Duration(seconds:120));
              }
            }else if(d.bytes!=null){
              mediaUrl=await ref.read(v23SocialRepositoryProvider).uploadDraftMedia(d.bytes!,ext);
            }
          }
          items.add({
            'media_type':d.mediaType,
            'media_url':mediaUrl,
            'local_path':d.file?.path??'',
            'file_name':d.file?.name??'',
            'text':_caption(d),
            'location':d.locationLabel,
            'music_title':d.music?.title??'',
            'music_url':d.music?.audioUrl??'',
            'background':d.backgroundIndex,
            'media_scale':d.mediaScale,'media_x':d.mediaX,'media_y':d.mediaY,
            'overlays':[for(final o in d.overlays){'kind':o.kind.name,'text':o.text,'x':o.x,'y':o.y,'scale':o.scale,'rotation':o.rotation}],
          });
        }
        await ref.read(v23SocialRepositoryProvider).saveDraft(kind:'story',payload:{'close_friends':_closeFriends,'items':items});
        ref.invalidate(draftsProvider);
      }catch(e){
        if(mounted){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Taslak kaydedilemedi: $e')));return;}
      }
    }
    if(mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _publish() async {
    if(_drafts.isEmpty) {
      return;
    }
    setState(()=>_publishing=true);
    try{
      final p=ref.read(userProfileProvider); final author=p.displayName.isEmpty?p.username:p.displayName;
      for(final d in _drafts){
        var uploadedUrl='';
        final ext=(d.file?.name.contains('.')??false)?d.file!.name.split('.').last:(d.mediaType=='video'?'mp4':'jpg');
        if(d.mediaType=='video'&&d.file!=null){
          uploadedUrl=await uploadXFileToStorage(
            file:d.file!,
            bucket:'post-media',
            folder:'${Supabase.instance.client.auth.currentUser?.id ?? ''}/stories',
            extension:ext,
            maxBytes:kIsWeb?40*1024*1024:80*1024*1024,
          ).timeout(const Duration(seconds:120));
        }
        await ref.read(storiesRepositoryProvider).create(
          authorName:author,
          text:_caption(d),
          imageUrl:uploadedUrl,
          imageBytes:uploadedUrl.isEmpty?d.bytes:null,
          imageExtension:ext,
          closeFriendsOnly:_closeFriends,
          locationLabel:d.locationLabel.isNotEmpty?d.locationLabel:_first(d,_OverlayKind.location),
          musicLabel:d.music?.title??_first(d,_OverlayKind.music),
          matchTag:_first(d,_OverlayKind.match),
          mediaType:d.mediaType,
          audioUrl:d.music?.audioUrl??'',
          audioTitle:d.music?.title??'',
          editorOverlays:[for(final o in d.overlays){'kind':o.kind.name,'text':o.text,'x':o.x,'y':o.y,'scale':o.scale,'rotation':o.rotation}],
          mediaScale:d.mediaScale,mediaX:d.mediaX,mediaY:d.mediaY,
        );
      }
      ref.invalidate(storiesProvider); if(mounted)Navigator.pop(context);
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Hikayeler paylaşılamadı: $e')));}finally{if(mounted)setState(()=>_publishing=false);}
  }

  @override
  Widget build(BuildContext context) {
    final d = _draft;
    final desktop = MediaQuery.sizeOf(context).width >= 760;
    final shareLabel = _publishing
        ? 'Paylaşılıyor'
        : '${_drafts.length > 1 ? '${_drafts.length} hikaye • ' : ''}Paylaş';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _requestExit();
        }
      },
      child:Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: _requestExit,
                          icon: const Icon(Icons.close, color: Colors.white),
                        ),
                        const Expanded(
                          child: Text(
                            'Hikaye oluştur',
                            style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900),
                          ),
                        ),
                        Tooltip(
                          message:_closeFriends?'Yakın arkadaşlara paylaşılacak':'Herkese/followers görünür',
                          child:IconButton(
                            onPressed:_publishing?null:()=>setState(()=>_closeFriends=!_closeFriends),
                            style:IconButton.styleFrom(backgroundColor:_closeFriends?const Color(0xff1f8f55):Colors.white10),
                            icon:Icon(_closeFriends?Icons.star_rounded:Icons.star_border_rounded,color:_closeFriends?Colors.white:Colors.white70),
                          ),
                        ),
                        const SizedBox(width:6),
                        FilledButton.icon(
                          onPressed: _publishing || _drafts.isEmpty ? null : _publish,
                          icon: _publishing
                              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.send_rounded, size: 17),
                          label: Text(shareLabel),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: desktop ? 520 : 430),
                        child: AspectRatio(
                          aspectRatio: 9 / 16,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(desktop ? 28 : 0),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (d != null)
                                  d.mediaType=='video' && d.file!=null ? _LocalStoryVideo(file:d.file!) : d.mediaType=='image' && d.bytes!=null ? _EditableStoryImage(draft:d,onChanged:()=>setState((){})) : _TextStoryBackground(index:d.backgroundIndex,onCycle:()=>setState(()=>d.backgroundIndex=(d.backgroundIndex+1)%5))
                                else
                                  Container(
                                    decoration: const BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: [Color(0xff173b73), Colors.black],
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                      ),
                                    ),
                                    child: Center(
                                      child: Padding(
                                        padding: const EdgeInsets.all(22),
                                        child: Column(mainAxisSize:MainAxisSize.min,children:[
                                          const Icon(Icons.auto_awesome_rounded,color:Colors.white,size:48),
                                          const SizedBox(height:14),
                                          const Text('Hikâyeni nasıl başlatmak istersin?',textAlign:TextAlign.center,style:TextStyle(color:Colors.white,fontSize:20,fontWeight:FontWeight.w900)),
                                          const SizedBox(height:18),
                                          Wrap(alignment:WrapAlignment.center,spacing:10,runSpacing:10,children:[
                                            FilledButton.tonalIcon(onPressed:_textStory,icon:const Icon(Icons.text_fields_rounded),label:const Text('Metin')),
                                            FilledButton.tonalIcon(onPressed:_pickMany,icon:const Icon(Icons.photo_library_outlined),label:const Text('Fotoğraf')),
                                            FilledButton.tonalIcon(onPressed:_video,icon:const Icon(Icons.video_library_outlined),label:const Text('Video')),
                                            FilledButton.tonalIcon(onPressed:_camera,icon:const Icon(Icons.camera_alt_outlined),label:const Text('Kamera')),
                                          ]),
                                          const SizedBox(height:12),
                                          const Text('Görsel zorunlu değil. Metin, mention, konum, müzik ve sticker ekleyebilirsin.',textAlign:TextAlign.center,style:TextStyle(color:Colors.white60,fontSize:12)),
                                        ]),
                                      ),
                                    ),
                                  ),
                                if (d != null)
                                  ...d.overlays.map(
                                    (o) => _EditableOverlay(
                                      key: ObjectKey(o),
                                      overlay: o,
                                      onDelete: () => setState(() => d.overlays.remove(o)),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (!desktop && d != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
                      child: _StoryToolbar(horizontal:true,onAction:_add,onGallery:_pickMany,onCamera:_camera,onVideo:_video),
                    ),
                  if (_drafts.isNotEmpty)
                    SizedBox(
                      height: 82,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                        itemCount: _drafts.length + 1,
                        itemBuilder: (ctx, i) {
                          if (i == _drafts.length) {
                            return Padding(
                              padding: const EdgeInsets.all(5),
                              child: InkWell(
                                onTap: _pickMany,
                                borderRadius: BorderRadius.circular(14),
                                child: Container(
                                  width: 54,
                                  decoration: BoxDecoration(
                                    border: Border.all(color: Colors.white24),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: const Icon(Icons.add, color: Colors.white),
                                ),
                              ),
                            );
                          }
                          final x = _drafts[i];
                          return Padding(
                            padding: const EdgeInsets.all(4),
                            child: GestureDetector(
                              onTap: () => setState(() => _selected = i),
                              onLongPress: () {
                                setState(() {
                                  _drafts.removeAt(i);
                                  if (_drafts.isNotEmpty) {
                                    _selected = _selected.clamp(0, _drafts.length - 1).toInt();
                                  }
                                });
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                width: 52,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: i == _selected ? Theme.of(context).colorScheme.primary : Colors.white24,
                                    width: i == _selected ? 3 : 1,
                                  ),
                                  image: x.mediaType=='image' && x.bytes!=null ? DecorationImage(image: MemoryImage(x.bytes!), fit: BoxFit.cover) : null,
                                ),
                                child:x.mediaType=='video'?const Icon(Icons.play_circle_fill,color:Colors.white):x.mediaType=='text'?const Icon(Icons.text_fields_rounded,color:Colors.white):null,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
            if (desktop && d != null)
              Positioned(
                top: 86,
                right: 26,
                child: _StoryToolbar(onAction: _add, onGallery: _pickMany, onCamera: _camera, onVideo:_video),
              ),
          ],
        ),
      ),
    ));
  }
}

class _StoryToolbar extends StatelessWidget {
  const _StoryToolbar({
    required this.onAction,
    required this.onGallery,
    required this.onCamera,
    required this.onVideo,
    this.horizontal=false,
  });

  final Future<void> Function(_OverlayKind) onAction;
  final VoidCallback onGallery, onCamera, onVideo;
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    Widget tool(IconData icon, String label, VoidCallback onTap) => Tooltip(
      message: label,
      child: IconButton(
        onPressed: onTap,
        icon: Icon(icon, color: Colors.white),
        visualDensity: VisualDensity.compact,
      ),
    );

    final tools=<Widget>[
      tool(Icons.text_fields_rounded, 'Metin', () => onAction(_OverlayKind.text)),
      tool(Icons.alternate_email_rounded, 'Bahset', () => onAction(_OverlayKind.mention)),
      tool(Icons.music_note_rounded, 'Müzik', () => onAction(_OverlayKind.music)),
      tool(Icons.location_on_outlined, 'Konum', () => onAction(_OverlayKind.location)),
      PopupMenuButton<_OverlayKind>(
        tooltip: 'Sticker ve araçlar',
        icon: const Icon(Icons.add_reaction_outlined, color: Colors.white),
        onSelected: onAction,
        itemBuilder: (_) => const [
          PopupMenuItem(value:_OverlayKind.hashtag,child:ListTile(leading:Icon(Icons.tag_rounded),title:Text('Hashtag'))),
          PopupMenuItem(value:_OverlayKind.link,child:ListTile(leading:Icon(Icons.link_rounded),title:Text('Bağlantı'))),
          PopupMenuItem(value:_OverlayKind.poll,child:ListTile(leading:Icon(Icons.poll_outlined),title:Text('Anket'))),
          PopupMenuItem(value:_OverlayKind.question,child:ListTile(leading:Icon(Icons.question_answer_outlined),title:Text('Soru'))),
          PopupMenuItem(value:_OverlayKind.match,child:ListTile(leading:Icon(Icons.sports_soccer_rounded),title:Text('Maç'))),
        ],
      ),
      tool(Icons.photo_library_outlined, 'Galeri', onGallery),
      tool(Icons.video_library_outlined, 'Video', onVideo),
      tool(Icons.camera_alt_outlined, 'Kamera', onCamera),
    ];
    return Material(
      color: Colors.transparent,
      child: Container(
        constraints: horizontal?const BoxConstraints(maxHeight:56):null,
        padding: horizontal?const EdgeInsets.symmetric(horizontal:4):const EdgeInsets.symmetric(vertical:5),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: .72),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white12),
        ),
        child: horizontal
          ? SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(mainAxisSize:MainAxisSize.min,children:tools))
          : Column(mainAxisSize:MainAxisSize.min,children:tools),
      ),
    );
  }
}

class _EditableOverlay extends StatefulWidget {
  const _EditableOverlay({super.key, required this.overlay, required this.onDelete});
  final _EditorOverlay overlay;
  final VoidCallback onDelete;
  @override State<_EditableOverlay> createState() => _EditableOverlayState();
}

class _EditableOverlayState extends State<_EditableOverlay> {
  bool selected=false, dragging=false, armedDelete=false;
  double _baseScale=1,_baseRotation=0;
  void _scale(double delta){setState(()=>widget.overlay.scale=(widget.overlay.scale+delta).clamp(.28,4.0));}
  @override Widget build(BuildContext context){
    final o=widget.overlay;
    return Positioned.fill(child:LayoutBuilder(builder:(ctx,c){
      void move(Offset d){setState((){
        // Instagram benzeri serbest alan: kullanıcı yazıyı kadrajın biraz dışına
        // taşıyabilir. Böylece istemediği metni görünür alandan çıkarabilir.
        o.x=(o.x+d.dx/c.maxWidth).clamp(-.18,1.18);
        o.y=(o.y+d.dy/c.maxHeight).clamp(-.12,1.12);
        armedDelete=dragging && o.y<.13;
      });}
      return Stack(children:[
        if(dragging)Positioned(
          left:0,right:0,top:10,
          child:IgnorePointer(child:Center(child:AnimatedContainer(
            duration:const Duration(milliseconds:120),
            padding:const EdgeInsets.symmetric(horizontal:18,vertical:10),
            decoration:BoxDecoration(color:(armedDelete?Colors.redAccent:Colors.black87),borderRadius:BorderRadius.circular(24),border:Border.all(color:Colors.white24)),
            child:Row(mainAxisSize:MainAxisSize.min,children:[
              Icon(armedDelete?Icons.delete_forever_rounded:Icons.delete_outline_rounded,color:Colors.white,size:20),
              const SizedBox(width:7),
              Text(armedDelete?'Bırakınca silinecek':'Silmek için buraya sürükle',style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w900)),
            ]),
          ))),
        ),
        Positioned.fill(child:Align(
          alignment:Alignment(o.x*2-1,o.y*2-1),
          child:Listener(
            onPointerSignal:(event){if(event is PointerScrollEvent)_scale(event.scrollDelta.dy>0?-.08:.08);},
            child:GestureDetector(
              behavior:HitTestBehavior.opaque,
              onTap:()=>setState(()=>selected=!selected),
              onLongPressStart:(_)=>setState((){selected=true;dragging=true;armedDelete=false;}),
              onLongPressMoveUpdate:(d){
                final box=ctx.findRenderObject();
                if(box is! RenderBox)return;
                final local=box.globalToLocal(d.globalPosition);
                setState((){
                  // globalPosition -> editör koordinatı: eski localPosition overlay
                  // çipinin kendi alanına göre geldiği için çöp hedefi hiç arm olmuyordu.
                  o.x=(local.dx/c.maxWidth).clamp(-.18,1.18);
                  o.y=(local.dy/c.maxHeight).clamp(-.12,1.12);
                  final inTop=local.dy>=0&&local.dy<=92;
                  final inCenter=local.dx>=c.maxWidth*.25&&local.dx<=c.maxWidth*.75;
                  armedDelete=inTop&&inCenter;
                });
              },
              onLongPressEnd:(_){final remove=armedDelete;setState((){dragging=false;armedDelete=false;});if(remove)widget.onDelete();},
              onScaleStart:(_){_baseScale=o.scale;_baseRotation=o.rotation;dragging=true;},
              onScaleUpdate:(d){move(d.focalPointDelta);if(d.pointerCount>1)setState((){o.scale=(_baseScale*d.scale).clamp(.28,4.0);o.rotation=_baseRotation+d.rotation;});},
              onScaleEnd:(_){setState((){dragging=false;armedDelete=false;});},
              child:Transform.rotate(angle:o.rotation,child:Transform.scale(scale:o.scale,child:Stack(clipBehavior:Clip.none,children:[
                _OverlayChip(o:o),
                if(selected)...[
                  Positioned(left:-17,bottom:-17,child:_EditDot(icon:Icons.remove,onTap:()=>_scale(-.12))),
                  Positioned(right:-17,bottom:-17,child:_EditDot(icon:Icons.add,onTap:()=>_scale(.12))),
                ]
              ])))
            )
          ),
        )),
      ]);
    }));
  }
}

class _EditableStoryImage extends StatefulWidget {
  const _EditableStoryImage({required this.draft,required this.onChanged});
  final _StoryDraft draft;
  final VoidCallback onChanged;
  @override State<_EditableStoryImage> createState()=>_EditableStoryImageState();
}
class _EditableStoryImageState extends State<_EditableStoryImage>{
  double baseScale=1,baseX=0,baseY=0;
  @override Widget build(BuildContext context){final d=widget.draft;return LayoutBuilder(builder:(context,c)=>GestureDetector(
    behavior:HitTestBehavior.opaque,
    onDoubleTap:(){setState((){d.mediaScale=1;d.mediaX=0;d.mediaY=0;});widget.onChanged();},
    onScaleStart:(_){baseScale=d.mediaScale;baseX=d.mediaX;baseY=d.mediaY;},
    onScaleUpdate:(g){setState((){d.mediaScale=(baseScale*g.scale).clamp(.35,4.0);d.mediaX=(baseX+g.focalPointDelta.dx/c.maxWidth).clamp(-.8,.8);d.mediaY=(baseY+g.focalPointDelta.dy/c.maxHeight).clamp(-.8,.8);});widget.onChanged();},
    child:Container(color:Colors.black,child:Transform.translate(
      offset:Offset(d.mediaX*c.maxWidth,d.mediaY*c.maxHeight),
      child:Transform.scale(scale:d.mediaScale,child:Image.memory(d.bytes!,fit:BoxFit.contain,width:c.maxWidth,height:c.maxHeight)),
    )),
  ));}
}
class _EditDot extends StatelessWidget {
  const _EditDot({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.primary,
      shape: const CircleBorder(),
      elevation: 4,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Icon(icon, size: 15, color: Colors.white),
        ),
      ),
    );
  }
}


class _OverlayChip extends StatelessWidget {
  const _OverlayChip({required this.o});
  final _EditorOverlay o;

  @override
  Widget build(BuildContext context) {
    final icon = switch (o.kind) {
      _OverlayKind.mention => Icons.alternate_email,
      _OverlayKind.location => Icons.location_on,
      _OverlayKind.music => Icons.music_note,
      _OverlayKind.hashtag => Icons.tag,
      _OverlayKind.link => Icons.link,
      _OverlayKind.poll => Icons.poll,
      _OverlayKind.question => Icons.question_answer,
      _OverlayKind.match => Icons.sports_soccer,
      _ => Icons.text_fields,
    };
    final isText = o.kind == _OverlayKind.text;
    return Container(
      constraints: const BoxConstraints(maxWidth: 220),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: isText ? Colors.black54 : Colors.white.withValues(alpha: .9),
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 10)],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 17, color: isText ? Colors.white : Colors.black87),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              o.text,
              style: TextStyle(
                color: isText ? Colors.white : Colors.black87,
                fontSize: isText ? 20 : 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}


class _StoryRichText extends StatelessWidget {
  const _StoryRichText({required this.text});
  final String text;

  Future<void> _openMention(BuildContext context, String username) async {
    try {
      final row = await Supabase.instance.client.from('profiles').select('id').ilike('username', username).limit(1).maybeSingle();
      final id = (row?['id'] ?? '').toString();
      if (id.isNotEmpty && context.mounted) {
        context.push('/user/$id');
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final parts = text.split(RegExp(r'(@[A-Za-z0-9_.]{1,32})'));
    return Text.rich(
      TextSpan(
        children: [
          for (final part in parts)
            if (RegExp(r'^@[A-Za-z0-9_.]{1,32}$').hasMatch(part))
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _openMention(context, part.substring(1)),
                  child: Text(part, style: const TextStyle(color: Colors.cyanAccent, fontSize: 28, fontWeight: FontWeight.w900, decoration: TextDecoration.underline, decorationColor: Colors.cyanAccent)),
                ),
              )
            else
              TextSpan(text: part),
        ],
      ),
      textAlign: TextAlign.center,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 28,
        fontWeight: FontWeight.w900,
        shadows: [Shadow(blurRadius: 12, color: Colors.black54)],
      ),
    );
  }
}

class _StorySticker extends StatelessWidget {
  const _StorySticker({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: .55),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white24),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 17),
            const SizedBox(width: 6),
            Flexible(child: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
          ],
        ),
      );
}

class _TextStoryBackground extends StatelessWidget{
  const _TextStoryBackground({required this.index,required this.onCycle});
  final int index; final VoidCallback onCycle;
  @override Widget build(BuildContext context){
    const palettes=<List<Color>>[
      [Color(0xff312e81),Color(0xff0f172a)],
      [Color(0xff7c2d12),Color(0xff111827)],
      [Color(0xff064e3b),Color(0xff0f172a)],
      [Color(0xff4c1d95),Color(0xff172554)],
      [Color(0xff881337),Color(0xff1f2937)],
    ];
    final p=palettes[index%palettes.length];
    return GestureDetector(onDoubleTap:onCycle,child:DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:p)),child:const Align(alignment:Alignment.bottomCenter,child:Padding(padding:EdgeInsets.only(bottom:18),child:Text('Arka planı değiştirmek için çift dokun',style:TextStyle(color:Colors.white38,fontSize:11))))));
  }
}

class _LocalStoryVideo extends StatefulWidget {
  const _LocalStoryVideo({required this.file});
  final XFile file;
  @override State<_LocalStoryVideo> createState()=>_LocalStoryVideoState();
}
class _LocalStoryVideoState extends State<_LocalStoryVideo> {
  VideoPlayerController? c;
  bool ready=false, muted=false, paused=false;
  @override void initState(){super.initState();_go();}
  Future<void> _go()async{
    try{
      final x=localVideoController(widget.file.path);c=x;
      await x.initialize();await x.setLooping(true);await x.setVolume(1);await x.play();
      if(mounted) {
        setState(()=>ready=true);
      }
    }catch(_){if(mounted)setState(()=>ready=false);}
  }
  void _togglePlay(){final x=c;if(x==null)return;setState(()=>paused=!paused);paused?x.pause():x.play();}
  void _toggleMute(){final x=c;if(x==null)return;setState(()=>muted=!muted);x.setVolume(muted?0:1);}
  @override void dispose(){c?.dispose();super.dispose();}
  @override Widget build(BuildContext context){
    if(!ready||c==null) {
      return const ColoredBox(color:Colors.black,child:Center(child:CircularProgressIndicator(color:Colors.white54)));
    }
    return Stack(fit:StackFit.expand,children:[
      GestureDetector(
        behavior:HitTestBehavior.opaque,
        onTap:_togglePlay,
        child:FittedBox(fit:BoxFit.cover,clipBehavior:Clip.hardEdge,child:SizedBox(width:c!.value.size.width,height:c!.value.size.height,child:VideoPlayer(c!))),
      ),
      Center(child:IgnorePointer(child:AnimatedOpacity(opacity:paused?1:0,duration:const Duration(milliseconds:140),child:Container(padding:const EdgeInsets.all(10),decoration:const BoxDecoration(color:Colors.black54,shape:BoxShape.circle),child:const Icon(Icons.play_arrow_rounded,color:Colors.white,size:38))))),
      Positioned(right:10,bottom:10,child:Material(color:Colors.black45,shape:const CircleBorder(),child:IconButton(visualDensity:VisualDensity.compact,onPressed:_toggleMute,tooltip:muted?'Sesi aç':'Sessize al',icon:Icon(muted?Icons.volume_off_rounded:Icons.volume_up_rounded,color:Colors.white)))),
      Positioned(left:10,right:56,bottom:15,child:ValueListenableBuilder<VideoPlayerValue>(valueListenable:c!,builder:(_,v,__){final total=v.duration.inMilliseconds;final value=total<=0?0.0:(v.position.inMilliseconds/total).clamp(0.0,1.0).toDouble();return LinearProgressIndicator(value:value,minHeight:3,backgroundColor:Colors.white24,color:Colors.white70);}))
    ]);
  }
}

class _StoryMedia extends StatefulWidget {
  const _StoryMedia({
    super.key,
    required this.url,
    required this.mediaType,
    required this.muted,
    required this.paused,
    this.onDuration,
  });

  final String url, mediaType;
  final bool muted, paused;
  final ValueChanged<Duration>? onDuration;

  @override
  State<_StoryMedia> createState() => _StoryMediaState();
}

class _StoryMediaState extends State<_StoryMedia> {
  VideoPlayerController? c;
  bool ready = false;
  bool failed = false;
  int _generation = 0;

  bool get video => widget.mediaType == 'video' || _storyVideoUrl(widget.url);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _StoryMedia old) {
    super.didUpdateWidget(old);
    final sourceChanged = old.url != widget.url || old.mediaType != widget.mediaType;
    if (sourceChanged) {
      _load();
      return;
    }
    final controller = c;
    if (controller == null || !ready) {
      return;
    }
    if (old.muted != widget.muted) {
      controller.setVolume(widget.muted ? 0 : 1);
    }
    if (old.paused != widget.paused) {
      widget.paused ? controller.pause() : controller.play();
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final previous = c;
    c = null;
    ready = false;
    failed = false;
    if (mounted) setState(() {});
    if (previous != null) {
      try { await previous.pause(); } catch (_) {}
      try { await previous.dispose(); } catch (_) {}
    }

    if (!video || widget.url.trim().isEmpty) {
      if (mounted && generation == _generation) setState(() {});
      return;
    }

    try {
      final controller = VideoPlayerController.networkUrl(Uri.parse(widget.url));
      c = controller;
      await controller.initialize().timeout(const Duration(seconds: 12));
      if (!mounted || generation != _generation) {
        await controller.dispose();
        return;
      }
      await controller.setLooping(false);
      await controller.setVolume(widget.muted ? 0 : 1);
      widget.onDuration?.call(controller.value.duration);
      if (!widget.paused) {
        await controller.play();
      }
      if (mounted && generation == _generation) {
        setState(() {
          ready = true;
          failed = false;
        });
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() {
          ready = false;
          failed = true;
        });
      }
    }
  }

  @override
  void dispose() {
    _generation++;
    c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!video) {
      if (widget.url.trim().isEmpty) {
        return const ColoredBox(color: Colors.black87);
      }
      return Image.network(
        widget.url,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const ColoredBox(
          color: Colors.black87,
          child: Center(child: Icon(Icons.broken_image_outlined, color: Colors.white54)),
        ),
      );
    }
    if (failed) {
      return const ColoredBox(
        color: Colors.black87,
        child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.broken_image_outlined, color: Colors.white54, size: 36),
          SizedBox(height: 8),
          Text('Video yüklenemedi', style: TextStyle(color: Colors.white60)),
        ])),
      );
    }
    if (!ready || c == null) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(child: CircularProgressIndicator(color: Colors.white54)),
      );
    }
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: c!.value.size.width,
        height: c!.value.size.height,
        child: VideoPlayer(c!),
      ),
    );
  }
}

bool _storyVideoUrl(String value){final u=value.toLowerCase().split('?').first;return u.endsWith('.mp4')||u.endsWith('.mov')||u.endsWith('.webm')||u.endsWith('.m3u8');}

class _PersistedStoryOverlay extends StatelessWidget{
  const _PersistedStoryOverlay({required this.data});final Map<String,dynamic> data;
  double _n(String k,double f){final v=data[k];return v is num?v.toDouble():double.tryParse((v??'').toString())??f;}
  @override Widget build(BuildContext context){final kind=(data['kind']??'text').toString();final text=(data['text']??'').toString();if(text.isEmpty)return const SizedBox.shrink();final o=_EditorOverlay(kind:_OverlayKind.values.firstWhere((e)=>e.name==kind,orElse:()=>_OverlayKind.text),text:text)..x=_n('x',.5)..y=_n('y',.5)..scale=_n('scale',1)..rotation=_n('rotation',0);return Positioned.fill(child:IgnorePointer(child:Align(alignment:Alignment(o.x*2-1,o.y*2-1),child:Transform.rotate(angle:o.rotation,child:Transform.scale(scale:o.scale,child:_OverlayChip(o:o))))));}
}

class StoryViewerScreen extends ConsumerStatefulWidget {
  const StoryViewerScreen({super.key, required this.stories});
  final List<Story> stories;

  @override
  ConsumerState<StoryViewerScreen> createState() => _StoryViewerState();
}

class _StoryViewerState extends ConsumerState<StoryViewerScreen>
    with SingleTickerProviderStateMixin {
  int _index = 0;
  late final AnimationController _progress;
  bool _paused = false;
  bool _muted = false;
  final AudioPlayer _audio=AudioPlayer();
  final TextEditingController _replyController = TextEditingController();
  bool _sendingReply = false;

  Future<void> _playStoryAudio(String value) async {
    final url=value.trim();
    if(url.isEmpty||_muted) {
      return;
    }
    try {
      final source=url.startsWith('asset://')?AssetSource(url.substring('asset://'.length)):UrlSource(url);
      await _audio.play(source);
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          _next();
        }
      });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _startCurrent();
      }
    });
  }

  void _startCurrent() {
    _progress
      ..stop()
      ..reset()
      ..duration = _durationFor(widget.stories[_index])
      ..forward();
    final story=widget.stories[_index];
    ref.read(storiesRepositoryProvider).markViewed(story.id,ownerId:story.userId).then((_) { if(mounted) ref.invalidate(viewedStoryIdsProvider); });
    _audio.stop();
    if(!_muted && story.audioUrl.isNotEmpty){_playStoryAudio(story.audioUrl);}
  }

  Duration _durationFor(Story story) {
    // Fotoğraf/yazı hikayeleri okunabilecek kadar ekranda kalır.
    final words = story.text.trim().isEmpty ? 0 : story.text.trim().split(RegExp(r'\s+')).length;
    final seconds = story.mediaType=='video' ? 30 : (story.imageUrl.isNotEmpty ? 18 + (words / 3).ceil() : 22 + (words / 2).ceil()).clamp(18, 40).toInt();
    return Duration(seconds: seconds);
  }

  void _onVideoDuration(Duration duration) {
    if (duration <= Duration.zero || !mounted) {
      return;
    }
    final clamped = duration > const Duration(minutes: 2) ? const Duration(minutes: 2) : duration;
    final value = _progress.value;
    _progress
      ..stop()
      ..duration = clamped
      ..value = value.clamp(0.0, .98).toDouble();
    if (!_paused) {
      _progress.forward();
    }
  }

  void _next() {
    if (_index < widget.stories.length - 1) {
      setState(() => _index++);
      _startCurrent();
    } else {
      Navigator.maybePop(context);
    }
  }

  void _previous() {
    if (_index > 0) {
      setState(() => _index--);
      _startCurrent();
    } else {
      _progress
        ..reset()
        ..forward();
    }
  }

  void _pause() {
    if (_paused) {
      return;
    }
    setState(() => _paused = true);
    _progress.stop();
    _audio.pause();
  }

  void _resume() {
    if (!_paused) {
      return;
    }
    setState(() => _paused = false);
    _progress.forward();
    if(!_muted && widget.stories[_index].audioUrl.isNotEmpty){_audio.resume();}
  }

  Future<void> _showViewers(Story story) async {
    _pause();
    final future=ref.read(storiesRepositoryProvider).viewers(story.id);
    await showModalBottomSheet<void>(
      context:context,
      isScrollControlled:true,
      showDragHandle:true,
      builder:(sheet)=>SafeArea(
        child:SizedBox(
          height:MediaQuery.sizeOf(sheet).height*.62,
          child:FutureBuilder<List<Map<String,dynamic>>>(
            future:future,
            builder:(context,snap){
              if(snap.connectionState==ConnectionState.waiting) {
                return const Center(child:CircularProgressIndicator());
              }
              final rows=snap.data??const <Map<String,dynamic>>[];
              if(rows.isEmpty) {
                return const Center(child:Text('Bu hikâyeyi henüz kimse görüntülemedi.'));
              }
              return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Padding(padding:const EdgeInsets.fromLTRB(18,4,18,8),child:Text('${rows.length} görüntüleme',style:const TextStyle(fontSize:20,fontWeight:FontWeight.w900))),
                Expanded(child:ListView.separated(itemCount:rows.length,separatorBuilder:(_,__)=>const Divider(height:1),itemBuilder:(_,i){
                  final p=rows[i],avatar=(p['avatar_url']??'').toString(),username=(p['username']??'').toString();
                  final viewed=DateTime.tryParse((p['viewed_at']??'').toString())?.toLocal();
                  return ListTile(
                    leading:CircleAvatar(backgroundImage:avatar.isEmpty?null:NetworkImage(avatar),child:avatar.isEmpty?const Icon(Icons.person_outline):null),
                    title:Text((p['display_name']??username).toString(),style:const TextStyle(fontWeight:FontWeight.w800)),
                    subtitle:Text('@$username${viewed==null?'':' • ${viewed.hour.toString().padLeft(2,'0')}:${viewed.minute.toString().padLeft(2,'0')}'}'),
                    onTap:()=>context.push('/user/${p['id']}'),
                  );
                }))
              ]);
            },
          ),
        ),
      ),
    );
    if(mounted) {
      _resume();
    }
  }

  Future<void> _addToHighlight(Story story) async {
    try {
      final repo = ref.read(v23SocialRepositoryProvider);
      var rows = await repo.highlights();
      if (rows.isEmpty) {
        await repo.createHighlight('Öne Çıkanlar');
        rows = await repo.highlights();
      }
      if (!mounted || rows.isEmpty) {
        return;
      }
      final picked = await showModalBottomSheet<Map<String, dynamic>>(
        context: context,
        showDragHandle: true,
        builder: (sheet) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 18),
            children: [
              const ListTile(title: Text('Öne çıkarılan seç', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900))),
              for (final x in rows)
                ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.auto_awesome_rounded)),
                  title: Text((x['title'] ?? 'Öne Çıkanlar').toString()),
                  onTap: () => Navigator.pop(sheet, x),
                ),
            ],
          ),
        ),
      );
      if (picked == null) {
        return;
      }
      await repo.addStoryToHighlight(picked['id'].toString(), story.id);
      ref.invalidate(highlightsProvider);
      QaDiagnostics.markEvent('own_story_highlight_added');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Hikâye öne çıkarılanlara eklendi.')));
      }
    } catch (e, st) {
      QaDiagnostics.record(e, stack: st, kind: 'story_highlight', context: 'Own Story Menu');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Öne çıkarılamadı: $e')));
      }
    }
  }

  Future<void> _sendStoryReply(Story story, {String? reaction}) async {
    final me = Supabase.instance.client.auth.currentUser?.id ?? '';
    if (me.isEmpty || story.userId == me || _sendingReply) return;
    final typed = _replyController.text.trim();
    final value = (reaction ?? typed).trim();
    if (value.isEmpty) return;
    _pause();
    setState(() => _sendingReply = true);
    try {
      final prefix = reaction == null ? '↩️ Hikâye yanıtı' : 'Hikâye tepkisi';
      await ref.read(messagesRepositoryProvider).send(
        story.userId,
        '$prefix: $value',
      );
      if (reaction == null) _replyController.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(reaction == null ? 'Yanıt gönderildi.' : '$value tepkin gönderildi.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Hikâye yanıtı gönderilemedi. Tekrar dene.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _sendingReply = false);
        _resume();
      }
    }
  }

  Future<void> _pickReaction(Story story) async {
    _pause();
    final emoji = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.black87,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Hızlı tepki', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
              const SizedBox(height: 14),
              Wrap(
                spacing: 9,
                runSpacing: 9,
                alignment: WrapAlignment.center,
                children: [
                  for (final e in const ['❤️', '😂', '😮', '😢', '🔥', '👏'])
                    InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => Navigator.pop(sheet, e),
                      child: Container(
                        width: 52,
                        height: 52,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: Colors.white12, borderRadius: BorderRadius.circular(18)),
                        child: Text(e, style: const TextStyle(fontSize: 28)),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (emoji != null) {
      await _sendStoryReply(story, reaction: emoji);
    } else {
      _resume();
    }
  }

  Future<void> _shareStory(Story story) async {
    _pause();
    final picked = await showPeoplePicker(
      context,
      ref,
      title: 'Hikâyeyi gönder',
      hint: 'Göndereceğin kişiyi ara…',
    );
    if (!mounted) return;
    if (picked == null) {
      _resume();
      return;
    }
    final id = (picked['id'] ?? '').toString();
    if (id.isEmpty) {
      _resume();
      return;
    }
    try {
      final author = story.authorName.trim().isEmpty ? 'BASEBALL kullanıcısı' : story.authorName.trim();
      final media = story.imageUrl.trim();
      final message = media.isEmpty
          ? '🏟️ $author bir BASEBALL hikâyesi paylaştı.'
          : '🏟️ $author • BASEBALL hikâyesi\n$media';
      await ref.read(messagesRepositoryProvider).send(id, message);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Hikâye gönderildi.')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Hikâye gönderilemedi.')));
      }
    } finally {
      if (mounted) _resume();
    }
  }

  Future<void> _menu(Story story) async {
    _pause();
    final me = Supabase.instance.client.auth.currentUser?.id ?? '';
    final mine = me.isNotEmpty && story.userId == me;
    final allowed = storyMenuActions(isOwner: mine);
    QaDiagnostics.markArea(mine ? 'Own Story Menu' : 'Story Menu');
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (allowed.contains(StoryMenuAction.muteAudio))
              ListTile(
              leading: Icon(_muted ? Icons.volume_up_rounded : Icons.volume_off_rounded),
              title: Text(_muted ? 'Sesi aç' : 'Hikâye sesini kapat'),
              onTap: () => Navigator.pop(sheetContext, 'mute'),
            ),
            if (allowed.contains(StoryMenuAction.viewers))
              ListTile(
                leading: const Icon(Icons.visibility_outlined),
                title: const Text('Kimler gördü'),
                onTap: () => Navigator.pop(sheetContext, 'viewers'),
              ),
            if (allowed.contains(StoryMenuAction.addToHighlight))
              ListTile(
                leading: const Icon(Icons.auto_awesome_rounded),
                title: const Text('Öne çıkar'),
                subtitle: const Text('Bir öne çıkarılan albümüne ekle.'),
                onTap: () => Navigator.pop(sheetContext, 'highlight'),
              ),
            if (allowed.contains(StoryMenuAction.archive))
              ListTile(
                leading: const Icon(Icons.archive_outlined),
                title: const Text('Story arşivini aç'),
                onTap: () => Navigator.pop(sheetContext, 'archive'),
              ),
            if (allowed.contains(StoryMenuAction.deleteOwn))
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
                title: const Text('Hikâyeyi sil', style: TextStyle(color: Colors.redAccent)),
                onTap: () => Navigator.pop(sheetContext, 'delete'),
              ),
            if (allowed.contains(StoryMenuAction.hideUserStories))
              ListTile(
                leading: const Icon(Icons.visibility_off_outlined),
                title: const Text('Bu kişinin hikayelerini gizle'),
                subtitle: const Text('Akışında hikayeleri görünmez.'),
                onTap: () => Navigator.pop(sheetContext, 'hide'),
              ),
            if (allowed.contains(StoryMenuAction.report))
              ListTile(
                leading: const Icon(Icons.flag_outlined),
                title: const Text('Hikayeyi bildir'),
                onTap: () => Navigator.pop(sheetContext, 'report'),
              ),
          ],
        ),
      ),
    );
    if (!mounted) {
      return;
    }

    if (action == 'mute') {
      setState(() => _muted = !_muted);
      if (_muted) { _audio.pause(); } else if (story.audioUrl.isNotEmpty) { _playStoryAudio(story.audioUrl); }
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_muted ? 'Hikâye sesi kapatıldı.' : 'Hikâye sesi açıldı.')));
    } else if (mine && action == 'viewers') {
      await _showViewers(story);
    } else if (mine && action == 'highlight') {
      await _addToHighlight(story);
    } else if (mine && action == 'archive') {
      await context.push('/story-archive');
    } else if (mine && action == 'delete') {
      final yes = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('Hikâyeyi sil?'),
          content: const Text('Bu hikâye aktif akıştan kaldırılacak.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Vazgeç')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Sil')),
          ],
        ),
      );
      if (yes == true) {
        await ref.read(storiesRepositoryProvider).deleteOwn(story.id);
        ref.invalidate(storiesProvider);
        QaDiagnostics.markEvent('own_story_deleted');
        if (mounted) {
          Navigator.pop(context);
        }
        return;
      }
    } else if (!mine && action == 'hide') {
      await ref.read(storiesRepositoryProvider).muteUser(story.userId);
      ref.invalidate(storiesProvider);
      if (mounted) {
        Navigator.pop(context);
      }
      return;
    } else if (!mine && action == 'report') {
      final ok = await ref.read(storiesRepositoryProvider).report(story.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok ? 'Hikaye moderasyona gönderildi.' : 'Hikaye bildirimi şu anda gönderilemedi.')));
      }
    }
    if (mounted) {
      _resume();
    }
  }

  @override
  void dispose() {
    _replyController.dispose();
    _audio.dispose();
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    QaDiagnostics.markArea('Story Viewer');
    final story = widget.stories[_index];
    return PopScope(
      child:Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: AspectRatio(
              aspectRatio: 9 / 16,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (story.imageUrl.isNotEmpty)
                      LayoutBuilder(builder:(context,c)=>Transform.translate(
                        offset:Offset(story.mediaX*c.maxWidth,story.mediaY*c.maxHeight),
                        child:Transform.scale(scale:story.mediaScale,child:_StoryMedia(
                          key: ValueKey('${story.id}:${story.imageUrl}'),
                          url: story.imageUrl,
                          mediaType: story.mediaType,
                          muted: _muted,
                          paused: _paused,
                          onDuration: story.mediaType == 'video' || _storyVideoUrl(story.imageUrl) ? _onVideoDuration : null,
                        )),
                      ))
                    else
                      Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Color(0xff14213d), Colors.black],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                        ),
                      ),
                    IgnorePointer(
                      child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black54,
                            Colors.transparent,
                            Colors.black54,
                          ],
                        ),
                      ),
                    )),
                    Positioned.fill(
                      child: Row(
                        children: [
                          Expanded(
                            child: Listener(
                              onPointerDown: (_) => _pause(),
                              onPointerUp: (_) => _resume(),
                              onPointerCancel: (_) => _resume(),
                              child: GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              onTap: _previous,
                              onLongPressStart: (_) => _pause(),
                              onLongPressEnd: (_) => _resume(),
                            )),
                          ),
                          Expanded(
                            child: Listener(
                              onPointerDown: (_) => _pause(),
                              onPointerUp: (_) => _resume(),
                              onPointerCancel: (_) => _resume(),
                              child: GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              onTap: _next,
                              onLongPressStart: (_) => _pause(),
                              onLongPressEnd: (_) => _resume(),
                            )),
                          ),
                        ],
                      ),
                    ),
                    if (story.editorOverlays.isNotEmpty)
                      ...story.editorOverlays.map((o)=>_PersistedStoryOverlay(data:o)),
                    if (story.editorOverlays.isEmpty && story.text.isNotEmpty)
                      Center(child:Padding(padding:const EdgeInsets.all(28),child:_StoryRichText(text:story.text))),
                    if (story.editorOverlays.isEmpty && story.locationLabel.isNotEmpty)
                      Positioned(left:18,bottom:story.userId == (Supabase.instance.client.auth.currentUser?.id ?? '') ? 68 : 118,child:IgnorePointer(child:_StorySticker(icon:Icons.location_on_rounded,label:story.locationLabel))),
                    if (story.editorOverlays.isEmpty && story.musicLabel.isNotEmpty)
                      Positioned(left:18,bottom:story.userId == (Supabase.instance.client.auth.currentUser?.id ?? '') ? 18 : 68,child:IgnorePointer(child:_StorySticker(icon:Icons.music_note_rounded,label:story.musicLabel))),
                    if (story.userId == (Supabase.instance.client.auth.currentUser?.id ?? ''))
                      Positioned(
                        right: 14,
                        bottom: 14,
                        child: FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white),
                          onPressed: () => _showViewers(story),
                          icon: const Icon(Icons.visibility_outlined, size: 18),
                          label: const Text('Görenler'),
                        ),
                      ),
                    if (story.userId != (Supabase.instance.client.auth.currentUser?.id ?? ''))
                      Positioned(
                        left: 12,
                        right: 12,
                        bottom: 12,
                        child: Row(
                          children: [
                            Expanded(
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Colors.black54,
                                  border: Border.all(color: Colors.white38),
                                  borderRadius: BorderRadius.circular(28),
                                ),
                                child: TextField(
                                  controller: _replyController,
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                                  textInputAction: TextInputAction.send,
                                  onTap: _pause,
                                  onSubmitted: (_) => _sendStoryReply(story),
                                  decoration: InputDecoration(
                                    hintText: 'Hikâyeye yanıt ver…',
                                    hintStyle: const TextStyle(color: Colors.white70),
                                    border: InputBorder.none,
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                                    suffixIcon: _sendingReply
                                        ? const Padding(
                                            padding: EdgeInsets.all(13),
                                            child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                                          )
                                        : IconButton(
                                            tooltip: 'Yanıtı gönder',
                                            onPressed: () => _sendStoryReply(story),
                                            icon: const Icon(Icons.send_rounded, color: Colors.white),
                                          ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton.filledTonal(
                              tooltip: 'Hızlı tepki',
                              style: IconButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white),
                              onPressed: () => _pickReaction(story),
                              icon: const Text('❤️', style: TextStyle(fontSize: 20)),
                            ),
                            IconButton.filledTonal(
                              tooltip: 'Birine gönder',
                              style: IconButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white),
                              onPressed: () => _shareStory(story),
                              icon: const Icon(Icons.send_outlined),
                            ),
                          ],
                        ),
                      ),
                    Positioned(
                      top: 10,
                      left: 10,
                      right: 10,
                      child: Column(
                        children: [
                          Row(
                            children: [
                              for (var i = 0; i < widget.stories.length; i++)
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 2,
                                    ),
                                    child: AnimatedBuilder(
                                      animation: _progress,
                                      builder: (_, __) => LinearProgressIndicator(
                                        value: i < _index
                                            ? 1
                                            : i == _index
                                                ? _progress.value
                                                : 0,
                                        minHeight: 3,
                                        backgroundColor: Colors.white24,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(1.5),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: LinearGradient(colors:_storyFrameColors(story.avatarFrame,Theme.of(context).colorScheme)),
                                ),
                                child: CircleAvatar(
                                  radius: 15,
                                  backgroundColor: Colors.white24,
                                  backgroundImage: story.authorAvatarUrl.isEmpty ? null : NetworkImage(story.authorAvatarUrl),
                                  child: story.authorAvatarUrl.isEmpty
                                      ? Text(story.authorName.isEmpty?'?':story.authorName[0].toUpperCase(),style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w800))
                                      : null,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: GestureDetector(
                                  behavior:HitTestBehavior.opaque,
                                  onTap:() async {
                                    _pause();
                                    await context.push('/user/${story.userId}');
                                    if (mounted) {
                                      _resume();
                                    }
                                  },
                                  child:Padding(
                                    padding:const EdgeInsets.symmetric(vertical:10),
                                    child:Text(story.authorName,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w900)),
                                  ),
                                ),
                              ),
                              IconButton(
                                constraints: const BoxConstraints.tightFor(width: 36, height: 36),
                                padding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                                tooltip: _paused ? 'Devam et' : 'Durdur',
                                onPressed: _paused ? _resume : _pause,
                                icon: Icon(_paused ? Icons.play_circle_fill_rounded : Icons.pause_circle_filled_rounded,color: Colors.white),
                              ),
                              IconButton(
                                constraints: const BoxConstraints.tightFor(width: 36, height: 36),
                                padding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                                tooltip: _muted ? 'Sesi aç' : 'Sessize al',
                                onPressed: () { setState(() => _muted = !_muted); if(_muted){_audio.pause();}else{final a=story.audioUrl;if(a.isNotEmpty)_playStoryAudio(a);} },
                                icon: Icon(
                                  _muted
                                      ? Icons.volume_off_rounded
                                      : Icons.volume_up_rounded,
                                  color: Colors.white,
                                ),
                              ),
                              IconButton(
                                constraints: const BoxConstraints.tightFor(width: 36, height: 36),
                                padding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _menu(story),
                                icon: const Icon(
                                  Icons.more_horiz_rounded,
                                  color: Colors.white,
                                ),
                              ),
                              IconButton(
                                constraints: const BoxConstraints.tightFor(width: 36, height: 36),
                                padding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                                onPressed: () => Navigator.pop(context),
                                icon: const Icon(
                                  Icons.close_rounded,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ));
  }
}
