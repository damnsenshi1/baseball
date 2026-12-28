import '../../moderation/sanction_guard.dart';
import '../../moderation/report_service.dart';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/qa/qa_diagnostics.dart';
import '../../auth/data/account_switcher.dart';
import '../../../core/media/media_name.dart';

final socialRepositoryProvider = Provider<SocialRepository>(
  (ref) => SocialRepository(),
);

class ProfileStats {
  final int posts, followers, following;
  final bool followsMe;

  /// Takip ettiklerinden bu kişiyi takip edenler: ilk birkaçı ve toplam.
  final List<({String id, String name, String avatar})> mutual;
  final int mutualCount;
  const ProfileStats({this.posts = 0, this.followers = 0, this.following = 0, this.followsMe = false, this.mutual = const [], this.mutualCount = 0});
}

class SocialUser {
  final String id, username, displayName, avatarUrl, bio;
  final bool following;
  const SocialUser({
    required this.id,
    required this.username,
    required this.displayName,
    required this.avatarUrl,
    required this.bio,
    this.following = false,
  });
}

class AppNotification {
  final String id, type, actorId, actorName, actorAvatar, postId, message;
  final bool read;
  final DateTime? createdAt;
  const AppNotification({
    required this.id,
    required this.type,
    required this.actorId,
    required this.actorName,
    required this.actorAvatar,
    required this.postId,
    required this.message,
    required this.read,
    this.createdAt,
  });
}

class CommentItem {
  final String id, userId, author, username, avatarUrl, body, parentId, mediaUrl, mediaType;
  final int likeCount;
  final bool likedByMe;
  final DateTime? createdAt;
  const CommentItem({
    required this.id,
    required this.userId,
    required this.author,
    required this.username,
    required this.avatarUrl,
    required this.body,
    this.parentId = '',
    this.mediaUrl = '',
    this.mediaType = 'text',
    this.likeCount = 0,
    this.likedByMe = false,
    this.createdAt,
    this.hidden = false,
  });

  /// Süzgeçte takıldı ya da kısıtlı birinden; yalnızca yazan ve gönderi sahibi görür.
  final bool hidden;

  CommentItem withLike(bool liked, int count) => CommentItem(
        id: id, userId: userId, author: author, username: username, avatarUrl: avatarUrl, body: body,
        parentId: parentId, mediaUrl: mediaUrl, mediaType: mediaType, likeCount: count, likedByMe: liked, createdAt: createdAt, hidden: hidden,
      );
}

class SocialRepository {
  final SupabaseClient _client = Supabase.instance.client;
  String get _userId {
    final u = _client.auth.currentUser;
    if (u == null) throw const AuthException('Kullanıcı oturumu bulunamadı.');
    return u.id;
  }

  Future<ProfileStats> getStats(String id) async {
    final r = Map<String, dynamic>.from(await _client.rpc('profile_stats', params: {'p_user': id}) as Map);
    int n(String k) => (r[k] as num?)?.toInt() ?? 0;
    return ProfileStats(
      posts: n('posts'), followers: n('followers'), following: n('following'), followsMe: r['follows_me'] == true, mutualCount: n('mutual_count'),
      mutual: [for (final x in (r['mutual'] as List?) ?? const []) (id: '${x['id']}', name: '${x['name'] ?? ''}', avatar: '${x['avatar'] ?? ''}')], //
    );
  }

  Future<void> approveComment(String id) => _client.rpc('approve_comment', params: {'p_id': id});
  Future<ProfileStats> getMyStats() => getStats(_userId);
  Future<Set<String>> getMyBookmarks() async {
    final rows = await _client
        .from('post_bookmarks')
        .select('post_id')
        .eq('user_id', _userId);
    return (rows as List).map((e) => e['post_id'].toString()).toSet();
  }

  Future<void> toggleBookmark(String postId, bool bookmarked) async {
    if (bookmarked) {
      await _client
          .from('post_bookmarks')
          .delete()
          .eq('user_id', _userId)
          .eq('post_id', postId);
    } else {
      await _client.from('post_bookmarks').upsert({'user_id': _userId, 'post_id': postId}, onConflict: 'user_id,post_id', ignoreDuplicates: true);
    }
  }

