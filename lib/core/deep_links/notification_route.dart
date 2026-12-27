class NotificationRoute {
  const NotificationRoute._();

  static String? fromData(Map<String, dynamic> data) {
    final explicit = (data['route'] ?? '').toString().trim();
    if (explicit.startsWith('/')) return explicit;

    final type = (data['type'] ?? data['notification_type'] ?? '')
        .toString()
        .toLowerCase();
    final peer = (data['peer_id'] ?? data['sender_id'] ?? data['actor_id'] ?? '')
        .toString()
        .trim();
    final post = (data['post_id'] ?? data['content_id'] ?? '').toString().trim();
    final community = (data['community_id'] ?? '').toString().trim();
    final room = (data['room_id'] ?? data['match_room_id'] ?? '').toString().trim();
    final user = (data['user_id'] ?? data['actor_id'] ?? '').toString().trim();

    if ((type == 'dm' || type.contains('message')) && peer.isNotEmpty) {
      return '/messages/$peer';
    }
    if (community.isNotEmpty) return '/communities/$community';
    if (room.isNotEmpty) return '/match-room/$room';
    if (post.isNotEmpty) return '/post/$post';
    if (type.contains('follow') && user.isNotEmpty) return '/user/$user';
    if (type == 'fan_match') return '/fan-match';
    if (type.contains('match') ||
        type.contains('goal') ||
        type.contains('kickoff') ||
        type.contains('halftime') ||
        type.contains('half_time') ||
        type.contains('red_card') ||
        type.contains('redcard') ||
        type.contains('final')) {
      return '/live-scores';
    }
    if (type == 'app_update' || type.contains('update')) return '/settings';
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
