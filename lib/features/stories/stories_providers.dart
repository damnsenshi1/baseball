import '../moderation/report_service.dart';
import '../moderation/sanction_guard.dart';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../features/auth/data/account_switcher.dart';

class Story {
  const Story({required this.id,required this.userId,required this.authorName,required this.createdAt,this.imageUrl='',this.text='',this.closeFriendsOnly=false,this.matchTag='',this.locationLabel='',this.musicLabel='',this.mediaType='image',this.audioUrl='',this.audioTitle='',this.authorAvatarUrl='',this.avatarFrame='classic',this.editorOverlays=const [],this.mediaScale=1,this.mediaX=0,this.mediaY=0});
  final String id,userId,authorName,imageUrl,text,matchTag,locationLabel,musicLabel,mediaType,audioUrl,audioTitle,authorAvatarUrl,avatarFrame;
  final DateTime createdAt;
  final bool closeFriendsOnly;
  final List<Map<String,dynamic>> editorOverlays;
  final double mediaScale,mediaX,mediaY;
  bool get expired=>DateTime.now().toUtc().isAfter(createdAt.toUtc().add(const Duration(hours:24)));
}

class StoriesRepository {
  final SupabaseClient _client=Supabase.instance.client;

  Future<List<Story>> fetch() async {
    final uid=_client.auth.currentUser?.id;
    if(uid==null)return const [];
    final followRows=await _client.from('follows').select('following_id').eq('follower_id',uid);
    var muted=<String>{};
    try {
      final mutedRows=await _client.from('story_mutes').select('muted_user_id').eq('user_id',uid);
      muted=(mutedRows as List).map((e)=>e['muted_user_id'].toString()).toSet();
    } catch (_) {}
    final visible=<String>{uid,...(followRows as List).map((e)=>e['following_id'].toString()).where((id)=>!muted.contains(id))};
    if(visible.isEmpty)return const [];
    dynamic rows;
    try {
      rows=await _client.from('stories').select('id,user_id,media_url,caption,visibility,match_external_id,location_label,music_label,media_type,audio_url,audio_title,editor_overlays,media_scale,media_x,media_y,created_at,expires_at').inFilter('user_id',visible.toList()).gt('expires_at',DateTime.now().toUtc().toIso8601String()).order('created_at',ascending:false);
    } catch (_) {
      rows=await _client.from('stories').select('id,user_id,media_url,caption,created_at').inFilter('user_id',visible.toList()).order('created_at',ascending:false);
    }
    final list=List<Map<String,dynamic>>.from(rows as List);
    if(list.isEmpty)return const [];
    final ids=list.map((e)=>e['user_id'].toString()).toSet().toList();
    final pr=await _client.from('profiles').select('id,display_name,username,avatar_url,avatar_frame').inFilter('id',ids);
    final profiles={for(final p in List<Map<String,dynamic>>.from(pr as List))p['id'].toString():p};
    return list.map((j){final p=profiles[j['user_id'].toString()]??const <String,dynamic>{};final dn=(p['display_name']??'').toString().trim();final un=(p['username']??'').toString().trim();final rawOverlays=j['editor_overlays'];final overlays=rawOverlays is List ? rawOverlays.whereType<Map>().map((x)=>Map<String,dynamic>.from(x)).toList() : <Map<String,dynamic>>[];double numv(String k,double fallback){final v=j[k];return v is num?v.toDouble():double.tryParse((v??'').toString())??fallback;}return Story(id:j['id'].toString(),userId:j['user_id'].toString(),authorName:dn.isNotEmpty?dn:(un.isNotEmpty?un:'BASEBALL kullanıcısı'),createdAt:DateTime.tryParse((j['created_at']??'').toString())??DateTime.now(),imageUrl:(j['media_url']??'').toString(),text:(j['caption']??'').toString(),closeFriendsOnly:(j['visibility']??'followers')=='close_friends',matchTag:(j['match_external_id']??'').toString(),locationLabel:(j['location_label']??'').toString(),musicLabel:(j['music_label']??'').toString(),mediaType:(j['media_type']??'image').toString(),audioUrl:(j['audio_url']??'').toString(),audioTitle:(j['audio_title']??'').toString(),authorAvatarUrl:(p['avatar_url']??'').toString(),avatarFrame:(p['avatar_frame']??'classic').toString(),editorOverlays:overlays,mediaScale:numv('media_scale',1),mediaX:numv('media_x',0),mediaY:numv('media_y',0));}).where((s)=>!s.expired).toList();
  }

