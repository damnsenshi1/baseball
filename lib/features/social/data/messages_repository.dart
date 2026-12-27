import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/data/account_switcher.dart';
import '../../../core/session/user_prefs.dart';
import '../../../core/media/media_name.dart';

final messagesRepositoryProvider = Provider<MessagesRepository>((ref) => MessagesRepository());
final conversationsProvider = FutureProvider<List<ConversationPreview>>((ref) {
  ref.watch(authScopeProvider);
  ref.watch(dmChangesProvider);
  return ref.read(messagesRepositoryProvider).conversations();
});
/// Henüz kabul etmediğin kişiler. Mesajları "Mesaj istekleri" bölümünde durur.
final dmRequestsProvider = FutureProvider<Set<String>>((ref) async {
  ref.watch(authScopeProvider);
  ref.watch(dmChangesProvider);
  return ref.read(messagesRepositoryProvider).requests();
});
final archivedConversationsProvider = FutureProvider<Set<String>>((ref) async {
  ref.watch(authScopeProvider);
  return ((await UserPrefs.getStringList('dm_archived')) ?? const <String>[]).toSet();
});

class ConversationPreview {
  const ConversationPreview({
    required this.userId,
    required this.displayName,
    required this.username,
    required this.avatarUrl,
    required this.lastMessage,
    this.updatedAt,
    this.unread = 0,
  });

  final String userId, displayName, username, avatarUrl, lastMessage;
  final DateTime? updatedAt;
  final int unread;
}

class DirectMessage {
  const DirectMessage({
    required this.id,
    required this.senderId,
    required this.receiverId,
    required this.body,
    this.mediaUrl = '',
    this.mediaType = 'text',
    this.durationMs = 0,
    this.replyToId = '',
    this.createdAt,
    this.read = false,
  });

  final String id, senderId, receiverId, body, mediaUrl, mediaType, replyToId;
  final int durationMs;
  final DateTime? createdAt;
  final bool read;
}

class ThreadData {
  const ThreadData({required this.messages, required this.reactions});
  final List<DirectMessage> messages;
  final Map<String, List<MessageReaction>> reactions;
}

class MessageReaction {
  const MessageReaction({required this.rowId, required this.senderId, required this.emoji});
  final String rowId, senderId, emoji;
}

class MessagesRepository {
  final SupabaseClient _c = Supabase.instance.client;
  String get uid => _c.auth.currentUser!.id;

  static const _reactPrefix = '::react::';
  static const _replyPrefix = '::reply::';
  static const _archiveKey = 'dm_archived';
  static const _hiddenKey = 'dm_hidden_v2';

  static bool _isQaBody(String body) =>
      body.startsWith('[QA NEWS DM ') ||
      body.startsWith('[BASEBALL_QA_') ||
      body.startsWith('QA-E2E-');

  Future<Map<String, int>> _hiddenConversations() async {
    final rows = await UserPrefs.getStringList(_hiddenKey) ?? const <String>[];
    final out = <String, int>{};
    for (final row in rows) {
      final i = row.lastIndexOf('|');
      if (i <= 0) continue;
      final id = row.substring(0, i);
      final ts = int.tryParse(row.substring(i + 1));
      if (id.isNotEmpty && ts != null) out[id] = ts;
    }
    return out;
  }

  Future<void> _saveHidden(Map<String, int> values) => UserPrefs.setStringList(
        _hiddenKey,
        values.entries.map((e) => '${e.key}|${e.value}').toList(),
      );

  /// Per-user conversation cutoff. Messages at/before this timestamp are hidden
  /// from this user's inbox/thread, so opening a "new" chat never resurrects
  /// the cleared history. Backend state is preferred; SharedPreferences is a
  /// resilient local fallback until the final migration is applied.
  Future<Map<String, int>> _conversationCutoffs() async {
    final out = await _hiddenConversations();
    try {
      final rows = await _c
          .from('dm_conversation_state')
          .select('peer_id,cleared_at')
          .eq('user_id', uid);
      for (final row in List<Map<String, dynamic>>.from(rows)) {
        final peer = (row['peer_id'] ?? '').toString();
        final at = DateTime.tryParse((row['cleared_at'] ?? '').toString());
        if (peer.isEmpty || at == null) continue;
        final ms = at.millisecondsSinceEpoch;
        if (ms > (out[peer] ?? 0)) out[peer] = ms;
      }
    } catch (_) {
      // Backend migration henüz yoksa local cutoff aynı UX'i korur.
    }
    return out;
  }