  Future<bool> isFollowing(String id) async =>
      await _client
          .from('follows')
          .select('follower_id')
          .eq('follower_id', _userId)
          .eq('following_id', id)
          .maybeSingle() !=
      null;
  Future<String> followState(String id) async {
    if(await isFollowing(id)) return 'following';
    try {
      final r=await _client.from('follow_requests').select('status').eq('requester_id',_userId).eq('target_id',id).eq('status','pending').maybeSingle();
      if(r!=null)return 'requested';
    } catch (_) {}
    return 'none';
  }

  Future<String> requestFollow(String id) async {
    if(id==_userId)return 'none';
    final result=await _client.rpc('request_follow_v10',params:{'p_target':id});
    final state=(result??'none').toString();
    return state;
  }

  Future<void> cancelFollowRequest(String id)=>_client.from('follow_requests').delete().eq('requester_id',_userId).eq('target_id',id).eq('status','pending');
  Future<List<Map<String,dynamic>>> pendingFollowRequests() async {
    final rows=List<Map<String,dynamic>>.from(await _client.from('follow_requests').select('id,requester_id,created_at').eq('target_id',_userId).eq('status','pending').order('created_at',ascending:false) as List);
    if(rows.isEmpty)return rows;
    final ids=rows.map((e)=>e['requester_id'].toString()).toSet().toList();
    final profiles=List<Map<String,dynamic>>.from(await _client.from('profiles').select('id,display_name,username,avatar_url').inFilter('id',ids) as List);
    final byId={for(final p in profiles)p['id'].toString():p};
    return rows.map((r)=>{...r,...(byId[r['requester_id'].toString()]??const <String,dynamic>{})}).toList();
  }
  Future<bool> hasIncomingFollowRequest(String requester) async {
    final row = await _client.from('follow_requests').select('requester_id')
        .eq('requester_id', requester).eq('target_id', _userId)
        .eq('status', 'pending').maybeSingle();
    return row != null;
  }

  Future<void> resolveFollowRequestFrom(String requester, bool accept) async {
    // Resolve by the two user UUIDs instead of the identity id. This avoids stale
    // notification ids and works regardless of the follow_requests id type.
    await _client.rpc('resolve_follow_request_by_user', params: {
      'p_requester': requester,
      'p_accept': accept,
    });
  }
  Future<bool> followsMe(String userId) async => (await _client.from('follows').select('follower_id').eq('follower_id', userId).eq('following_id', _userId)).isNotEmpty;

  Future<void> removeFollower(String followerId) async {
    if (followerId == _userId) return;
    await _client.from('follows').delete().eq('follower_id', followerId).eq('following_id', _userId);
  }

  Future<void> unfollow(String userId) async {
    await _client.from('follows').delete().eq('follower_id', _userId).eq('following_id', userId);
  }

  Future<void> toggleFollow(String id, bool following) async {
    if (id == _userId) return;
    if (following) {
      await _client
          .from('follows')
          .delete()
          .eq('follower_id', _userId)
          .eq('following_id', id);
    } else {
      await _client.from('follows').insert({'follower_id': _userId,'following_id': id});
    }
  }

  Future<List<SocialUser>> searchUsers(String query) async {
    // Virgül, ayraç ve yüzde işareti sorgunun yapısını bozar.
    final q = query.replaceAll(RegExp(r'[,()%*\\"@]'), ' ').trim();
    if (q.length < 2) return [];
    final rows = await _client
        .from('profiles')
        .select('id,username,display_name,avatar_url,bio')
        .or('username.ilike.%$q%,display_name.ilike.%$q%')
        .neq('id', _userId)
        .limit(30);
    return _hydrateUsers(List<Map<String, dynamic>>.from(rows as List));
  }

