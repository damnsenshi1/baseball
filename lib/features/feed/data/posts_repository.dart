import '../../moderation/report_service.dart';
import '../../moderation/sanction_guard.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../shared/models/sport_category.dart';
import '../models/feed_item.dart';
import '../../auth/data/account_switcher.dart';
import '../../../core/qa/qa_diagnostics.dart';

final postsRepositoryProvider = Provider<PostsRepository>(
  (ref) => PostsRepository(),
);

class PostsRepository {
  final SupabaseClient _client = Supabase.instance.client;

  Future<void> _notifyPostOwner(String postId, String type, String message) async {
    final user = _client.auth.currentUser;
    if (user == null) return;
    try {
      final post = await _client.from('posts').select('user_id').eq('id', postId).maybeSingle();
      final owner = post?['user_id']?.toString();
      if (owner == null || owner.isEmpty || owner == user.id) return;
      await _client.from('notifications').insert({
        'user_id': owner,
        'actor_id': user.id,
        'type': type,
        'post_id': postId,
        'message': message,
        'is_read': false,
      });
    } catch (_) {}
  }


  Future<List<FeedItem>> getFeed() async {
    final user=_client.auth.currentUser;
    if(user==null)return [];
    try {
      var hidden=<String>{};
      var muted=<String>{};
      try {
        final hiddenRows=await _client.from('hidden_posts').select('post_id').eq('user_id',user.id);
        hidden=(hiddenRows as List).map((e)=>e['post_id'].toString()).toSet();
      } catch (_) {}
      try {
        final mutedRows=await _client.from('user_mutes').select('muted_user_id').eq('owner_id',user.id);
        muted=(mutedRows as List).map((e)=>e['muted_user_id'].toString()).toSet();
      } catch (_) {}
      dynamic raw;
      try {
        raw = await _client
            .from('posts')
            .select('id,user_id,content,sport,topic,media_url,created_at,visibility,allow_comments,location_label,media_type,audio_url,audio_title,audio_artist,cover_url,scheduled_for,published_at,is_hidden')
            .eq('is_hidden', false)
            .order('created_at', ascending: false)
            .limit(100);
      } catch (_) {
        raw = await _client
            .from('posts')
            .select('id,user_id,content,sport,topic,media_url,created_at')
            .order('created_at', ascending: false)
            .limit(100);
      }
      final base=List<Map<String,dynamic>>.from(raw as List).where((p)=>!hidden.contains(p['id'].toString())&&!muted.contains(p['user_id'].toString())).toList();
      final originals=await _hydrate(base);
      if (originals.isNotEmpty) await _saveFeedCache(user.id, originals);
      return originals;
    } catch (_) {
      return _readFeedCache(user.id);
    }
  }

  String _feedCacheKey(String userId) => 'v23_feed_cache_$userId';

