import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../auth/data/account_switcher.dart';
import '../moderation/report_service.dart';
import '../moderation/sanction_guard.dart';
import '../../core/media/media_name.dart';
import '../../core/music/music_service.dart';

class Story {
  const Story({
    required this.id, required this.userId, required this.authorName, required this.createdAt,
    this.imageUrl = '', this.text = '', this.closeFriendsOnly = false, this.matchTag = '', this.locationLabel = '', this.musicLabel = '',
    this.mediaType = 'image', this.audioUrl = '', this.audioTitle = '', this.audioMeta = const {}, this.authorAvatarUrl = '', this.avatarFrame = '',
    this.editorOverlays = const [], this.mediaScale = 1, this.mediaX = 0, this.mediaY = 0,
  });
  final String id, userId, authorName, imageUrl, text, matchTag, locationLabel, musicLabel, mediaType, audioUrl, audioTitle, authorAvatarUrl, avatarFrame;
  final DateTime createdAt;
  final bool closeFriendsOnly;
  final List<Map<String, dynamic>> editorOverlays;
  final double mediaScale, mediaX, mediaY;
  final Map<String, dynamic> audioMeta;
  MusicTrack? get song => MusicTrack.read(audioUrl, audioTitle, audioMeta);

  bool get isVideo => mediaType == 'video';
  bool get expired => DateTime.now().toUtc().isAfter(createdAt.toUtc().add(const Duration(hours: 24)));

  factory Story.fromRow(Map<String, dynamic> j, Map<String, dynamic> p) {
    String s(Map<String, dynamic> m, String k) => (m[k] ?? '').toString().trim();
    double d(String k, double f) => (j[k] as num?)?.toDouble() ?? f;
    final name = s(p, 'display_name');
    return Story(
      id: s(j, 'id'),
      userId: s(j, 'user_id'),
      authorName: name.isNotEmpty ? name : (s(p, 'username').isNotEmpty ? s(p, 'username') : 'BASEBALL üyesi'),
      createdAt: DateTime.tryParse(s(j, 'created_at')) ?? DateTime.now(),
      imageUrl: s(j, 'media_url'),
      text: s(j, 'caption'),
      closeFriendsOnly: s(j, 'visibility') == 'close_friends',
      matchTag: s(j, 'match_external_id'),
      locationLabel: s(j, 'location_label'),
      musicLabel: s(j, 'music_label'),
      mediaType: s(j, 'media_type').isEmpty ? 'image' : s(j, 'media_type'),
      audioUrl: s(j, 'audio_url'),
      audioTitle: s(j, 'audio_title'),
      audioMeta: j['audio_meta'] is Map ? Map<String, dynamic>.from(j['audio_meta'] as Map) : const {},
      authorAvatarUrl: s(p, 'avatar_url'),
      avatarFrame: s(p, 'avatar_frame'),
      editorOverlays: [for (final o in (j['editor_overlays'] as List?) ?? const []) if (o is Map) Map<String, dynamic>.from(o)],
      mediaScale: d('media_scale', 1),
      mediaX: d('media_x', 0),
      mediaY: d('media_y', 0),
    );
  }
}

class StoriesRepository {
  final SupabaseClient _client = Supabase.instance.client;
  String? get _uid => _client.auth.currentUser?.id;

  static const columns = 'id,user_id,media_url,caption,visibility,match_external_id,location_label,music_label,media_type,audio_url,audio_title,audio_meta,editor_overlays,media_scale,media_x,media_y,created_at,expires_at';

  /// Kendi hikâyelerin ve takip ettiklerininki, son 24 saat.
  Future<List<Story>> fetch() async {
    final uid = _uid;
    if (uid == null) return const [];
    final r = await Future.wait([
      _client.from('follows').select('following_id').eq('follower_id', uid),
      _client.from('story_mutes').select('muted_user_id').eq('user_id', uid),
    ]);
    final muted = {for (final e in r[1]) e['muted_user_id'].toString()};
    final visible = {uid, for (final e in r[0]) if (!muted.contains(e['following_id'].toString())) e['following_id'].toString()};
    return of(visible.toList());
  }