  Future<Set<String>> requests() async => {for (final x in (await _c.rpc('my_dm_requests') as List?) ?? const []) x is Map ? '${x.values.first}' : '$x'};

  Future<void> accept(String other) => _c.from('dm_accepted').upsert({'user_id': uid, 'peer_id': other}, onConflict: 'user_id,peer_id', ignoreDuplicates: true);

  Future<List<ConversationPreview>> conversations() async {
    final rows = List<Map<String, dynamic>>.from(
      await _c
          .from('direct_messages')
          .select('sender_id,receiver_id,body,media_url,media_type,duration_ms,is_read,created_at')
          .or('sender_id.eq.$uid,receiver_id.eq.$uid')
          .order('created_at', ascending: false)
          .limit(500),
    );

    final ids = <String>{};
    for (final r in rows) {
      final other = (r['sender_id'] == uid ? r['receiver_id'] : r['sender_id']).toString();
      if (other.isNotEmpty && other != uid) ids.add(other);
    }
    if (ids.isEmpty) return const [];

    final ps = List<Map<String, dynamic>>.from(
      await _c
          .from('profiles')
          .select('id,display_name,username,avatar_url')
          .inFilter('id', ids.toList()),
    );
    final pm = {for (final p in ps) p['id'].toString(): p};
    final hidden = await _conversationCutoffs();
    final seen = <String>{};
    final out = <ConversationPreview>[];

    for (final r in rows) {
      final rawBody = (r['body'] ?? '').toString();
      if (rawBody.startsWith(_reactPrefix) || _isQaBody(rawBody)) continue;

      final other = (r['sender_id'] == uid ? r['receiver_id'] : r['sender_id']).toString();
      if (other.isEmpty || other == uid) continue;

      final updatedAt = DateTime.tryParse((r['created_at'] ?? '').toString());
      final hiddenAt = hidden[other];
      final lastMs = updatedAt?.millisecondsSinceEpoch ?? 0;
      if (hiddenAt != null && lastMs <= hiddenAt) continue;
      if (!seen.add(other)) continue;

      final p = pm[other] ?? const <String, dynamic>{};
      final unread = rows.where((x) {
        final body = (x['body'] ?? '').toString();
        final created = DateTime.tryParse((x['created_at'] ?? '').toString());
        final createdMs = created?.millisecondsSinceEpoch ?? 0;
        return x['sender_id'].toString() == other &&
            x['receiver_id'].toString() == uid &&
            x['is_read'] != true &&
            !_isQaBody(body) &&
            !body.startsWith(_reactPrefix) &&
            (hiddenAt == null || createdMs > hiddenAt);
      }).length;
      final display = _displayBody(rawBody);
      final mediaUrl = (r['media_url'] ?? '').toString();
      final mediaType = (r['media_type'] ?? 'image').toString();
      final fallback = mediaUrl.isNotEmpty
          ? (mediaType == 'audio'
              ? 'Sesli mesaj'
              : mediaType == 'video'
                  ? 'Video'
                  : 'Fotoğraf')
          : 'Yeni sohbet';

      out.add(
        ConversationPreview(
          userId: other,
          displayName: (p['display_name'] ?? p['username'] ?? 'Kullanıcı').toString(),
          username: (p['username'] ?? '').toString(),
          avatarUrl: (p['avatar_url'] ?? '').toString(),
          lastMessage: '${r['sender_id'] == uid ? 'Sen: ' : ''}${display.isEmpty ? fallback : display.contains('baseball://post/') ? 'Bir gönderi paylaştı' : display.replaceAll('\n', ' ')}',
          updatedAt: updatedAt,
          unread: unread,
        ),
      );
    }

    return out;
  }