  Future<void> _saveFeedCache(String userId, List<FeedItem> items) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rows = items.take(60).map((x) => {
        'id': x.id,
        'type': x.type.name,
        'sport': x.sport.dbValue,
        'title': x.title,
        'subtitle': x.subtitle,
        'author': x.author,
        'time': x.timeLabel,
        'body': x.body,
        'image': x.imageUrl,
        'likes': x.likeCount,
        'comments': x.commentCount,
        'trending': x.isTrending,
        'following': x.isFollowing,
        'tags': x.tags,
        'user_id': x.userId,
        'username': x.authorUsername,
        'liked': x.isLikedByMe,
        'avatar': x.authorAvatarUrl,
        'visibility': x.visibility,
        'allow_comments': x.allowComments,
        'location': x.locationLabel,
        'media_type': x.mediaType,
        'audio_url': x.audioUrl,
        'audio_title': x.audioTitle,
        'audio_artist': x.audioArtist,
        'pinned': x.isPinned,
        'collaborators': x.collaboratorNames,
      }).toList();
      await prefs.setString(_feedCacheKey(userId), jsonEncode(rows));
    } catch (_) {}
  }

  Future<List<FeedItem>> _readFeedCache(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_feedCacheKey(userId));
      if (raw == null || raw.isEmpty) return const [];
      final rows = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
      return rows.map((x) {
        final typeName=(x['type']??'userPost').toString();
        final type=FeedItemType.values.firstWhere((v)=>v.name==typeName,orElse:()=>FeedItemType.userPost);
        return FeedItem(
          id:(x['id']??'').toString(), type:type, sport:SportCategoryX.fromDb((x['sport']??'').toString()),
          title:(x['title']??'').toString(), subtitle:(x['subtitle']??'').toString(), author:(x['author']??'').toString(),
          timeLabel:(x['time']??'').toString(), body:(x['body']??'').toString(), imageUrl:(x['image']??'').toString(),
          likeCount:(x['likes'] as num?)?.toInt()??0, commentCount:(x['comments'] as num?)?.toInt()??0,
          isTrending:x['trending']==true, isFollowing:x['following']==true,
          tags:((x['tags'] as List?)??const[]).map((e)=>e.toString()).toList(), userId:(x['user_id']??'').toString(),
          authorUsername:(x['username']??'').toString(), isLikedByMe:x['liked']==true, authorAvatarUrl:(x['avatar']??'').toString(),
          visibility:(x['visibility']??'public').toString(), allowComments:x['allow_comments']!=false,
          locationLabel:(x['location']??'').toString(), mediaType:(x['media_type']??'auto').toString(),
          audioUrl:(x['audio_url']??'').toString(), audioTitle:(x['audio_title']??'').toString(), audioArtist:(x['audio_artist']??'').toString(),
          isPinned:x['pinned']==true, collaboratorNames:((x['collaborators'] as List?)??const[]).map((e)=>e.toString()).toList(),
        );
      }).where((x)=>x.id.isNotEmpty).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<FeedItem?> getPostById(String postId) async {
    final row=await _client.from('posts').select('id,user_id,content,sport,topic,media_url,created_at,visibility,allow_comments,location_label,media_type,audio_url,audio_title,audio_artist,cover_url,scheduled_for,published_at,is_hidden').eq('id',postId).eq('is_hidden',false).maybeSingle();
    if(row==null)return null; final list=await _hydrate([Map<String,dynamic>.from(row)]); return list.isEmpty?null:list.first;
  }

  Future<List<FeedItem>> getPostsByUser(String userId) async {
    final raw = await _client
        .from('posts')
        .select('id,user_id,content,sport,topic,media_url,created_at,visibility,allow_comments,location_label,media_type,audio_url,audio_title,audio_artist,cover_url,scheduled_for,published_at,is_hidden')
        .eq('user_id', userId)
        .eq('is_hidden', false)
        .order('created_at', ascending: false);
    final ownRows = List<Map<String, dynamic>>.from(raw as List);
    final ownIds = ownRows.map((e) => e['id'].toString()).toSet();
    final collabs = await _client
        .from('post_collaborators')
        .select('post_id')
        .eq('user_id', userId)
        .eq('status', 'accepted');
    final collabIds = (collabs as List)
        .map((e) => e['post_id'].toString())
        .where((id) => id.isNotEmpty && !ownIds.contains(id))
        .toList();
    final own = await _hydrate(ownRows);
    if (collabIds.isEmpty) return own;
    final shared = await _postsByIds(collabIds);
    return [...own, ...shared];
  }

  Future<List<FeedItem>> getRepostsByUser(String userId) async {
    final rows = await _client.from('post_reposts').select('post_id,created_at').eq('user_id', userId).order('created_at', ascending: false);
    final ids = (rows as List).map((e) => e['post_id'].toString()).toList();
    final hydrated = await _postsByIds(ids);
    final byId = {for (final item in hydrated) item.id: item};
    return [for (final id in ids) if (byId[id] != null) byId[id]!];
  }

  Future<bool> reportPost(String postId, String reason, {String details = ''}) async {
    Map<String,dynamic>? snapshot;
    try {
      final row=await _client.from('posts').select('id,user_id,content,media_url,media_type').eq('id',postId).maybeSingle();
      if(row!=null)snapshot=Map<String,dynamic>.from(row);
    } catch (_) {}
    final id=await ReportService(_client).submit(targetType:'post',targetId:postId,reason:reason,details:details,snapshot:snapshot);
    return id!=null;
  }

  Future<List<FeedItem>> searchPosts(String query) async {
    final q = query.trim();
    if (q.length < 2) return [];
    final raw = await _client
        .from('posts')
        .select('id,user_id,content,sport,topic,media_url,created_at,visibility,allow_comments,location_label,media_type,audio_url,audio_title,audio_artist,cover_url,scheduled_for,published_at,is_hidden')
        .ilike('content', '%$q%')
        .eq('is_hidden', false)
        .order('created_at', ascending: false)
        .limit(40);
    return _hydrate(List<Map<String, dynamic>>.from(raw as List));
  }

  Future<List<FeedItem>> getMyPosts() async {
    final user = _client.auth.currentUser;
    if (user == null) return [];
    final raw = await _client
        .from('posts')
        .select('id,user_id,content,sport,topic,media_url,created_at,visibility,allow_comments,location_label,media_type,audio_url,audio_title,audio_artist,cover_url,scheduled_for,published_at,is_hidden')
        .eq('user_id', user.id)
        .eq('is_hidden', false)
        .order('created_at', ascending: false);
    return _hydrate(List<Map<String, dynamic>>.from(raw as List));
  }

  Future<List<FeedItem>> getMyLikedPosts() async {
    final user = _client.auth.currentUser;
    if (user == null) return [];
    final likeRows = await _client
        .from('post_likes')
        .select('post_id')
        .eq('user_id', user.id);
    final ids = (likeRows as List).map((e) => e['post_id'].toString()).toList();
    return _postsByIds(ids);
  }

  Future<List<FeedItem>> getMyBookmarkedPosts() async {
    final user = _client.auth.currentUser;
    if (user == null) return [];
    final rows = await _client
        .from('post_bookmarks')
        .select('post_id')
        .eq('user_id', user.id);
    final ids = (rows as List).map((e) => e['post_id'].toString()).toList();
    return _postsByIds(ids);
  }

  Future<List<FeedItem>> getPostsByTag(String tag) async {
    final clean=tag.trim().replaceFirst('#','').toLowerCase();
    if(clean.isEmpty)return const [];
    final rows=await _client.from('post_tags').select('post_id').eq('tag',clean).limit(100);
    final ids=(rows as List).map((e)=>e['post_id'].toString()).toList();
    return _postsByIds(ids);
  }

  Future<List<FeedItem>> _postsByIds(List<String> ids) async {
    if (ids.isEmpty) return [];
    final raw = await _client
        .from('posts')
        .select('id,user_id,content,sport,topic,media_url,created_at,visibility,allow_comments,location_label,media_type,audio_url,audio_title,audio_artist,cover_url,scheduled_for,published_at,is_hidden')
        .inFilter('id', ids)
        .eq('is_hidden', false)
        .order('created_at', ascending: false);
    return _hydrate(List<Map<String, dynamic>>.from(raw as List));
  }

  Future<List<FeedItem>> _hydrate(List<Map<String, dynamic>> posts) async {
    posts = posts.where((p) => p['is_hidden'] != true).toList();
    final user = _client.auth.currentUser;
    if (user == null || posts.isEmpty) return [];
    final userIds = posts.map((p) => p['user_id'].toString()).toSet().toList();
    final followRows = await _client
        .from('follows')
        .select('following_id')
        .eq('follower_id', user.id);
    final followingIds = (followRows as List)
        .map((e) => e['following_id'].toString())
        .toSet();
    final rawProfiles = await _client
        .from('profiles')
        .select('id,username,display_name,avatar_url')
        .inFilter('id', userIds);
    final profiles = <String, Map<String, dynamic>>{
      for (final p in List<Map<String, dynamic>>.from(rawProfiles as List))
        p['id'].toString(): p,
    };
    final postIds = posts.map((p) => p['id'].toString()).toList();
    final rawLikes = await _client
        .from('post_likes')
        .select('post_id,user_id')
        .inFilter('post_id', postIds);
    final rawComments = await _client
        .from('comments')
        .select('post_id')
        .inFilter('post_id', postIds);
    final rawPolls = await _client.from('post_polls').select('post_id,question,options').inFilter('post_id', postIds);
    final rawVotes = await _client.from('post_poll_votes').select('post_id,user_id,option_index').inFilter('post_id', postIds);
    final rawTags = await _client.from('post_tags').select('post_id,tag').inFilter('post_id', postIds);
    final rawPins = await _client.from('profile_pins').select('post_id,user_id,position').inFilter('post_id', postIds);
    final rawCollabs = await _client.from('post_collaborators').select('post_id,user_id,status').inFilter('post_id', postIds).eq('status','accepted');
    final collabIds=List<Map<String,dynamic>>.from(rawCollabs as List).map((e)=>e['user_id'].toString()).toSet().toList();
    final collabProfiles=collabIds.isEmpty?const <Map<String,dynamic>>[]:List<Map<String,dynamic>>.from(await _client.from('profiles').select('id,display_name,username').inFilter('id',collabIds) as List);
    final collabProfileMap={for(final p in collabProfiles)p['id'].toString():p};
    final collabMap=<String,List<String>>{};
    for(final x in List<Map<String,dynamic>>.from(rawCollabs as List)){
      final p=collabProfileMap[x['user_id'].toString()]??const <String,dynamic>{};
      final name=(p['display_name']??p['username']??'').toString().trim();
      if(name.isNotEmpty)collabMap.putIfAbsent(x['post_id'].toString(),()=>[]).add(name);
    }
    final tagMap=<String,List<String>>{};
    for(final x in List<Map<String,dynamic>>.from(rawTags as List)){tagMap.putIfAbsent(x['post_id'].toString(),()=>[]).add(x['tag'].toString());}
    final pinnedIds=List<Map<String,dynamic>>.from(rawPins as List).map((x)=>x['post_id'].toString()).toSet();
    final polls = <String, Map<String,dynamic>>{for(final x in List<Map<String,dynamic>>.from(rawPolls as List)) x['post_id'].toString():x};
    final pollCounts=<String,List<int>>{}; final myPollChoice=<String,int>{};
    for(final v in List<Map<String,dynamic>>.from(rawVotes as List)){
      final pid=v['post_id'].toString(); final i=(v['option_index'] as num?)?.toInt()??-1; if(i<0)continue;
      final len=((polls[pid]?['options'] as List?)?.length??0); final a=pollCounts.putIfAbsent(pid,()=>List.filled(len,0)); if(i<a.length)a[i]++;
      if(v['user_id']==user.id)myPollChoice[pid]=i;
    }
    final likeCounts = <String, int>{};
    final commentCounts = <String, int>{};
    final likedByMe = <String>{};
    for (final like in List<Map<String, dynamic>>.from(rawLikes as List)) {
      final postId = like['post_id'].toString();
      likeCounts[postId] = (likeCounts[postId] ?? 0) + 1;
      if (like['user_id'] == user.id) likedByMe.add(postId);
    }
    for (final comment in List<Map<String, dynamic>>.from(
      rawComments as List,
    )) {
      final postId = comment['post_id'].toString();
      commentCounts[postId] = (commentCounts[postId] ?? 0) + 1;
    }
    return posts.map((post) {
      final id = post['id'].toString();
      final profile =
          profiles[post['user_id'].toString()] ?? const <String, dynamic>{};
      final displayName = (profile['display_name'] as String?)?.trim();
      final username = (profile['username'] as String?)?.trim() ?? '';
      final author = displayName?.isNotEmpty == true
          ? displayName!
          : (username.isNotEmpty ? username : 'BASEBALL kullanıcısı');
      return FeedItem(
        id: id,
        type: _postType(post),
        sport: SportCategoryX.fromDb(post['sport']?.toString()),
        title: author,
        subtitle: username.isEmpty ? '' : '@$username',
        author: author,
        timeLabel: _relativeTime(
          DateTime.tryParse(post['created_at']?.toString() ?? ''),
        ),
        body: post['content']?.toString() ?? '',
        imageUrl: post['media_url']?.toString() ?? '',
        likeCount: likeCounts[id] ?? 0,
        commentCount: commentCounts[id] ?? 0,
        isLikedByMe: likedByMe.contains(id),
        isFollowing: followingIds.contains(post['user_id'].toString()),
        isTrending: (likeCounts[id] ?? 0) > 0 || (commentCounts[id] ?? 0) > 0,
        userId: post['user_id']?.toString() ?? '',
        authorUsername: username,
        authorAvatarUrl: (profile['avatar_url'] ?? '').toString(),
        tags: tagMap[id]?.isNotEmpty == true ? tagMap[id]! : [(post['topic'] ?? 'Tartışma').toString()],
        pollQuestion: (polls[id]?['question'] ?? '').toString(),
        pollOptions: ((polls[id]?['options'] as List?) ?? const []).map((e)=>e.toString()).toList(),
        pollVotes: pollCounts[id] ?? const [],
        pollMyChoice: myPollChoice[id] ?? -1,
        visibility: (post['visibility'] ?? 'public').toString(),
        allowComments: post['allow_comments'] != false,
        locationLabel: (post['location_label'] ?? '').toString(),
        mediaType: (post['media_type'] ?? 'auto').toString(),
        audioUrl: (post['audio_url'] ?? '').toString(),
        audioTitle: (post['audio_title'] ?? '').toString(),
        audioArtist: (post['audio_artist'] ?? '').toString(),
        isPinned: pinnedIds.contains(id),
        collaboratorNames: collabMap[id] ?? const [],
      );
    }).toList();
  }

  Future<void> createPost({
    required String content,
    required SportCategory sport,
    Uint8List? mediaBytes,
    String mediaExtension = 'jpg',
    String pollQuestion = '',
    List<String> pollOptions = const [],
    String topic = 'Tartışma',
    String visibility = 'public',
    bool allowComments = true,
    String locationLabel = '',
    String mediaType = 'auto',
    String audioUrl = '',
    String audioTitle = '',
    String audioArtist = '',
    String coverUrl = '',
    String existingMediaUrl = '',
    DateTime? scheduledFor,
    List<String> collaboratorUserIds = const [],
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw const AuthException('Kullanıcı oturumu bulunamadı.');
    }
    await SanctionGuard(_client).ensureCanWrite();
    final text = content.trim();
    if (text.isEmpty) throw ArgumentError('Gönderi boş olamaz.');
    if (text.length > 2000) {
      throw ArgumentError('Gönderi 2000 karakterden uzun olamaz.');
    }
    String mediaUrl = existingMediaUrl.trim();
    if (mediaBytes != null) {
      final path =
          '${user.id}/${DateTime.now().millisecondsSinceEpoch}.${mediaExtension.replaceAll('.', '')}';
      await _client.storage
          .from('post-media')
          .uploadBinary(
            path,
            mediaBytes,
            fileOptions: FileOptions(upsert: false, contentType: _contentType(mediaExtension)),
          );
      mediaUrl = _client.storage.from('post-media').getPublicUrl(path);
    }
    final inserted = await _client
        .from('posts')
        .insert({
          'user_id': user.id,
          'content': text,
          'sport': sport.dbValue,
          'topic': topic,
          'media_url': mediaUrl,
          'visibility': visibility,
          'allow_comments': allowComments,
          'location_label': locationLabel.trim().isEmpty ? null : locationLabel.trim(),
          'media_type': mediaType == 'auto' ? _mediaTypeFromExtension(mediaExtension, hasMedia: mediaBytes != null || mediaUrl.isNotEmpty) : mediaType,
          'audio_url': audioUrl.trim().isEmpty ? null : audioUrl.trim(),
          'audio_title': audioTitle.trim().isEmpty ? null : audioTitle.trim(),
          'audio_artist': audioArtist.trim().isEmpty ? null : audioArtist.trim(),
          'cover_url': coverUrl.trim().isEmpty ? null : coverUrl.trim(),
          'scheduled_for': scheduledFor?.toUtc().toIso8601String(),
          'published_at': scheduledFor?.toUtc().toIso8601String() ?? DateTime.now().toUtc().toIso8601String(),
        })
        .select('id')
        .single();
    final postId=inserted['id'].toString();
    final pq=pollQuestion.trim(); final po=pollOptions.map((e)=>e.trim()).where((e)=>e.isNotEmpty).toList();
    if(pq.isNotEmpty && po.length>=2){await _client.from('post_polls').insert({'post_id':postId,'question':pq,'options':po});}
    final tags=_extractTags(text);
    if(tags.isNotEmpty){await _client.from('post_tags').upsert([for(final tag in tags){'post_id':postId,'tag':tag}],onConflict:'post_id,tag');}
    final mentions=_extractMentions(text);
    if(mentions.isNotEmpty){
      try{
        final people=List<Map<String,dynamic>>.from(await _client.from('profiles').select('id,username').inFilter('username',mentions) as List);
        if(people.isNotEmpty){
          try {
            await _client.from('post_mentions').upsert([for(final p in people){'post_id':postId,'user_id':p['id'],'mentioned_by':user.id}],onConflict:'post_id,user_id');
          } catch (_) {}
          var delivered=false;
          try {
            await _client.rpc('send_mention_notifications',params:{
              'p_usernames':mentions.toList(),
              'p_type':mediaType=='video'?'reel_mention':'post_mention',
              'p_post_id':postId,
              'p_message':mediaType=='video'?'seni bir Reels içeriğinde etiketledi':'seni bir gönderide etiketledi',
            });
            delivered=true;
          } catch (_) {}
          if(!delivered){
            for(final p in people){
              final target=p['id'].toString();if(target==user.id)continue;
              try{await _client.from('notifications').insert({'user_id':target,'actor_id':user.id,'type':'mention','post_id':postId,'message':'seni bir gönderide etiketledi','is_read':false});}catch(_){}
            }
          }
        }
      }catch(_){}
    }
    for(final collaborator in collaboratorUserIds.toSet().where((id)=>id.isNotEmpty&&id!=user.id)){
      var invited=false;
      try {
        final out=await _client.rpc('invite_post_collaborator',params:{'p_post_id':postId,'p_user':collaborator});
        invited=out==true||out?.toString()=='true';
      } catch (e) {
        QaDiagnostics.record(e, kind: 'collab_rpc_fallback', context: 'Post Composer');
      }
      if(!invited){
        try {
          await _client.from('post_collaborators').upsert({'post_id':postId,'user_id':collaborator,'invited_by':user.id,'status':'pending'},onConflict:'post_id,user_id');
          try {
            await _client.from('notifications').insert({
              'user_id': collaborator,
              'actor_id': user.id,
              'type': 'collab_invite',
              'post_id': postId,
              'message': 'seni ortak gönderiye davet etti',
              'is_read': false,
            });
          } catch (e) {
            QaDiagnostics.record(e, kind: 'collab_notification', context: 'Post Composer');
          }
        } catch (e) {
          // Gönderi DB'ye yazıldıktan sonra collab yardımcı katmanı patlarsa
          // kullanıcıya "gönderi başarısız" gösterip aynı postu tekrar
          // yayınlatmayalım. QA Lab bu olayı ayrıca görünür kılar.
          QaDiagnostics.record(e, kind: 'collab_invite', context: 'Post Composer');
        }
      }
    }
    // Gamification postun kendisi için kritik değildir. Bu RPC'nin eski veya
    // eksik olması başarılı gönderiyi başarısızmış gibi göstermemeli.
    try {
      await _client.rpc(
        'award_activity',
        params: {'activity': 'post', 'event_key': 'post:$postId'},
      );
    } catch (e) {
      QaDiagnostics.record(e, kind: 'award_activity', context: 'Post Composer');
    }
  }

  Future<void> votePoll(String postId,int optionIndex) async {
    final user=_client.auth.currentUser; if(user==null)throw const AuthException('Oturum yok');
    await _client.from('post_poll_votes').upsert({'post_id':postId,'user_id':user.id,'option_index':optionIndex},onConflict:'post_id,user_id');
    try{await _client.rpc('award_activity',params:{'activity':'poll_vote','event_key':'poll:$postId:${user.id}'});}catch(_){}
  }

  Future<void> updatePost(
    String postId,
    String content, {
    SportCategory? sport,
    String? visibility,
    String? locationLabel,
    bool? allowComments,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) throw const AuthException('Oturum yok');
    await SanctionGuard(_client).ensureCanWrite();
    final v = content.trim();
    if (v.isEmpty) throw ArgumentError('Gönderi boş olamaz.');
    if (v.length > 2000) throw ArgumentError('Gönderi 2000 karakterden uzun olamaz.');
    final data=<String,dynamic>{'content':v,'updated_at':DateTime.now().toUtc().toIso8601String()};
    if(sport!=null)data['sport']=sport.dbValue;
    if(visibility!=null)data['visibility']=visibility;
    if(locationLabel!=null)data['location_label']=locationLabel.trim().isEmpty?null:locationLabel.trim();
    if(allowComments!=null)data['allow_comments']=allowComments;
    await _client.from('posts').update(data).eq('id', postId).eq('user_id', user.id);
  }

  Future<void> hidePost(String postId) async {
    final user=_client.auth.currentUser;if(user==null)throw const AuthException('Oturum yok');
    await _client.from('hidden_posts').upsert({'user_id':user.id,'post_id':postId},onConflict:'user_id,post_id');
  }
  Future<void> unhidePost(String postId) async {final user=_client.auth.currentUser;if(user==null)return;await _client.from('hidden_posts').delete().eq('user_id',user.id).eq('post_id',postId);}
  Future<List<FeedItem>> getHiddenPosts() async {final user=_client.auth.currentUser;if(user==null)return [];final r=await _client.from('hidden_posts').select('post_id').eq('user_id',user.id);return _postsByIds((r as List).map((e)=>e['post_id'].toString()).toList());}

  Future<void> deletePost(String postId) async {
    final user = _client.auth.currentUser;
    if (user == null) throw const AuthException('Oturum yok');
    await _client
        .from('posts')
        .delete()
        .eq('id', postId)
        .eq('user_id', user.id);
  }

  Future<bool> isReposted(String postId) async {
    final user=_client.auth.currentUser;if(user==null)return false;
    return await _client.from('post_reposts').select('id').eq('post_id',postId).eq('user_id',user.id).maybeSingle()!=null;
  }
  Future<int> repostCount(String postId) async {
    final r=await _client.from('post_reposts').select('id').eq('post_id',postId);return (r as List).length;
  }
  Future<void> toggleRepost(String postId) async {
    final user=_client.auth.currentUser;if(user==null)throw const AuthException('Oturum yok');
    final mine=await isReposted(postId);
    if(mine){await _client.from('post_reposts').delete().eq('post_id',postId).eq('user_id',user.id);}
    else{await _client.from('post_reposts').insert({'post_id':postId,'user_id':user.id});await _notifyPostOwner(postId,'repost','gönderini yeniden paylaştı');}
  }

  Future<void> toggleLike(String postId, bool currentlyLiked) async {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw const AuthException('Kullanıcı oturumu bulunamadı.');
    }
    if (currentlyLiked) {
      await _client
          .from('post_likes')
          .delete()
          .eq('post_id', postId)
          .eq('user_id', user.id);
    } else {
      await _client.from('post_likes').insert({
        'post_id': postId,
        'user_id': user.id,
      });
      await _client.rpc(
        'award_activity',
        params: {'activity': 'like', 'event_key': 'like:$postId'},
      );
      await _notifyPostOwner(postId, 'like', 'gönderini beğendi');
    }
  }

  Future<void> setPinned(String postId, bool pinned, {int position = 0}) async {
    final user=_client.auth.currentUser;if(user==null)throw const AuthException('Oturum yok');
    if(!pinned){await _client.from('profile_pins').delete().eq('user_id',user.id).eq('post_id',postId);return;}
    final existing=await _client.from('profile_pins').select('post_id').eq('user_id',user.id).eq('position',position).maybeSingle();
    if(existing!=null){await _client.from('profile_pins').delete().eq('user_id',user.id).eq('position',position);}
    await _client.from('profile_pins').upsert({'user_id':user.id,'post_id':postId,'position':position},onConflict:'user_id,post_id');
  }

  Future<void> addToCollection({required String collectionId,required FeedItem item}) async {
    final user=_client.auth.currentUser;if(user==null)throw const AuthException('Oturum yok');
    final type=item.type==FeedItemType.video?'reel':'post';
    final existing=await _client.from('collection_items').select('id').eq('collection_id',collectionId).eq('user_id',user.id).eq('item_type',type).eq('item_id',item.id).limit(1);
    if((existing as List).isNotEmpty)return;
    await _client.from('collection_items').insert({'collection_id':collectionId,'user_id':user.id,'item_type':type,'item_id':item.id,'metadata':{'title':item.body.isEmpty?item.title:item.body,'author':item.author,'media_url':item.imageUrl,'source_id':item.id}});
  }

  static FeedItemType _postType(Map<String,dynamic> post){
    final topic=(post['topic']??'').toString().toLowerCase();
    final type=(post['media_type']??'').toString().toLowerCase();
    final url=(post['media_url']??'').toString().toLowerCase().split('?').first;
    if(type=='video'||topic=='reels'||url.endsWith('.mp4')||url.endsWith('.mov')||url.endsWith('.webm')||url.endsWith('.m3u8')||url.endsWith('.m4v'))return FeedItemType.video;
    if(topic.contains('transfer'))return FeedItemType.transfer;
    return FeedItemType.userPost;
  }

  static String _mediaTypeFromExtension(String extension,{required bool hasMedia}){
    if(!hasMedia)return 'none';
    final e=extension.toLowerCase().replaceAll('.','');
    if(['mp4','mov','webm','m4v'].contains(e))return 'video';
    if(['mp3','wav','ogg','m4a','aac'].contains(e))return 'audio';
    return 'image';
  }

  static String _contentType(String extension){
    final e=extension.toLowerCase().replaceAll('.','');
    return switch(e){'mp4'=>'video/mp4','mov'=>'video/quicktime','webm'=>'video/webm','m4v'=>'video/x-m4v','png'=>'image/png','webp'=>'image/webp','gif'=>'image/gif','mp3'=>'audio/mpeg','wav'=>'audio/wav','ogg'=>'audio/ogg','m4a'=>'audio/mp4',_=>'image/jpeg'};
  }

  static List<String> _extractMentions(String text){
    final out=<String>{};
    for(final m in RegExp(r'(?<!\w)@([A-Za-z0-9_.]{2,40})').allMatches(text)){
      final name=(m.group(1)??'').toLowerCase();if(name.isNotEmpty)out.add(name);
    }
    return out.take(20).toList();
  }

  static List<String> _extractTags(String text){
    final out=<String>{};
    for(final m in RegExp(r'(?<!\w)#([A-Za-z0-9_çğıöşüÇĞİÖŞÜ]{2,40})').allMatches(text)){final tag=(m.group(1)??'').toLowerCase();if(tag.isNotEmpty)out.add(tag);}
    return out.take(20).toList();
  }

  String _relativeTime(DateTime? date) {
    if (date == null) return '';
    final diff = DateTime.now().toUtc().difference(date.toUtc());
    if (diff.inMinutes < 1) return 'şimdi';
    if (diff.inMinutes < 60) return '${diff.inMinutes} dk';
    if (diff.inHours < 24) return '${diff.inHours} sa';
    if (diff.inDays < 7) return '${diff.inDays} gün';
    return '${date.day}.${date.month}.${date.year}';
  }
}