  /// Takip etmediğin sporcular; önce seninle aynı dalda olanlar, sonra yeniler.
  Future<List<SocialUser>> suggestions() async {
    final r = await Future.wait<dynamic>([
      _client.from('profiles').select('main_sport').eq('id', _userId).maybeSingle(),
      _client.from('profiles').select('id,username,display_name,avatar_url,bio,main_sport').neq('id', _userId).not('username', 'is', null).order('created_at', ascending: false).limit(60),
    ]);
    final sport = '${(r[0] as Map?)?['main_sport'] ?? ''}';
    final rows = List<Map<String, dynamic>>.from(r[1] as List);
    bool same(Map<String, dynamic> x) => sport.isNotEmpty && x['main_sport'] == sport;
    final list = await _hydrateUsers([...rows.where(same), ...rows.where((x) => !same(x))]);
    return [for (final u in list) if (!u.following) u].take(12).toList();
  }

  /// Son paylaşımlarda en çok geçen etiketler.
  Future<List<String>> popularTags() async {
    final rows = await _client.from('post_tags').select('tag').order('created_at', ascending: false).limit(300);
    final n = <String, int>{};
    for (final r in rows) {
      final t = '${r['tag']}'.trim();
      if (t.isNotEmpty) n[t] = (n[t] ?? 0) + 1;
    }
    return (n.keys.toList()..sort((a, b) => n[b]!.compareTo(n[a]!))).take(10).toList();
  }

  Future<List<SocialUser>> followers(String id) async {
    final r = await _client
        .from('follows')
        .select('follower_id')
        .eq('following_id', id)
        .limit(200);
    return _usersByIds(
      (r as List).map((e) => e['follower_id'].toString()).toList(),
    );
  }

  Future<List<SocialUser>> following(String id) async {
    final r = await _client
        .from('follows')
        .select('following_id')
        .eq('follower_id', id)
        .limit(200);
    return _usersByIds(
      (r as List).map((e) => e['following_id'].toString()).toList(),
    );
  }

  Future<List<SocialUser>> _usersByIds(List<String> ids) async {
    if (ids.isEmpty) return [];
    final rows = await _client
        .from('profiles')
        .select('id,username,display_name,avatar_url,bio')
        .inFilter('id', ids);
    return _hydrateUsers(List<Map<String, dynamic>>.from(rows as List));
  }

  Future<List<SocialUser>> _hydrateUsers(
    List<Map<String, dynamic>> rows,
  ) async {
    if (rows.isEmpty) return [];
    final f = await _client
        .from('follows')
        .select('following_id')
        .eq('follower_id', _userId);
    final set = (f as List).map((e) => e['following_id'].toString()).toSet();
    return rows
        .map(
          (p) => SocialUser(
            id: p['id'].toString(),
            username: (p['username'] ?? '').toString(),
            displayName:
                (p['display_name'] ?? p['username'] ?? 'BASEBALL kullanıcısı')
                    .toString(),
            avatarUrl: (p['avatar_url'] ?? '').toString(),
            bio: (p['bio'] ?? '').toString(),
            following: set.contains(p['id'].toString()),
          ),
        )
        .toList();
  }

  Future<List<AppNotification>> notifications() async {
    final rows = await _client.from('notifications').select('id,type,actor_id,post_id,message,is_read,created_at').eq('user_id', _userId).order('created_at', ascending: false).limit(200);
    final raw=List<Map<String,dynamic>>.from(rows as List);
    // DM/chat bildirimleri genel Bildirim Merkezi'ne karışmaz; mesaj rozeti
    // doğrudan direct_messages tablosundan yönetilir.
    bool isMessageNotification(Map<String,dynamic> n){
      final t=(n['type']??'').toString().toLowerCase();
      return t.contains('direct_message') || t=='message' || t=='dm' || t=='chat' || t=='new_message';
    }
    final visibleRaw=raw.where((n)=>!isMessageNotification(n)).toList();
    // Aynı aktör + aynı olay + aynı post için yalnızca en yeni bildirimi göster.
    final seen=<String>{}; final list=<Map<String,dynamic>>[];
    for(final n in visibleRaw){final key='${n['type']}|${n['actor_id']}|${n['post_id']??''}';if(seen.add(key))list.add(n);}
    final ids=list.map((e)=>(e['actor_id']??'').toString()).where((e)=>e.isNotEmpty).toSet().toList();
    Map<String,Map<String,dynamic>> profiles={};
    if(ids.isNotEmpty){final ps=await _client.from('profiles').select('id,display_name,username,avatar_url').inFilter('id',ids);profiles={for(final p in List<Map<String,dynamic>>.from(ps as List))p['id'].toString():p};}
    return list.map((n){final p=profiles[(n['actor_id']??'').toString()]??{};return AppNotification(id:n['id'].toString(),type:(n['type']??'').toString(),actorId:(n['actor_id']??'').toString(),actorName:(p['display_name']??p['username']??'Bir kullanıcı').toString(),actorAvatar:(p['avatar_url']??'').toString(),postId:(n['post_id']??'').toString(),message:(n['message']??'').toString(),read:n['is_read']==true,createdAt:DateTime.tryParse((n['created_at']??'').toString()));}).toList();
  }

