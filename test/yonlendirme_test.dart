import 'package:flutter_test/flutter_test.dart';
import 'package:sport_hub/core/deep_links/notification_route.dart';

void main() {
  test('bildirim doğru ekranı açar', () {
    String? yol(Map<String, String> d) => NotificationRoute.fromData(d);
    expect(yol({'type': 'dm', 'peer_id': 'a'}), '/messages/a');
    expect(yol({'type': 'comment', 'post_id': 'p', 'actor_id': 'a'}), '/post/p');
    expect(yol({'type': 'following_reel', 'post_id': 'p'}), '/reels?post=p');
    expect(yol({'type': 'follow', 'actor_id': 'a'}), '/user/a');
    expect(yol({'type': 'follow_request', 'actor_id': 'a'}), '/notifications');
    expect(yol({'type': 'opponent_goal'}), '/live-scores');
    expect(yol({'type': 'community_invite', 'actor_id': 'a'}), '/communities');
    expect(yol({'type': 'fan_match', 'actor_id': 'a'}), '/fan-matches');
    expect(yol({'type': 'app_update'}), '/settings');
    expect(yol({'type': 'goal', 'route': '/live-scores'}), '/live-scores');
  });
}