final myPostsProvider = FutureProvider<List<FeedItem>>((ref) {
  ref.watch(authScopeProvider);
  return ref.read(postsRepositoryProvider).getMyPosts();
});
final myLikedPostsProvider = FutureProvider<List<FeedItem>>((ref) {
  ref.watch(authScopeProvider);
  return ref.read(postsRepositoryProvider).getMyLikedPosts();
});
final myBookmarkedPostsProvider = FutureProvider<List<FeedItem>>((ref) {
  ref.watch(authScopeProvider);
  return ref.read(postsRepositoryProvider).getMyBookmarkedPosts();
});

final userPostsProvider = FutureProvider.family<List<FeedItem>, String>((ref, userId) {
  ref.watch(authScopeProvider);
  return ref.read(postsRepositoryProvider).getPostsByUser(userId);
});
final userRepostsProvider = FutureProvider.family<List<FeedItem>, String>((ref, userId) {
  ref.watch(authScopeProvider);
  return ref.read(postsRepositoryProvider).getRepostsByUser(userId);
});

final myRepostsProvider = FutureProvider<List<FeedItem>>((ref) {
  ref.watch(authScopeProvider);
  final uid = Supabase.instance.client.auth.currentUser?.id;
  if (uid == null) return const <FeedItem>[];
  return ref.read(postsRepositoryProvider).getRepostsByUser(uid);
});