  /// Verilen kişilerin görebildiğin güncel hikâyeleri.
  Future<List<Story>> of(List<String> users) async {
    final rows = await _client.from('stories').select(columns).inFilter('user_id', users).gt('expires_at', DateTime.now().toUtc().toIso8601String()).order('created_at').limit(300);
    if (rows.isEmpty) return const [];
    final ids = {for (final e in rows) e['user_id'].toString()}.toList();
    final people = await _client.from('profiles').select('id,display_name,username,avatar_url,avatar_frame').inFilter('id', ids);
    final by = {for (final p in people) p['id'].toString(): p};
    return [for (final j in rows) Story.fromRow(j, by[j['user_id'].toString()] ?? const {})];
  }

  Future<void> create({
    String text = '', String imageUrl = '', Uint8List? imageBytes, String imageExtension = 'jpg', bool closeFriendsOnly = false, String matchTag = '', String locationLabel = '',
    String musicLabel = '', String mediaType = 'image', String audioUrl = '', String audioTitle = '', Map<String, dynamic>? audioMeta, List<Map<String, dynamic>> editorOverlays = const [],
    double mediaScale = 1, double mediaX = 0, double mediaY = 0,
  }) async {
    final uid = _uid;
    if (uid == null) throw const AuthException('Oturum yok');
    await SanctionGuard(_client).ensureCanWrite();
    var url = imageUrl;
    if (imageBytes != null) {
      final ext = imageExtension.replaceAll('.', '').toLowerCase();
      final path = '$uid/stories/${mediaName()}.$ext';
      final type = switch (ext) { 'png' => 'image/png', 'webp' => 'image/webp', 'gif' => 'image/gif', _ => 'image/jpeg' };
      await _client.storage.from('post-media').uploadBinary(path, imageBytes, fileOptions: FileOptions(upsert: false, contentType: type));
      url = _client.storage.from('post-media').getPublicUrl(path);
    }
    String? or(String v) => v.trim().isEmpty ? null : v.trim();
    await _client.from('stories').insert({
      'user_id': uid, 'media_url': url, 'caption': text.trim(), 'visibility': closeFriendsOnly ? 'close_friends' : 'followers', 'match_external_id': or(matchTag),
      'location_label': or(locationLabel), 'music_label': or(musicLabel), 'media_type': mediaType, 'audio_url': or(audioUrl), 'audio_title': or(audioTitle), if (audioUrl.isNotEmpty) 'audio_meta': audioMeta,
      'editor_overlays': editorOverlays, 'media_scale': mediaScale.clamp(.25, 4.5), 'media_x': mediaX.clamp(-1, 1), 'media_y': mediaY.clamp(-1, 1),
    });
    final names = {for (final m in RegExp(r'@([A-Za-z0-9_.]{1,32})').allMatches(text)) m[1]!.toLowerCase()};
    if (names.isNotEmpty) {
      try {
        await _client.rpc('send_mention_notifications', params: {'p_usernames': names.toList(), 'p_type': 'story_mention', 'p_post_id': null, 'p_message': 'seni bir hikâyede etiketledi'});
      } catch (_) {
        // Hikâye paylaşıldı; etiket bildirimi gitmese de geri alınmaz.
      }
    }
  }

  Future<void> markViewed(String storyId, {String ownerId = ''}) async {
    final uid = _uid;
    if (uid == null || storyId.isEmpty || ownerId == uid) return;
    try {
      await _client.from('story_views').upsert({'story_id': storyId, 'viewer_id': uid}, onConflict: 'story_id,viewer_id');
    } catch (_) {
      // Görüldü bilgisi izlemeyi durdurmaz.
    }
  }

  Future<Set<String>> _mine(String table, String column) async {
    final uid = _uid;
    if (uid == null) return {};
    try {
      final rows = await _client.from(table).select('story_id').eq(column, uid).order('created_at', ascending: false).limit(1000);
      return {for (final e in rows) e['story_id'].toString()};
    } catch (_) {
      return {};
    }
  }