  Future<Story> create({required String authorName,String text='',String imageUrl='',Uint8List? imageBytes,String imageExtension='jpg',bool closeFriendsOnly=false,String matchTag='',String locationLabel='',String musicLabel='',String mediaType='image',String audioUrl='',String audioTitle='',List<Map<String,dynamic>> editorOverlays=const [],double mediaScale=1,double mediaX=0,double mediaY=0}) async {
    final uid=_client.auth.currentUser?.id;if(uid==null)throw const AuthException('Oturum yok');
    await SanctionGuard(_client).ensureCanWrite();
    var url=imageUrl;
    if(imageBytes!=null){final ext=imageExtension.replaceAll('.','').toLowerCase();final path='$uid/stories/${DateTime.now().millisecondsSinceEpoch}.$ext';await _client.storage.from('post-media').uploadBinary(path,imageBytes,fileOptions:FileOptions(upsert:false,contentType:_contentType(ext)));url=_client.storage.from('post-media').getPublicUrl(path);}
    if(url.isEmpty && text.trim().isEmpty)throw ArgumentError('Hikaye boş olamaz.');
    dynamic row;
    try {
      row=await _client.from('stories').insert({'user_id':uid,'media_url':url,'caption':text.trim(),'visibility':closeFriendsOnly?'close_friends':'followers','match_external_id':matchTag.trim().isEmpty?null:matchTag.trim(),'location_label':locationLabel.trim().isEmpty?null:locationLabel.trim(),'music_label':musicLabel.trim().isEmpty?null:musicLabel.trim(),'media_type':mediaType,'audio_url':audioUrl.trim().isEmpty?null:audioUrl.trim(),'audio_title':audioTitle.trim().isEmpty?null:audioTitle.trim(),'editor_overlays':editorOverlays,'media_scale':mediaScale,'media_x':mediaX,'media_y':mediaY}).select('id,user_id,media_url,caption,visibility,match_external_id,location_label,music_label,media_type,audio_url,audio_title,editor_overlays,media_scale,media_x,media_y,created_at').single();
    } catch (_) {
      row=await _client.from('stories').insert({'user_id':uid,'media_url':url,'caption':text.trim()}).select('id,user_id,media_url,caption,created_at').single();
    }
    final storyId = row['id'].toString();
    final mentions = RegExp(r'@([A-Za-z0-9_.]{1,32})').allMatches(text).map((m)=>m.group(1)!.toLowerCase()).toSet();
    if (mentions.isNotEmpty) {
      var delivered=false;
      try {
        await _client.rpc('send_mention_notifications',params:{
          'p_usernames':mentions.toList(),
          'p_type':'story_mention',
          'p_post_id':null,
          'p_message':'seni bir hikâyede etiketledi',
        });
        delivered=true;
      } catch (_) {}
      if(!delivered){
        try {
          final people = List<Map<String,dynamic>>.from(await _client.from('profiles').select('id,username').inFilter('username', mentions.toList()) as List);
          for (final person in people) {
            final target = (person['id'] ?? '').toString();
            if (target.isEmpty || target == uid) continue;
            try {
              await _client.from('notifications').insert({'user_id':target,'actor_id':uid,'type':'story_mention','message':'seni bir hikâyede etiketledi','is_read':false});
            } catch (_) {}
          }
        } catch (_) {}
      }
    }
    return Story(id:storyId,userId:uid,authorName:authorName,createdAt:DateTime.tryParse((row['created_at']??'').toString())??DateTime.now(),imageUrl:(row['media_url']??'').toString(),text:(row['caption']??'').toString(),closeFriendsOnly:closeFriendsOnly,matchTag:matchTag,locationLabel:locationLabel,musicLabel:musicLabel,mediaType:mediaType,audioUrl:audioUrl,audioTitle:audioTitle,editorOverlays:editorOverlays,mediaScale:mediaScale,mediaX:mediaX,mediaY:mediaY);
  }

