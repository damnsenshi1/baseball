import '../../moderation/report_service.dart';
import '../../moderation/sanction_guard.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../shared/models/sport_category.dart';
import '../models/feed_item.dart';
import '../../auth/data/account_switcher.dart';
import '../../../core/design/bb.dart' show shortAgo;
import '../../../core/qa/qa_diagnostics.dart';
import '../../../core/media/media_name.dart';

final postsRepositoryProvider = Provider<PostsRepository>(
  (ref) => PostsRepository(),
);

const _postColumns =
    'id,user_id,content,sport,topic,media_url,media_urls,media_ratio,match_info,created_at,visibility,allow_comments,location_label,media_type,audio_url,audio_title,audio_artist,audio_meta,cover_url,scheduled_for,published_at,is_hidden,likes_hidden,comments_locked,edited_at';

/// Kayıtlı ([url]) ya da yeni seçilmiş ([bytes]) fotoğraf.
class PostPhoto {
  const PostPhoto.saved(this.url) : bytes = null, extension = '';
  const PostPhoto.picked(Uint8List this.bytes, this.extension) : url = '';
  final String url, extension;
  final Uint8List? bytes;
}

class PostsRepository {
  final SupabaseClient _client = Supabase.instance.client;
  static const pageSize = 15;

  /// Bir sayfa akış. [before] verilirse ondan eski gönderiler gelir.
  /// Bağlantı yoksa ilk sayfa için son kaydedilen akış gösterilir.
  Future<List<FeedItem>> getFeed({DateTime? before, bool followingOnly = false, bool videosOnly = false, SportCategory sport = SportCategory.all}) async {
    final user = _client.auth.currentUser;
    if (user == null) return const [];
    final plain = !followingOnly && !videosOnly && sport == SportCategory.all;
    try {
      final hiddenMuted = await Future.wait([
        _client.from('hidden_posts').select('post_id').eq('user_id', user.id),
        _client.from('user_mutes').select('muted_user_id').eq('owner_id', user.id),
        if (followingOnly) _client.from('follows').select('following_id').eq('follower_id', user.id),
      ]);
      final hidden = [for (final e in hiddenMuted[0]) e['post_id'].toString()];
      final muted = [for (final e in hiddenMuted[1]) if (e['muted_user_id'] != null) e['muted_user_id'].toString()];
      var q = _client.from('posts').select(_postColumns).eq('is_hidden', false);
      if (hidden.isNotEmpty) q = q.not('id', 'in', '(${hidden.join(',')})');
      if (muted.isNotEmpty) q = q.not('user_id', 'in', '(${muted.join(',')})');
      if (followingOnly) q = q.inFilter('user_id', [user.id, for (final e in hiddenMuted[2]) e['following_id'].toString()]);
      if (videosOnly) q = q.eq('media_type', 'video');
      if (sport != SportCategory.all) q = q.eq('sport', sport.dbValue);
      if (before != null) q = q.lt('created_at', before.toUtc().toIso8601String());
      final rows = await q.order('created_at', ascending: false).limit(pageSize);
      final items = await _hydrate(List<Map<String, dynamic>>.from(rows));
      if (before == null && plain) unawaited(_saveFeedCache(user.id, rows));
      return items;
    } catch (_) {
      if (before != null || !plain) rethrow;
      final cached = await _readFeedCache(user.id);
      if (cached.isEmpty) rethrow;
      return cached;
    }
  }

  String _feedCacheKey(String userId) => 'feed_cache_v3_$userId';