  Future<Set<String>> viewedStoryIds() => _mine('story_views', 'viewer_id');
  Future<Set<String>> likedStoryIds() => _mine('story_likes', 'user_id');

  Future<void> setLiked(String storyId, bool liked) async {
    final uid = _uid;
    if (uid == null) return;
    liked
        ? await _client.from('story_likes').upsert({'story_id': storyId, 'user_id': uid}, onConflict: 'story_id,user_id', ignoreDuplicates: true)
        : await _client.from('story_likes').delete().eq('story_id', storyId).eq('user_id', uid);
  }

  /// Hikâyeni görenler; beğenenler en üstte.
  Future<List<Map<String, dynamic>>> viewers(String storyId) async {
    final uid = _uid;
    if (uid == null) return const [];
    final r = await Future.wait([
      _client.from('story_views').select('viewer_id,created_at').eq('story_id', storyId).order('created_at', ascending: false),
      _client.from('story_likes').select('user_id').eq('story_id', storyId),
    ]);
    final liked = {for (final e in r[1]) e['user_id'].toString()};
    final ids = {for (final e in r[0]) e['viewer_id'].toString(), ...liked}..remove(uid);
    if (ids.isEmpty) return const [];
    final people = await _client.from('profiles').select('id,display_name,username,avatar_url').inFilter('id', ids.toList());
    final by = {for (final p in people) p['id'].toString(): p};
    final sorted = [...ids.where(liked.contains), ...ids.where((x) => !liked.contains(x))];
    return [for (final id in sorted) if (by[id] != null) {...by[id]!, 'liked': liked.contains(id)}];
  }

  Future<void> deleteOwn(String storyId) async {
    final uid = _uid;
    if (uid != null) await _client.from('stories').delete().eq('id', storyId).eq('user_id', uid);
  }

  Future<void> muteUser(String userId) async {
    final uid = _uid;
    if (uid != null && uid != userId) await _client.from('story_mutes').upsert({'user_id': uid, 'muted_user_id': userId}, onConflict: 'user_id,muted_user_id');
  }

  Future<bool> report(String storyId) async {
    if (_uid == null) return false;
    Map<String, dynamic>? snapshot;
    try {
      snapshot = await _client.from('stories').select('id,user_id,caption,media_url,media_type').eq('id', storyId).maybeSingle();
    } catch (_) {}
    return await ReportService(_client).submit(targetType: 'story', targetId: storyId, reason: 'Hikâye bildirimi', snapshot: snapshot) != null;
  }
}

final storiesRepositoryProvider = Provider<StoriesRepository>((ref) => StoriesRepository());
final storiesProvider = FutureProvider<List<Story>>((ref) {
  ref.watch(authScopeProvider);
  return ref.read(storiesRepositoryProvider).fetch();
});
final viewedStoryIdsProvider = FutureProvider<Set<String>>((ref) {
  ref.watch(authScopeProvider);
  return ref.read(storiesRepositoryProvider).viewedStoryIds();
});
final likedStoryIdsProvider = FutureProvider<Set<String>>((ref) {
  ref.watch(authScopeProvider);
  return ref.read(storiesRepositoryProvider).likedStoryIds();
});

/// Bir kişinin güncel hikâyeleri (profil halkası).
final userStoriesProvider = FutureProvider.autoDispose.family<List<Story>, String>((ref, id) => ref.read(storiesRepositoryProvider).of([id]));

/// Hikâyeleri kişiye göre toplar: önce görülmemişler.
List<List<Story>> groupStories(List<Story> all, Set<String> viewed, {String? except}) {
  final by = <String, List<Story>>{};
  for (final s in all) {
    if (s.userId != except) (by[s.userId] ??= []).add(s);
  }
  for (final g in by.values) {
    g.sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }
  bool seen(List<Story> g) => g.every((s) => viewed.contains(s.id));
  return by.values.toList()
    ..sort((a, b) {
      final sa = seen(a), sb = seen(b);
      return sa != sb ? (sa ? 1 : -1) : b.last.createdAt.compareTo(a.last.createdAt);
    });
}