  static String _displayBody(String body) {
    if (body.startsWith(_replyPrefix)) {
      final rest = body.substring(_replyPrefix.length);
      final i = rest.indexOf('::');
      if (i >= 0) return rest.substring(i + 2);
    }
    return body;
  }

  static const _mediaMarker = '/message-media/';
  static final Map<String, ({String url, DateTime until})> _signed = {};

  /// Mesaj dosyaları gizlidir; açmak için bir saatlik imzalı bağlantı alınır.
  /// Bağlantı saklanır ki sohbet her yenilendiğinde resimler baştan yüklenmesin.
  Future<Map<String, String>> _openMedia(Iterable<String> urls) async {
    final now = DateTime.now();
    final paths = {
      for (final u in urls)
        if (u.contains(_mediaMarker)) Uri.decodeFull(u.split(_mediaMarker).last.split('?').first),
    };
    final missing = paths.where((p) => _signed['$uid|$p']?.until.isAfter(now) != true).toList();
    if (missing.isNotEmpty) {
      final rows = await Future.wait(missing.map((p) async {
        try {
          return (p, await _c.storage.from('message-media').createSignedUrl(p, 3600));
        } on StorageException {
          return (p, ''); // Dosya silinmiş ya da henüz taşınmamış.
        }
      }));
      for (final (p, url) in rows) {
        if (url.isNotEmpty) _signed['$uid|$p'] = (url: url, until: now.add(const Duration(minutes: 50)));
      }
    }
    return {for (final p in paths) p: _signed['$uid|$p']?.url ?? ''};
  }

  Future<ThreadData> thread(String other, {bool markRead = true}) async {
    final rows = await _c
        .from('direct_messages')
        .select('id,sender_id,receiver_id,body,media_url,media_type,duration_ms,is_read,receipt,created_at')
        .or('and(sender_id.eq.$uid,receiver_id.eq.$other),and(sender_id.eq.$other,receiver_id.eq.$uid)')
        .order('created_at', ascending: false)
        .limit(400);
    rows.sort((a, b) => '${a['created_at']}'.compareTo('${b['created_at']}'));

    if (markRead && rows.any((r) => r['receiver_id'] == uid && r['is_read'] != true)) await markThreadRead(other);
    final cutoffs = await _conversationCutoffs();
    final cutoff = cutoffs[other];
    final msgs = <DirectMessage>[];
    final media = await _openMedia([for (final r in rows) (r['media_url'] ?? '').toString()]);
    String open(String url) {
      if (!url.contains(_mediaMarker)) return url;
      final signed = media[Uri.decodeFull(url.split(_mediaMarker).last.split('?').first)] ?? '';
      return signed.isEmpty ? url : signed;
    }
    final reactions = <String, List<MessageReaction>>{};

    for (final r in List<Map<String, dynamic>>.from(rows)) {
      final createdAt = DateTime.tryParse((r['created_at'] ?? '').toString());
      if (cutoff != null && (createdAt?.millisecondsSinceEpoch ?? 0) <= cutoff) continue;
      final body = (r['body'] ?? '').toString();
      if (_isQaBody(body)) continue;
      if (body.startsWith(_reactPrefix)) {
        final rest = body.substring(_reactPrefix.length);
        final i = rest.indexOf('::');
        if (i > 0) {
          final target = rest.substring(0, i);
          final emoji = rest.substring(i + 2);
          (reactions[target] ??= []).add(
            MessageReaction(
              rowId: r['id'].toString(),
              senderId: r['sender_id'].toString(),
              emoji: emoji,
            ),
          );
        }
        continue;
      }

      String replyTo = '', text = body;
      if (body.startsWith(_replyPrefix)) {
        final rest = body.substring(_replyPrefix.length);
        final i = rest.indexOf('::');
        if (i > 0) {
          replyTo = rest.substring(0, i);
          text = rest.substring(i + 2);
        }
      }
      msgs.add(
        DirectMessage(
          id: r['id'].toString(),
          senderId: r['sender_id'].toString(),
          receiverId: r['receiver_id'].toString(),
          body: text,
          replyToId: replyTo,
          mediaUrl: open((r['media_url'] ?? '').toString()),
          mediaType: (r['media_type'] ?? 'text').toString(),
          durationMs: (r['duration_ms'] as num?)?.toInt() ?? 0,
          read: r['receipt'] == true,
          createdAt: createdAt,
        ),
      );
    }
    return ThreadData(messages: msgs, reactions: reactions);
  }