  static String _contentType(String ext) {
    final e=ext.toLowerCase().replaceAll('.','');
    return switch(e){'mp4'=>'video/mp4','mov'=>'video/quicktime','webm'=>'video/webm','png'=>'image/png','webp'=>'image/webp','gif'=>'image/gif',_=>'image/jpeg'};
  }

  Future<void> markViewed(String storyId,{String ownerId=''}) async {
    final uid=_client.auth.currentUser?.id;
    if(uid==null||uid.isEmpty||storyId.isEmpty||ownerId==uid)return;
    try{
      await _client.from('story_views').upsert({'story_id':storyId,'viewer_id':uid},onConflict:'story_id,viewer_id');
    }catch(_){}
  }

  Future<Set<String>> viewedStoryIds() async {
    final uid=_client.auth.currentUser?.id;
    if(uid==null||uid.isEmpty)return <String>{};
    try{
      final rows=await _client.from('story_views').select('story_id').eq('viewer_id',uid).limit(1000);
      return (rows as List).map((e)=>(e['story_id']??'').toString()).where((e)=>e.isNotEmpty).toSet();
    }catch(_){return <String>{};}
  }

  Future<List<Map<String,dynamic>>> viewers(String storyId) async {
    final uid=_client.auth.currentUser?.id;
    if(uid==null||uid.isEmpty||storyId.isEmpty)return const [];
    try{
      final story=await _client.from('stories').select('user_id').eq('id',storyId).maybeSingle();
      if(story==null||(story['user_id']??'').toString()!=uid)return const [];
      final rows=List<Map<String,dynamic>>.from(await _client.from('story_views').select('viewer_id,created_at').eq('story_id',storyId).order('created_at',ascending:false) as List);
      final ids=rows.map((e)=>(e['viewer_id']??'').toString()).where((e)=>e.isNotEmpty&&e!=uid).toSet().toList();
      if(ids.isEmpty)return const [];
      final profiles=List<Map<String,dynamic>>.from(await _client.from('profiles').select('id,display_name,username,avatar_url').inFilter('id',ids) as List);
      final byId={for(final p in profiles)(p['id']??'').toString():p};
      return [for(final row in rows)if(byId[(row['viewer_id']??'').toString()]!=null){...byId[(row['viewer_id']??'').toString()]!,'viewed_at':row['created_at']}];
    }catch(_){return const [];}
  }
  Future<void> deleteOwn(String storyId) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null || uid.isEmpty || storyId.isEmpty) return;
    await _client.from('stories').delete().eq('id', storyId).eq('user_id', uid);
  }

  Future<void> muteUser(String userId) async {final uid=_client.auth.currentUser?.id;if(uid==null||uid==userId)return;await _client.from('story_mutes').upsert({'user_id':uid,'muted_user_id':userId},onConflict:'user_id,muted_user_id');}
  Future<bool> report(String storyId) async {final uid=_client.auth.currentUser?.id;if(uid==null)return false;Map<String,dynamic>? snapshot;try{final row=await _client.from('stories').select('id,user_id,caption,media_url,media_type').eq('id',storyId).maybeSingle();if(row!=null)snapshot=Map<String,dynamic>.from(row);}catch(_){}final id=await ReportService(_client).submit(targetType:'story',targetId:storyId,reason:'Hikaye bildirimi',snapshot:snapshot);return id!=null;}
}

final storiesRepositoryProvider=Provider<StoriesRepository>((ref)=>StoriesRepository());
final storiesProvider=FutureProvider<List<Story>>((ref){ref.watch(authScopeProvider);return ref.read(storiesRepositoryProvider).fetch();});
final viewedStoryIdsProvider=FutureProvider<Set<String>>((ref){ref.watch(authScopeProvider);return ref.read(storiesRepositoryProvider).viewedStoryIds();});
