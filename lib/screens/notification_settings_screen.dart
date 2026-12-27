import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/design/bb.dart';
import '../providers/app_settings_provider.dart';

class NotificationSettingsScreen extends ConsumerWidget {
  const NotificationSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appSettingsProvider);
    final n = ref.read(appSettingsProvider.notifier);
    Widget row(String title, String key, bool value, {String note = '', bool on = true}) => Column(children: [
          SwitchListTile(title: Text(title), subtitle: note.isEmpty ? null : Text(note), value: value, onChanged: s.notifications && on ? (v) => n.setNotification(key, v) : null),
          const Divider(indent: 16, endIndent: 16),
        ]);
    final m = s.matchNotifications;
    return Scaffold(
      appBar: const PageHeader(title: 'Bildirimler'),
      body: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
        SwitchListTile(title: const Text('Tüm bildirimler'), subtitle: Text(s.notifications ? 'Telefonuna bildirim gelir.' : 'Hiç bildirim gelmez.'), value: s.notifications, onChanged: (_) => n.toggleNotifications()),
        const SectionTitle('Sosyal'),
        row('Mesajlar', 'message', s.messageNotifications),
        row('Yorumlar ve yanıtlar', 'comment', s.commentNotifications),
        row('Beğeniler', 'like', s.likeNotifications),
        row('Yeni takipçiler', 'follow', s.followNotifications),
        row('Takip ettiklerimin paylaşımları', 'following_posts', s.followedPostNotifications),
        const SectionTitle('Takımlarımın maçları'),
        row('Maç bildirimleri', 'match', m, note: 'Favori takımların için gelir.'),
        row('Maç yaklaşıyor', 'match_starting', s.matchStartingNotifications, on: m),
        row('Maç başladı', 'match_started', s.matchStartedNotifications, on: m),
        row('Takımım gol attı', 'goal', s.goalNotifications, on: m),
        row('Rakip gol attı', 'opponent_goal', s.opponentGoalNotifications, on: m),
        row('Devre arası', 'halftime', s.halftimeNotifications, on: m),
        row('Kırmızı kart', 'red_card', s.redCardNotifications, on: m),
        row('Maç sonucu', 'match_end', s.matchEndNotifications, on: m),
      ]),
    );
  }
}