  Future<void> _saveFeedCache(String userId, List<Map<String, dynamic>> rows) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_feedCacheKey(userId), jsonEncode({'posts': rows, 'profiles': _lastProfiles}));
  }

  Map<String, dynamic> _lastProfiles = const {};

  Future<List<FeedItem>> _readFeedCache(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_feedCacheKey(userId));
    if (raw == null) return const [];
    final data = jsonDecode(raw) as Map<String, dynamic>;
    final profiles = Map<String, dynamic>.from(data['profiles'] as Map);
    return [
      for (final p in data['posts'] as List)
        _item(Map<String, dynamic>.from(p as Map), Map<String, dynamic>.from((profiles[p['user_id']] ?? const {}) as Map)),
    ];
  }

  Future<FeedItem?> getPostById(String postId) async {
    final row=await _client.from('posts').select(_postColumns).eq('id',postId).eq('is_hidden',false).maybeSingle();
    if(row==null)return null; final list=await _hydrate([Map<String,dynamic>.from(row)]); return list.isEmpty?null:list.first;
  }

  Future<List<FeedItem>> getPostsByUser(String userId) async {
    final raw = await _client
        .from('posts')
        .select(_postColumns)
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
        .select(_postColumns)
        .ilike('content', '%$q%')
        .eq('is_hidden', false)
        .order('created_at', ascending: false)
        .limit(40);
    return _hydrate(List<Map<String, dynamic>>.from(raw as List));
  }

  /// Takımın adı geçen ya da maçı eklenmiş gönderiler.
  Future<List<FeedItem>> teamPosts(String name) async {
    final q = name.replaceAll(RegExp(r'["%,()\\]'), ' ').trim();
    if (q.length < 3) return const [];
    final tag = q.toLowerCase().replaceAll(' ', '');
    final raw = await _client
        .from('posts')
        .select(_postColumns)
        .or('content.ilike."%$q%",content.ilike."%#$tag%",match_info->>home.eq."$q",match_info->>away.eq."$q"')
        .eq('is_hidden', false)
        .order('created_at', ascending: false)
        .limit(20);
    return _hydrate(List<Map<String, dynamic>>.from(raw as List));
  }

  Future<List<FeedItem>> getMyPosts() async {
    final user = _client.auth.currentUser;
    if (user == null) return [];
    final raw = await _client
        .from('posts')
        .select(_postColumns)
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
        .select(_postColumns)
        .inFilter('id', ids)
        .eq('is_hidden', false)
        .order('created_at', ascending: false);
    return _hydrate(List<Map<String, dynamic>>.from(raw as List));
  }

  Future<List<FeedItem>> _hydrate(List<Map<String, dynamic>> posts) async {
    posts = posts.where((p) => p['is_hidden'] != true).toList();
    final user = _client.auth.currentUser;
    if (user == null || posts.isEmpty) return [];
    final ids = [for (final p in posts) p['id'].toString()];
    final authors = {for (final p in posts) p['user_id'].toString()}.toList();
    final r = await Future.wait<List<Map<String, dynamic>>>([
      _client.from('profiles').select('id,username,display_name,avatar_url,avatar_frame').inFilter('id', authors),
      _client.rpc('feed_meta', params: {'p_ids': ids}).then((v) => List<Map<String, dynamic>>.from(v as List)),
      _client.from('follows').select('following_id').eq('follower_id', user.id).inFilter('following_id', authors),
      _client.from('post_polls').select('post_id,question,options').inFilter('post_id', ids),
      _client.from('post_poll_votes').select('post_id,user_id,option_index').inFilter('post_id', ids),
      _client.from('profile_pins').select('post_id').inFilter('post_id', ids),
      _client.from('post_collaborators').select('post_id,user_id').inFilter('post_id', ids).eq('status', 'accepted'),
    ]);
    final profiles = {for (final p in r[0]) p['id'].toString(): p};
    _lastProfiles = profiles;
    final meta = {for (final m in r[1]) m['post_id'].toString(): m};
    final following = {for (final f in r[2]) f['following_id'].toString()};
    final polls = {for (final x in r[3]) x['post_id'].toString(): x};
    final pinned = {for (final x in r[5]) x['post_id'].toString()};
    final votes = <String, List<int>>{};
    final mine = <String, int>{};
    for (final v in r[4]) {
      final id = v['post_id'].toString();
      final i = (v['option_index'] as num?)?.toInt() ?? -1;
      final a = votes.putIfAbsent(id, () => List.filled((polls[id]?['options'] as List?)?.length ?? 0, 0));
      if (i >= 0 && i < a.length) a[i]++;
      if (v['user_id'] == user.id) mine[id] = i;
    }
    final partners = <String, List<String>>{};
    if (r[6].isNotEmpty) {
      final people = await _client.from('profiles').select('id,display_name,username').inFilter('id', {for (final x in r[6]) x['user_id'].toString()}.toList());
      final names = {for (final p in people) p['id'].toString(): (p['display_name'] ?? p['username'] ?? '').toString()};
      for (final x in r[6]) {
        final n = names[x['user_id'].toString()] ?? '';
        if (n.isNotEmpty) partners.putIfAbsent(x['post_id'].toString(), () => []).add(n);
      }
    }
    return [
      for (final p in posts)
        _item(
          p,
          profiles[p['user_id'].toString()] ?? const {},
          meta: meta[p['id'].toString()] ?? const {},
          following: following.contains(p['user_id'].toString()),
          poll: polls[p['id'].toString()],
          votes: votes[p['id'].toString()] ?? const [],
          myVote: mine[p['id'].toString()] ?? -1,
          pinned: pinned.contains(p['id'].toString()),
          partners: partners[p['id'].toString()] ?? const [],
        ),
    ];
  }

  static FeedItem _item(
    Map<String, dynamic> post,
    Map<String, dynamic> profile, {
    Map<String, dynamic> meta = const {},
    bool following = false,
    Map<String, dynamic>? poll,
    List<int> votes = const [],
    int myVote = -1,
    bool pinned = false,
    List<String> partners = const [],
  }) {
    String s(Object? v) => (v ?? '').toString().trim();
    int n(String k) => (meta[k] as num?)?.toInt() ?? 0;
    final username = s(profile['username']);
    final name = s(profile['display_name']);
    final author = name.isNotEmpty ? name : (username.isNotEmpty ? username : 'BASEBALL üyesi');
    final created = DateTime.tryParse(s(post['created_at']));
    final media = s(post['media_url']);
    final all = [for (final u in (post['media_urls'] as List?) ?? const []) u.toString()];
    return FeedItem(
      id: s(post['id']),
      type: _postType(post),
      sport: SportCategoryX.fromDb(post['sport']?.toString()),
      title: author,
      subtitle: username.isEmpty ? '' : '@$username',
      author: author,
      timeLabel: shortAgo(created),
      createdAt: created,
      body: s(post['content']),
      imageUrl: media,
      mediaUrls: all.isNotEmpty ? all : [if (media.isNotEmpty) media],
      mediaRatio: (post['media_ratio'] as num?)?.toDouble(),
      coverUrl: s(post['cover_url']),
      match: post['match_info'] is Map ? Map<String, dynamic>.from(post['match_info'] as Map) : null,
      likeCount: n('likes'),
      likesHidden: meta.isNotEmpty && meta['likes'] == null,
      commentCount: n('comments'),
      repostCount: n('reposts'),
      isLikedByMe: meta['liked'] == true,
      isReposted: meta['reposted'] == true,
      isSaved: meta['saved'] == true,
      isFollowing: following,
      isTrending: n('likes') + n('comments') > 0,
      userId: s(post['user_id']),
      authorUsername: username,
      authorAvatarUrl: s(profile['avatar_url']),
      authorFrame: s(profile['avatar_frame']),
      tags: [if (s(post['topic']).isNotEmpty) s(post['topic'])],
      pollQuestion: s(poll?['question']),
      pollOptions: [for (final o in (poll?['options'] as List?) ?? const []) o.toString()],
      pollVotes: votes,
      pollMyChoice: myVote,
      visibility: s(post['visibility']).isEmpty ? 'public' : s(post['visibility']),
      allowComments: post['allow_comments'] != false,
      hideLikes: post['likes_hidden'] == true,
      commentsLocked: post['comments_locked'] == true,
      edited: post['edited_at'] != null,
      locationLabel: s(post['location_label']),
      mediaType: s(post['media_type']).isEmpty ? 'auto' : s(post['media_type']),
      audioUrl: s(post['audio_url']),
      audioTitle: s(post['audio_title']),
      audioArtist: s(post['audio_artist']),
      audioMeta: post['audio_meta'] is Map ? Map<String, dynamic>.from(post['audio_meta'] as Map) : const {},
      isPinned: pinned,
      collaboratorNames: partners,
    );
  }

  /// Gönderiyi beğenenler, en yeni önce.
  Future<List<Map<String, dynamic>>> likers(String postId) async {
    final rows = await _client.from('post_likes').select('user_id').eq('post_id', postId).order('created_at', ascending: false).limit(200);
    final ids = [for (final r in rows) r['user_id'].toString()];
    if (ids.isEmpty) return const [];
    final people = await _client.from('profiles').select('id,username,display_name,avatar_url').inFilter('id', ids);
    final by = {for (final p in people) p['id'].toString(): p};
    return [for (final id in ids) if (by[id] != null) by[id]!];
  }

  Future<void> createPost({
    required String content,
    required SportCategory sport,
    Uint8List? mediaBytes,
    String mediaExtension = 'jpg',
    List<({Uint8List bytes, String extension})> photos = const [],
    double? mediaRatio,
    Map<String, dynamic>? match,
    String pollQuestion = '',
    List<String> pollOptions = const [],
    String topic = 'Tartışma',
    String visibility = 'public',
    bool allowComments = true,
    bool hideLikes = false,
    String locationLabel = '',
    String mediaType = 'auto',
    String audioUrl = '',
    String audioTitle = '',
    String audioArtist = '',
    Map<String, dynamic>? audioMeta,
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
    if (text.isEmpty && photos.isEmpty && mediaBytes == null && existingMediaUrl.trim().isEmpty && match == null && pollQuestion.trim().isEmpty) throw ArgumentError('Gönderi boş olamaz.');
    if (text.length > 2000) {
      throw ArgumentError('Gönderi 2000 karakterden uzun olamaz.');
    }
    String mediaUrl = existingMediaUrl.trim();
    final files = [...photos, if (mediaBytes != null) (bytes: mediaBytes, extension: mediaExtension)];
    final stamp = mediaName();
    final urls = await Future.wait([
      for (var i = 0; i < files.length; i++)
        () async {
          final ext = files[i].extension.replaceAll('.', '').toLowerCase();
          final path = '${user.id}/$stamp-$i.$ext';
          await _client.storage.from('post-media').uploadBinary(path, files[i].bytes, fileOptions: FileOptions(upsert: false, contentType: _contentType(ext), cacheControl: '31536000'));
          return _client.storage.from('post-media').getPublicUrl(path);
        }(),
    ]);
    if (urls.isNotEmpty) mediaUrl = urls.first;
    final inserted = await _client
        .from('posts')
        .insert({
          'user_id': user.id,
          'content': text,
          'sport': sport.dbValue,
          'topic': topic,
          'media_url': mediaUrl,
          'media_urls': urls,
          'match_info': match,
          'media_ratio': mediaRatio?.clamp(0.2, 5),
          'visibility': visibility,
          'allow_comments': allowComments,
          'likes_hidden': hideLikes,
          'location_label': locationLabel.trim().isEmpty ? null : locationLabel.trim(),
          'media_type': mediaType == 'auto' ? _mediaTypeFromExtension(mediaExtension, hasMedia: mediaUrl.isNotEmpty) : mediaType,
          'audio_url': audioUrl.trim().isEmpty ? null : audioUrl.trim(),
          'audio_title': audioTitle.trim().isEmpty ? null : audioTitle.trim(),
          'audio_artist': audioArtist.trim().isEmpty ? null : audioArtist.trim(),
          if (audioUrl.trim().isNotEmpty) 'audio_meta': audioMeta,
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
          try {
            await _client.rpc('send_mention_notifications',params:{
              'p_usernames':mentions.toList(),
              'p_type':mediaType=='video'?'reel_mention':'post_mention',
              'p_post_id':postId,
              'p_message':mediaType=='video'?'seni bir videoda etiketledi':'seni bir gönderide etiketledi',
            });
          } catch (_) {}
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

  /// Gönderiyi düzenler. [photos] verilirse fotoğraflar bu sırayla kaydedilir:
  /// adresi olan durur, baytı olan yüklenir, listede kalmayan silinir.
  Future<void> updatePost(
    FeedItem item,
    String content, {
    required SportCategory sport,
    required String visibility,
    required String locationLabel,
    required bool allowComments,
    required bool hideLikes,
    List<PostPhoto>? photos,
    double? mediaRatio,
    PostPhoto? cover,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) throw const AuthException('Oturum yok');
    await SanctionGuard(_client).ensureCanWrite();
    final v = content.trim(), bucket = _client.storage.from('post-media');
    if (v.length > 2000) throw ArgumentError('Gönderi 2000 karakterden uzun olamaz.');
    final fresh = <String>[], stamp = mediaName();
    Future<String> put(PostPhoto p, int i) async {
      if (p.bytes == null) return p.url;
      final ext = p.extension.replaceAll('.', '').toLowerCase(), path = '${user.id}/$stamp-$i.$ext';
      await bucket.uploadBinary(path, p.bytes!, fileOptions: FileOptions(upsert: false, contentType: _contentType(ext), cacheControl: '31536000'));
      fresh.add(path);
      return bucket.getPublicUrl(path);
    }

    try {
      final urls = photos == null ? null : await Future.wait([for (var i = 0; i < photos.length; i++) put(photos[i], i)]);
      final coverUrl = cover == null ? null : await put(cover, 90);
      final done = await _client.from('posts').update({
        'content': v,
        'sport': sport.dbValue,
        'visibility': visibility,
        'location_label': locationLabel.trim().isEmpty ? null : locationLabel.trim(),
        'allow_comments': allowComments,
        'likes_hidden': hideLikes,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        if (urls != null) ...{
          'media_urls': urls,
          'media_url': urls.isEmpty ? '' : urls.first,
          'media_type': urls.isEmpty ? 'none' : 'image',
          'media_ratio': urls.isEmpty ? null : (mediaRatio ?? 1).clamp(0.2, 5),
        },
        if (coverUrl != null) 'cover_url': coverUrl,
      }).eq('id', item.id).eq('user_id', user.id).select('id');
      if (done.isEmpty) throw StateError('Gönderi bulunamadı');
      final gone = [
        if (urls != null) for (final u in item.mediaUrls) if (!urls.contains(u)) u,
        if (coverUrl != null && item.coverUrl.isNotEmpty) item.coverUrl,
      ];
      unawaited(_removeFiles(gone, user.id));
    } catch (_) {
      if (fresh.isNotEmpty) unawaited(bucket.remove(fresh).then((_) {}, onError: (_) {}));
      rethrow;
    }
  }

  /// Yalnızca kişinin kendi klasöründeki dosyalar silinir.
  Future<void> _removeFiles(List<String> urls, String uid) async {
    const mark = '/post-media/';
    final paths = [for (final u in urls) if (u.contains('$mark$uid/')) Uri.decodeFull(u.substring(u.indexOf(mark) + mark.length).split('?').first)];
    if (paths.isEmpty) return;
    try {
      await _client.storage.from('post-media').remove(paths);
    } catch (e) {
      QaDiagnostics.record(e, kind: 'eski_medya', context: 'Gönderi düzenleme');
    }
  }

  /// Tek ayarı değiştirir: yorumlar ya da beğeni sayısı.
  Future<void> setPostOption(String postId, {bool? allowComments, bool? hideLikes}) async {
    final user = _client.auth.currentUser;
    if (user == null) throw const AuthException('Oturum yok');
    final done = await _client.from('posts').update({
      if (allowComments != null) 'allow_comments': allowComments,
      if (hideLikes != null) 'likes_hidden': hideLikes,
    }).eq('id', postId).eq('user_id', user.id).select('id');
    if (done.isEmpty) throw StateError('Gönderi bulunamadı');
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
    else{await _client.from('post_reposts').insert({'post_id':postId,'user_id':user.id});}
  }

  Future<void> toggleLike(String postId, bool currentlyLiked) async {
    final user = _client.auth.currentUser;
    if (user == null) throw const AuthException('Oturum yok');
    if (currentlyLiked) {
      await _client.from('post_likes').delete().eq('post_id', postId).eq('user_id', user.id);
      return;
    }
    await _client.from('post_likes').upsert({'post_id': postId, 'user_id': user.id}, onConflict: 'post_id,user_id', ignoreDuplicates: true);
    // Puan beğeninin kendisi için kritik değildir.
    unawaited(_client.rpc('award_activity', params: {'activity': 'like', 'event_key': 'like:$postId'}).then((_) {}, onError: (Object e) => QaDiagnostics.record(e, kind: 'award_activity', context: 'like')));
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
