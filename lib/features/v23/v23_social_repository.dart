import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../auth/data/account_switcher.dart';
import '../../core/media/media_name.dart';

class V23SocialRepository {
  final SupabaseClient c = Supabase.instance.client;
  String get uid => c.auth.currentUser?.id ?? '';

  Future<List<Map<String, dynamic>>> closeFriends() async {
    if (uid.isEmpty) return const [];
    final rows = await c.from('close_friends').select('friend_id,created_at').eq('owner_id', uid).order('created_at', ascending: false);
    final ids = List<Map<String, dynamic>>.from(rows as List).map((e) => e['friend_id'].toString()).toList();
    if (ids.isEmpty) return const [];
    final profiles = await c.from('profiles').select('id,display_name,username,avatar_url,bio').inFilter('id', ids);
    final byId = {for (final p in List<Map<String, dynamic>>.from(profiles as List)) p['id'].toString(): p};
    return [for (final id in ids) if (byId[id] != null) byId[id]!];
  }

  Future<List<Map<String, dynamic>>> searchPeople(String q) async {
    // PostgREST .or() ifadesinde virgül/parantez gibi karakterler filtreyi
    // bozabiliyor. Collab/mention seçiminde kullanıcı girdisini güvenli tut.
    final v = q.trim().replaceAll(RegExp(r'[^A-Za-z0-9_. çğıöşüÇĞİÖŞÜ]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (v.length < 2 || uid.isEmpty) return const [];
    try {
      final rows = await c
          .from('profiles')
          .select('id,display_name,username,avatar_url,bio')
          .neq('id', uid)
          .or('username.ilike.%$v%,display_name.ilike.%$v%')
          .limit(30);
      return List<Map<String, dynamic>>.from(rows as List);
    } catch (_) {
      // İsim alanında özel karakter/şema uyumsuzluğu olursa kullanıcı adı
      // araması yine çalışmaya devam etsin.
      final rows = await c
          .from('profiles')
          .select('id,display_name,username,avatar_url,bio')
          .neq('id', uid)
          .ilike('username', '%$v%')
          .limit(30);
      return List<Map<String, dynamic>>.from(rows as List);
    }
  }

  Future<void> setCloseFriend(String userId, bool enabled) async {
    if (uid.isEmpty) throw const AuthException('Oturum yok');
    if (enabled) {
      await c.from('close_friends').upsert({'owner_id': uid, 'friend_id': userId}, onConflict: 'owner_id,friend_id');
    } else {
      await c.from('close_friends').delete().eq('owner_id', uid).eq('friend_id', userId);
    }
  }

  Future<List<Map<String, dynamic>>> collections() async {
    if (uid.isEmpty) return const [];
    final rows = await c.from('content_collections').select('id,name,icon,created_at').eq('user_id', uid).order('created_at', ascending: false);
    final out = List<Map<String, dynamic>>.from(rows as List);
    for (final x in out) {
      final items = await c.from('collection_items').select('id').eq('collection_id', x['id']);
      x['count'] = (items as List).length;
    }
    return out;
  }

  Future<String> createCollection(String name) async {
    if (uid.isEmpty) throw const AuthException('Oturum yok');
    final row = await c.from('content_collections').insert({'user_id': uid, 'name': name.trim()}).select('id').single();
    return row['id'].toString();
  }

  Future<List<Map<String, dynamic>>> collectionItems(String collectionId) async {
    final rows = await c.from('collection_items').select('id,item_type,item_id,metadata,created_at').eq('collection_id', collectionId).eq('user_id', uid).order('created_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows as List);
  }

  static final _uuidPattern = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-5][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$');

  /// collection_items.item_id bazı eski backend sürümlerinde UUID. Haber ve
  /// Spor Kültürü gibi doğal UUID'si olmayan içerikler için kararlı UUID v5
  /// üretip asıl kimliği metadata.source_id içinde saklıyoruz.
  String collectionItemId(String itemType, String sourceId) {
    final raw = sourceId.trim();
    if (_uuidPattern.hasMatch(raw)) return raw;
    return Uuid().v5(Namespace.url.value, 'baseball:$itemType:$raw');
  }

  Future<void> addUniversalCollectionItem({
    required String collectionId,
    required String itemType,
    required String sourceId,
    required Map<String, dynamic> metadata,
  }) async {
    if (uid.isEmpty) throw const AuthException('Oturum yok');
    final type = itemType.trim().toLowerCase();
    const allowed = {'post', 'reel', 'news', 'culture', 'match'};
    if (!allowed.contains(type)) throw ArgumentError('Desteklenmeyen koleksiyon türü: $type');
    final safeId = collectionItemId(type, sourceId);
    final existing = await c
        .from('collection_items')
        .select('id')
        .eq('collection_id', collectionId)
        .eq('user_id', uid)
        .eq('item_type', type)
        .eq('item_id', safeId)
        .limit(1);
    if ((existing as List).isNotEmpty) return;
    await c.from('collection_items').insert({
      'collection_id': collectionId,
      'user_id': uid,
      'item_type': type,
      'item_id': safeId,
      'metadata': <String, dynamic>{...metadata, 'source_id': sourceId},
    });
  }

  Future<void> removeCollectionItem(String id) async { await c.from('collection_items').delete().eq('id', id).eq('user_id', uid); }
  Future<void> deleteCollection(String id) async { await c.from('content_collections').delete().eq('id', id).eq('user_id', uid); }

  Future<List<Map<String, dynamic>>> followedEntities() async {
    final rows = await c.from('followed_entities').select('entity_type,entity_key,label,created_at').eq('user_id', uid).order('created_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows as List);
  }

  Future<void> setEntity({required String type, required String key, required String label, required bool enabled}) async {
    if (uid.isEmpty) throw const AuthException('Oturum yok');
    final cleanType = type.trim();
    final cleanKey = key.trim();
    final cleanLabel = label.trim().isEmpty ? cleanKey : label.trim();
    if (cleanType.isEmpty || cleanKey.isEmpty) return;
    if (enabled) {
      await c.from('followed_entities').upsert(
        {'user_id': uid, 'entity_type': cleanType, 'entity_key': cleanKey, 'label': cleanLabel},
        onConflict: 'user_id,entity_type,entity_key',
      );
    } else {
      await c.from('followed_entities').delete().eq('user_id', uid).eq('entity_type', cleanType).eq('entity_key', cleanKey);
      // Eski sürümlerde aynı takım farklı entity_key ile fakat aynı label ile
      // kaydedilmiş olabilir. Favoriden çıkarırken bu eski kaydı da temizle.
      if (cleanType == 'team' && cleanLabel.isNotEmpty) {
        await c.from('followed_entities').delete().eq('user_id', uid).eq('entity_type', cleanType).eq('label', cleanLabel);
      }
    }
  }

  Future<void> toggleEntity({required String type, required String key, required String label}) async {
    final exists = await c.from('followed_entities').select('entity_key').eq('user_id', uid).eq('entity_type', type).eq('entity_key', key).maybeSingle();
    await setEntity(type: type, key: key, label: label, enabled: exists == null);
  }

  Future<Map<String, int>> insights() async {
    if (uid.isEmpty) return const {};
    Future<int> count(String table, String column) async {
      final rows = await c.from(table).select('id').eq(column, uid);
      return (rows as List).length;
    }
    final posts = await count('posts', 'user_id');
    final stories = await count('stories', 'user_id');
    final followers = (await c.from('follows').select('follower_id').eq('following_id', uid) as List).length;
    final following = (await c.from('follows').select('following_id').eq('follower_id', uid) as List).length;
    final postRows = await c.from('posts').select('id').eq('user_id', uid);
    final postIds = List<Map<String, dynamic>>.from(postRows as List).map((e) => e['id'].toString()).toList();
    var likes = 0, comments = 0, saves = 0;
    if (postIds.isNotEmpty) {
      likes = (await c.from('post_likes').select('post_id').inFilter('post_id', postIds) as List).length;
      comments = (await c.from('comments').select('post_id').inFilter('post_id', postIds) as List).length;
      saves = (await c.from('post_bookmarks').select('post_id').inFilter('post_id', postIds) as List).length;
    }
    return {'posts': posts, 'stories': stories, 'followers': followers, 'following': following, 'likes': likes, 'comments': comments, 'saves': saves};
  }

  Future<List<Map<String, dynamic>>> drafts() async {
    final rows = await c.from('content_drafts').select('id,kind,payload,scheduled_for,created_at,updated_at').eq('user_id', uid).order('updated_at', ascending: false);
    return List<Map<String, dynamic>>.from(rows as List);
  }

  Future<String> uploadDraftMedia(Uint8List bytes,String extension) async {
    if(uid.isEmpty)throw const AuthException('Oturum yok');
    final ext=extension.toLowerCase().replaceAll('.','');
    final path='$uid/drafts/${mediaName()}.${ext.isEmpty?'bin':ext}';
    final type=switch(ext){'mp4'=>'video/mp4','mov'=>'video/quicktime','webm'=>'video/webm','m4v'=>'video/x-m4v','png'=>'image/png','webp'=>'image/webp','gif'=>'image/gif',_=>'image/jpeg'};
    await c.storage.from('post-media').uploadBinary(path,bytes,fileOptions:FileOptions(upsert:false,contentType:type));
    return c.storage.from('post-media').getPublicUrl(path);
  }

  Future<String> saveDraft({String? id, required String kind, required Map<String, dynamic> payload, DateTime? scheduledFor}) async {
    final data = {'user_id': uid, 'kind': kind, 'payload': jsonDecode(jsonEncode(payload)), 'scheduled_for': scheduledFor?.toUtc().toIso8601String(), 'updated_at': DateTime.now().toUtc().toIso8601String()};
    if (id == null || id.isEmpty) {
      final row=await c.from('content_drafts').insert(data).select('id').single();
      return row['id'].toString();
    } else {
      await c.from('content_drafts').update(data).eq('id', id).eq('user_id', uid);
      return id;
    }
  }

  Future<void> deleteDraft(String id) async { await c.from('content_drafts').delete().eq('id', id).eq('user_id', uid); }

  Future<List<Map<String, dynamic>>> highlights([String? of]) async {
    try {
      final rows = await c
          .from('story_highlights')
          .select('id,title,cover_url,created_at')
          .eq('user_id', of ?? uid)
          .order('created_at');
      final out = List<Map<String, dynamic>>.from(rows as List);
      for (final x in out) {
        try {
          final items = List<Map<String, dynamic>>.from(
            await c
                .from('story_highlight_items')
                .select('story_id,position')
                .eq('highlight_id', x['id'])
                .order('position') as List,
          );
          x['count'] = items.length;
          if (items.isNotEmpty) {
            final firstId = (items.first['story_id'] ?? '').toString();
            if (firstId.isNotEmpty) {
              final story = await c
                  .from('stories')
                  .select('id,user_id,media_url,media_type,caption,editor_overlays,media_scale,media_x,media_y,created_at,expires_at')
                  .eq('id', firstId)
                  .maybeSingle();
              if (story != null) {
                x['preview'] = story;
                x['preview_url'] = (story['media_url'] ?? '').toString();
                x['preview_media_type'] = (story['media_type'] ?? 'image').toString();
                x['preview_text'] = (story['caption'] ?? '').toString();
              }
            }
          }
        } catch (_) {
          x['count'] = 0;
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<List<Map<String, dynamic>>> ownStoryArchive() async {
    if (uid.isEmpty) return const [];
    try {
      final rows = await c
          .from('stories')
          .select('id,user_id,media_url,caption,visibility,match_external_id,location_label,music_label,media_type,audio_url,audio_title,audio_meta,editor_overlays,media_scale,media_x,media_y,created_at,expires_at')
          .eq('user_id', uid)
          .order('created_at', ascending: false)
          .limit(300);
      return List<Map<String, dynamic>>.from(rows as List);
    } catch (_) {
      try {
        final rows = await c
            .from('stories')
            .select('id,user_id,media_url,caption,created_at')
            .eq('user_id', uid)
            .order('created_at', ascending: false)
            .limit(300);
        return List<Map<String, dynamic>>.from(rows as List);
      } catch (_) {
        return const [];
      }
    }
  }

  Future<List<Map<String, dynamic>>> highlightStoryRows(String highlightId) async {
    if (highlightId.isEmpty) return const [];
    try {
      final itemRows = List<Map<String, dynamic>>.from(
        await c
            .from('story_highlight_items')
            .select('story_id,position')
            .eq('highlight_id', highlightId)
            .order('position') as List,
      );
      final ids = itemRows.map((e) => (e['story_id'] ?? '').toString()).where((e) => e.isNotEmpty).toList();
      if (ids.isEmpty) return const [];
      final storyRows = List<Map<String, dynamic>>.from(
        await c
            .from('stories')
            .select('id,user_id,media_url,caption,visibility,match_external_id,location_label,music_label,media_type,audio_url,audio_title,audio_meta,editor_overlays,media_scale,media_x,media_y,created_at,expires_at')
            .inFilter('id', ids) as List,
      );
      final byId = {for (final row in storyRows) (row['id'] ?? '').toString(): row};
      return [for (final id in ids) if (byId[id] != null) byId[id]!];
    } catch (_) {
      return const [];
    }
  }

  Future<String> createHighlight(String title) async {
    final clean = title.trim().isEmpty ? 'Öne Çıkanlar' : title.trim();
    try {
      final value = await c.rpc('create_story_highlight', params: {'p_title': clean});
      final id = value?.toString() ?? '';
      if (id.isNotEmpty) return id;
    } catch (_) {}
    final row = await c.from('story_highlights').insert({'user_id': uid, 'title': clean}).select('id').single();
    return row['id'].toString();
  }

  Future<void> addStoryToHighlight(String highlightId, String storyId) async {
    try {
      await c.rpc('add_story_to_highlight', params: {'p_highlight_id': highlightId, 'p_story_id': storyId});
      final verify = await c.from('story_highlight_items').select('story_id').eq('highlight_id', highlightId).eq('story_id', storyId).maybeSingle();
      if (verify != null) return;
    } catch (_) {}
    final existing = await c.from('story_highlight_items').select('story_id').eq('highlight_id', highlightId);
    await c.from('story_highlight_items').upsert(
      {'highlight_id': highlightId, 'story_id': storyId, 'position': (existing as List).length},
      onConflict: 'highlight_id,story_id',
    );
  }

  Future<void> removeStoryFromHighlight(String highlightId, String storyId) async {
    try {
      await c.rpc('remove_story_from_highlight', params: {'p_highlight_id': highlightId, 'p_story_id': storyId});
      return;
    } catch (_) {}
    await c.from('story_highlight_items').delete().eq('highlight_id', highlightId).eq('story_id', storyId);
  }

  Future<void> deleteHighlight(String id) async {
    try {
      await c.rpc('delete_story_highlight', params: {'p_highlight_id': id});
      return;
    } catch (_) {}
    await c.from('story_highlights').delete().eq('id', id).eq('user_id', uid);
  }

  Future<List<Map<String,dynamic>>> incomingCollaborations() async {
    if(uid.isEmpty)return const [];
    final rows=List<Map<String,dynamic>>.from(await c.from('post_collaborators').select('post_id,user_id,invited_by,status,created_at').eq('user_id',uid).eq('status','pending').order('created_at',ascending:false) as List);
    if(rows.isEmpty)return rows;
    final postIds=rows.map((e)=>e['post_id'].toString()).toSet().toList();
    final inviterIds=rows.map((e)=>e['invited_by'].toString()).toSet().toList();
    final posts=List<Map<String,dynamic>>.from(await c.from('posts').select('id,content,media_url').inFilter('id',postIds) as List);
    final people=List<Map<String,dynamic>>.from(await c.from('profiles').select('id,display_name,username,avatar_url').inFilter('id',inviterIds) as List);
    final postMap={for(final x in posts)x['id'].toString():x},peopleMap={for(final x in people)x['id'].toString():x};
    for(final x in rows){x['post']=postMap[x['post_id'].toString()]??const <String,dynamic>{};x['inviter']=peopleMap[x['invited_by'].toString()]??const <String,dynamic>{};}
    return rows;
  }

  Future<void> resolveCollaboration(String postId, bool accept) async {
    final wanted = accept ? 'accepted' : 'declined';
    try {
      await c.rpc('resolve_post_collaboration', params: {'p_post_id': postId, 'p_accept': accept});
    } catch (_) {
      await c.from('post_collaborators').update({'status': wanted}).eq('post_id', postId).eq('user_id', uid);
    }
    final verify = await c.from('post_collaborators').select('status').eq('post_id', postId).eq('user_id', uid).maybeSingle();
    if ((verify?['status'] ?? '').toString() != wanted) {
      throw StateError('Ortak gönderi yanıtı kaydedilemedi.');
    }
  }

  Future<List<Map<String,dynamic>>> collaborationOverview() async {
    if (uid.isEmpty) return const [];
    final rows = List<Map<String,dynamic>>.from(await c.from('post_collaborators').select('post_id,user_id,invited_by,status,created_at').or('user_id.eq.$uid,invited_by.eq.$uid').order('created_at', ascending:false).limit(120) as List);
    if (rows.isEmpty) return rows;
    final postIds = rows.map((e)=>(e['post_id']??'').toString()).where((e)=>e.isNotEmpty).toSet().toList();
    final peopleIds = <String>{};
    for (final r in rows) { peopleIds.add((r['user_id']??'').toString()); peopleIds.add((r['invited_by']??'').toString()); }
    peopleIds.remove('');
    final posts = postIds.isEmpty ? const <Map<String,dynamic>>[] : List<Map<String,dynamic>>.from(await c.from('posts').select('id,user_id,content,media_url,media_type,is_hidden').inFilter('id',postIds) as List);
    final people = peopleIds.isEmpty ? const <Map<String,dynamic>>[] : List<Map<String,dynamic>>.from(await c.from('profiles').select('id,display_name,username,avatar_url').inFilter('id',peopleIds.toList()) as List);
    final postMap={for(final p in posts)(p['id']??'').toString():p};
    final personMap={for(final p in people)(p['id']??'').toString():p};
    for(final r in rows){
      r['post']=postMap[(r['post_id']??'').toString()]??const <String,dynamic>{};
      final peerId=(r['invited_by']??'').toString()==uid?(r['user_id']??'').toString():(r['invited_by']??'').toString();
      r['peer']=personMap[peerId]??const <String,dynamic>{};
      r['direction']=(r['invited_by']??'').toString()==uid?'outgoing':'incoming';
    }
    return rows;
  }

  Future<void> setUserMuted(String userId,bool muted) async {
    if(uid.isEmpty||userId.isEmpty||uid==userId)return;
    if(muted){await c.from('user_mutes').upsert({'owner_id':uid,'muted_user_id':userId},onConflict:'owner_id,muted_user_id');}
    else{await c.from('user_mutes').delete().eq('owner_id',uid).eq('muted_user_id',userId);}
  }
}

final v23SocialRepositoryProvider = Provider((ref) {
  ref.watch(authScopeProvider);
  return V23SocialRepository();
});
final closeFriendsProvider = FutureProvider((ref) { ref.watch(authScopeProvider); return ref.read(v23SocialRepositoryProvider).closeFriends(); });
final collectionsProvider = FutureProvider((ref) { ref.watch(authScopeProvider); return ref.read(v23SocialRepositoryProvider).collections(); });
final followedEntitiesProvider = FutureProvider((ref) { ref.watch(authScopeProvider); return ref.read(v23SocialRepositoryProvider).followedEntities(); });
final creatorInsightsProvider = FutureProvider((ref) { ref.watch(authScopeProvider); return ref.read(v23SocialRepositoryProvider).insights(); });
final draftsProvider = FutureProvider((ref) { ref.watch(authScopeProvider); return ref.read(v23SocialRepositoryProvider).drafts(); });
final userHighlightsProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, id) => ref.read(v23SocialRepositoryProvider).highlights(id));
final highlightsProvider = FutureProvider((ref) { ref.watch(authScopeProvider); return ref.read(v23SocialRepositoryProvider).highlights(); });
final collaborationsProvider = FutureProvider((ref) { ref.watch(authScopeProvider); return ref.read(v23SocialRepositoryProvider).incomingCollaborations(); });
final collaborationOverviewProvider = FutureProvider((ref) { ref.watch(authScopeProvider); return ref.read(v23SocialRepositoryProvider).collaborationOverview(); });