  Future<void> markNotificationRead(String notificationId) async {
    await _client
        .from('notifications')
        .update({'is_read': true})
        .eq('id', notificationId)
        .eq('user_id', _userId);
  }

  Future<void> markAllRead() async {
    await _client
        .from('notifications')
        .update({'is_read': true})
        .eq('user_id', _userId)
        .eq('is_read', false);
  }
  Future<void> clearNotifications() =>
      _client.from('notifications').delete().eq('user_id', _userId);

  Future<List<CommentItem>> getComments(String postId) async {
    final rows = List<Map<String, dynamic>>.from(
      await _client
              .from('comments')
              .select('id,user_id,content,parent_id,media_url,media_type,created_at,hidden_reason')
              .eq('post_id', postId)
              .order('created_at')
          as List,
    );
    if (rows.isEmpty) return [];
    final ids = rows.map((e) => e['user_id'].toString()).toSet().toList();
    final ps = List<Map<String, dynamic>>.from(
      await _client
              .from('profiles')
              .select('id,display_name,username,avatar_url')
              .inFilter('id', ids)
          as List,
    );
    final map = {for (final p in ps) p['id'].toString(): p};
    final commentIds=rows.map((e)=>e['id'].toString()).toList();
    final likes=commentIds.isEmpty?const <dynamic>[]:await _client.from('comment_likes').select('comment_id,user_id').inFilter('comment_id',commentIds);
    final likeRows=List<Map<String,dynamic>>.from(likes);
    final counts=<String,int>{}; final mine=<String>{};
    for(final l in likeRows){final id=l['comment_id'].toString();counts[id]=(counts[id]??0)+1;if(l['user_id'].toString()==_userId)mine.add(id);}
    return rows.map((r) {
      final p = map[r['user_id'].toString()] ?? {};
      final cid=r['id'].toString();
      return CommentItem(
        id: r['id'].toString(),
        userId: r['user_id'].toString(),
        author: (p['display_name'] ?? p['username'] ?? 'BASEBALL kullanıcısı')
            .toString(),
        username: (p['username'] ?? '').toString(),
        avatarUrl: (p['avatar_url'] ?? '').toString(),
        body: (r['content'] ?? '').toString(),
        parentId: (r['parent_id'] ?? '').toString(),
        mediaUrl: (r['media_url'] ?? '').toString(),
        mediaType: (r['media_type'] ?? 'text').toString(),
        likeCount: counts[cid]??0,
        likedByMe: mine.contains(cid),
        hidden: r['hidden_reason'] != null,
        createdAt: DateTime.tryParse((r['created_at'] ?? '').toString()),
      );
    }).toList();
  }

  Future<void> addComment(String postId, String text,{String parentId='',Uint8List? media,String mediaExt='jpg',String mediaType='image'}) async {
    await SanctionGuard(_client).ensureCanWrite();
    final v = text.trim();
    if (v.isEmpty && media==null) return;
    String mediaUrl='';
    if(media!=null){final path='$_userId/comments/${mediaName()}.${mediaExt.replaceAll('.','')}';await _client.storage.from('post-media').uploadBinary(path,media,fileOptions:const FileOptions(upsert:false));mediaUrl=_client.storage.from('post-media').getPublicUrl(path);}
    final r = await _client
        .from('comments')
        .insert({'post_id': postId, 'user_id': _userId, 'content': v, if(parentId.isNotEmpty)'parent_id':parentId,if(mediaUrl.isNotEmpty)'media_url':mediaUrl,'media_type':mediaUrl.isEmpty?'text':mediaType})
        .select('id')
        .single();
    // Yorum kaydedildi; puan yazılamazsa yorum başarısız sayılmaz.
    try {
      await _client.rpc('award_activity', params: {'activity': 'comment', 'event_key': 'comment:${r['id']}'});
    } catch (e) {
      QaDiagnostics.record(e, kind: 'award_activity', context: 'comment');
    }
    await notifyMentions(v,postId:postId);
  }