  Future<void> markThreadRead(String other) => _c
      .from('direct_messages')
      .update({'is_read': true})
      .eq('sender_id', other)
      .eq('receiver_id', uid)
      .eq('is_read', false);

  Future<void> send(
    String other,
    String body, {
    Uint8List? media,
    String ext = 'jpg',
    String mediaType = 'image',
    int durationMs = 0,
    String replyToId = '',
  }) async {
    final v = body.trim();
    if ((v.isEmpty && media == null) || other == uid) return;
    // A cleared conversation keeps its cutoff. A new outgoing message is newer
    // than that cutoff and therefore re-opens the thread without old history.
    await setArchived(other, false);

    String url = '';
    if (media != null) {
      final path = '$uid/${mediaName()}.${ext.replaceAll('.', '')}';
      await _c.storage.from('message-media').uploadBinary(path, media, fileOptions: FileOptions(upsert: false, contentType: _type(ext)));
      url = _c.storage.from('message-media').getPublicUrl(path);
    }
    final payload = replyToId.isEmpty ? v : '$_replyPrefix$replyToId::$v';
    await _c.from('direct_messages').insert({
      'sender_id': uid,
      'receiver_id': other,
      'body': payload,
      'media_url': url,
      'media_type': media == null ? 'text' : mediaType,
      'duration_ms': durationMs > 0 ? durationMs : null,
    });
  }

  static String _type(String ext) => switch (ext.replaceAll('.', '').toLowerCase()) {
        'mp4' || 'm4v' => 'video/mp4',
        'mov' => 'video/quicktime',
        'webm' => 'video/webm',
        'wav' => 'audio/wav',
        'm4a' || 'aac' => 'audio/mp4',
        'png' => 'image/png',
        'webp' => 'image/webp',
        'gif' => 'image/gif',
        _ => 'image/jpeg',
      };

  Future<void> editMessage(String id, String newBody, {String replyToId = ''}) async {
    final v = newBody.trim();
    if (v.isEmpty) return;
    final payload = replyToId.isEmpty ? v : '$_replyPrefix$replyToId::$v';
    try {
      final rows = await _c
          .from('direct_messages')
          .update({'body': payload})
          .eq('id', id)
          .eq('sender_id', uid)
          .select('id,body');
      if (rows.isNotEmpty) return;
    } catch (_) {
      // RLS eskiyse güvenli RPC fallback'i dene.
    }
    try {
      final ok = await _c.rpc('edit_own_direct_message', params: {
        'p_message_id': id,
        'p_body': payload,
      });
      if (ok == true || ok?.toString() == 'true') return;
    } catch (_) {}
    throw StateError('Mesaj düzenlenemedi.');
  }

  Future<void> react(String other, String messageId, String emoji) async {
    await _c.from('direct_messages').insert({
      'sender_id': uid,
      'receiver_id': other,
      'body': '$_reactPrefix$messageId::$emoji',
      'media_url': '',
      'is_read': true,
    });
  }

  Future<void> removeReaction(String rowId) =>
      _c.from('direct_messages').delete().eq('id', rowId).eq('sender_id', uid);

  Future<void> deleteMessage(String id) async {
    final deleted = await _c
        .from('direct_messages')
        .delete()
        .eq('id', id)
        .eq('sender_id', uid)
        .select('id');
    if (deleted.isNotEmpty) return;
    try {
      final result = await _c.rpc('delete_own_direct_message', params: {'p_message_id': id});
      if (result == true || result?.toString() == 'true') return;
    } catch (_) {}
    throw StateError('Mesaj silinemedi.');
  }

