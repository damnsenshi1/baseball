class NotificationRoute {
  const NotificationRoute._();

  static String? fromData(Map<String, dynamic> data) {
    final explicit = (data['route'] ?? '').toString().trim();
    if (explicit.startsWith('/')) return explicit;

    String v(String k) => '${data[k] ?? ''}'.trim();
    final type = v('type').toLowerCase(), actor = v('actor_id'), post = v('post_id');
    if (type == 'dm') return v('peer_id').isEmpty ? '/messages' : '/messages/${v('peer_id')}';
    if (type == 'dm_request') return '/messages';
    if (type == 'odul') return '/store';
    if (type == 'app_update') return '/settings';
    if (type == 'support_ticket') return '/moderation';
    if (const {'sanction', 'warning', 'moderation', 'moderation_reply'}.contains(type)) return '/support-center';
    if (type == 'collab_invite') return '/collaborations';
    if (type.startsWith('community')) return '/communities';
    if (type == 'fan_match') return '/fan-matches';
    if (type == 'follow_request' || type == 'story_like') return '/notifications';
    if (type == 'following_reel' && post.isNotEmpty) return '/reels?post=$post';
    if (post.isNotEmpty) return '/post/$post';
    if (type.contains('follow') && actor.isNotEmpty) return '/user/$actor';
    if (const ['match', 'goal', 'kickoff', 'halftime', 'red_card'].any(type.contains)) return '/live-scores';
    return '/notifications';
  }

  static String encode(Map<String, dynamic> data) {
    return data.entries
        .where((entry) => entry.value != null && entry.value.toString().isNotEmpty)
        .map((entry) => '${Uri.encodeComponent(entry.key)}=${Uri.encodeComponent(entry.value.toString())}')
        .join('&');
  }

  static Map<String, dynamic> decode(String? payload) {
    if (payload == null || payload.trim().isEmpty) return const {};
    final result = <String, dynamic>{};
    for (final chunk in payload.split('&')) {
      final i = chunk.indexOf('=');
      if (i <= 0) continue;
      result[Uri.decodeComponent(chunk.substring(0, i))] =
          Uri.decodeComponent(chunk.substring(i + 1));
    }
    return result;
  }
}