  Future<void> toggleCommentLike(String commentId,bool liked) async {
    if(liked){await _client.from('comment_likes').delete().eq('comment_id',commentId).eq('user_id',_userId);}else{await _client.from('comment_likes').upsert({'comment_id':commentId,'user_id':_userId},onConflict:'comment_id,user_id',ignoreDuplicates:true);}
  }

  Future<bool> reportComment(String commentId, {String reason = 'Yorum bildirimi', String details = ''}) async {
    Map<String,dynamic>? snapshot;
    try {
      final row=await _client.from('comments').select('id,user_id,content,post_id').eq('id',commentId).maybeSingle();
      if(row!=null)snapshot=Map<String,dynamic>.from(row);
    } catch (_) {}
    final id=await ReportService(_client).submit(targetType:'comment',targetId:commentId,reason:reason,details:details,snapshot:snapshot);
    return id!=null;
  }

  Future<void> updateComment(String id,String text) async {
    final v=text.trim(); if(v.isEmpty)return;
    await _client.from('comments').update({'content':v}).eq('id',id).eq('user_id',_userId);
  }

  /// Kendi yorumunu ya da kendi gönderisine yazılan yorumu siler.
  Future<void> deleteComment(String id) => _client.from('comments').delete().eq('id', id);

  Future<void> notifyMentions(String text,{String postId=''}) async {
    final names=RegExp(r'@([A-Za-z0-9_.]{1,32})').allMatches(text).map((m)=>m.group(1)!).toSet();
    if(names.isEmpty)return;
    try{
      await _client.rpc('send_mention_notifications',params:{
        'p_usernames':names.toList(),
        'p_type':'comment_mention',
        'p_post_id':postId.isEmpty?null:postId,
        'p_message':'senden bir yorumda bahsetti',
      });
    }catch(_){/* Etiket bildirimi gitmese de yorum yerinde kalır. */}
  }
  Future<void> unblockUser(String userId) => _client.from('blocks').delete().eq('blocker_id', _userId).eq('blocked_id', userId);

  Future<void> blockUser(String userId) async {
    if (userId == _userId) return;
    await _client.from('blocks').upsert({'blocker_id': _userId, 'blocked_id': userId}, onConflict: 'blocker_id,blocked_id');
    await _client.from('follows').delete().eq('follower_id', _userId).eq('following_id', userId);
    await _client.from('follows').delete().eq('follower_id', userId).eq('following_id', _userId);
  }
}

final profileStatsProvider = FutureProvider<ProfileStats>((ref) {
  ref.watch(authScopeProvider);
  return ref.read(socialRepositoryProvider).getMyStats();
});
final bookmarksProvider = FutureProvider<Set<String>>((ref) {
  ref.watch(authScopeProvider);
  return ref.read(socialRepositoryProvider).getMyBookmarks();
});
/// Bildirim tablosu değişince yenilenir; bağlantı koparsa liste yerinde kalır.
final notificationsProvider = FutureProvider<List<AppNotification>>((ref) async {
  ref.watch(authScopeProvider);
  final client = Supabase.instance.client;
  final uid = client.auth.currentUser?.id;
  if (uid == null) return const [];
  final channel = client
      .channel('notifications_${uid}_${identityHashCode(ref)}')
      .onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'notifications',
        filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'user_id', value: uid),
        callback: (_) => ref.invalidateSelf(),
      )
      .subscribe((_, __) {});
  ref.onDispose(() => client.removeChannel(channel));
  return ref.read(socialRepositoryProvider).notifications();
});