  Future<int> cleanupQaMessages() async {
    final rows = await _c
        .from('direct_messages')
        .select('id,body')
        .eq('sender_id', uid)
        .order('created_at', ascending: false)
        .limit(200);
    final ids = <String>[];
    for (final row in List<Map<String, dynamic>>.from(rows)) {
      if (_isQaBody((row['body'] ?? '').toString())) ids.add(row['id'].toString());
    }
    var count = 0;
    for (final id in ids) {
      try { await deleteMessage(id); count++; } catch (_) {}
    }
    return count;
  }

  Future<void> setArchived(String other, bool archived) async {
    final cur = ((await UserPrefs.getStringList(_archiveKey)) ?? <String>[]).toSet();
    if (archived) {
      cur.add(other);
    } else {
      cur.remove(other);
    }
    await UserPrefs.setStringList(_archiveKey, cur.toList());
  }

  /// Sohbet geçmişini yalnız bu kullanıcı için şimdi noktasında keser. Karşı
  /// tarafın mesajları fiziksel olarak silinmez; yeni mesaj geldiğinde sohbet
  /// sıfırdan görünür ve eski geçmiş geri gelmez.
  Future<void> clearConversation(String other) async {
    if (other.isEmpty || other == uid) return;
    await markThreadRead(other);
    final now = DateTime.now().toUtc();
    final hidden = await _hiddenConversations();
    hidden[other] = now.millisecondsSinceEpoch;
    await _saveHidden(hidden);
    await setArchived(other, false);
    try {
      await _c.from('dm_conversation_state').upsert({
        'user_id': uid,
        'peer_id': other,
        'cleared_at': now.toIso8601String(),
        'updated_at': now.toIso8601String(),
      }, onConflict: 'user_id,peer_id');
      return;
    } catch (_) {
      try {
        await _c.rpc('clear_own_dm_conversation', params: {'p_peer_id': other});
      } catch (_) {
        // Local cutoff yine de bu cihazda geçmişin geri gelmesini engeller.
      }
    }
  }

  Future<void> hideConversation(String other) => clearConversation(other);

  /// Eski V24 çağrıları için tutulur. Artık cutoff silinmez; aksi halde temizlenen
  /// geçmiş yeni mesaj gönderildiğinde yeniden görünürdü.
  Future<void> unhideConversation(String other) => setArchived(other, false);
}

/// Mesajlarda bir değişiklik olunca artar. Tüm ekranlar tek canlı bağlantıyı kullanır.
final dmChangesProvider = StreamProvider<int>((ref) {
  ref.watch(authScopeProvider);
  final c = Supabase.instance.client;
  final uid = c.auth.currentUser?.id;
  final out = StreamController<int>();
  var n = 0;
  void bump() {
    if (!out.isClosed) out.add(++n);
  }

  bump();
  if (uid == null) {
    ref.onDispose(out.close);
    return out.stream;
  }
  final channel = c.channel('dm_changes_$uid');
  for (final column in ['receiver_id', 'sender_id']) {
    channel.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'direct_messages',
      filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: column, value: uid),
      callback: (_) => bump(),
    );
  }
  var first = true;
  channel.subscribe((status, _) {
    // Bağlantı kopup gelince arada kaçan mesajlar da yüklensin.
    if (status == RealtimeSubscribeStatus.subscribed) {
      if (!first) bump();
      first = false;
    }
  });
  ref.onDispose(() {
    c.removeChannel(channel);
    out.close();
  });
  return out.stream;
});

final unreadMessagesProvider = FutureProvider<int>((ref) async {
  ref.watch(dmChangesProvider);
  final c = Supabase.instance.client;
  final uid = c.auth.currentUser?.id;
  if (uid == null) return 0;
  final rows = await c.from('direct_messages').select('id,body,sender_id').eq('receiver_id', uid).eq('is_read', false).limit(300);
  final waiting = rows.isEmpty ? const <String>{} : await ref.watch(dmRequestsProvider.future);
  return rows.where((x) => !waiting.contains(x['sender_id']) && !'${x['body']}'.startsWith('::react::') && !MessagesRepository._isQaBody('${x['body']}')).length;
});
