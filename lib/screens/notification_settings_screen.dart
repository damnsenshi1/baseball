import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/app_settings_provider.dart';

class NotificationSettingsScreen extends ConsumerWidget {
  const NotificationSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appSettingsProvider);
    final notifier = ref.read(appSettingsProvider.notifier);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bildirim Ayarları', style: TextStyle(fontWeight: FontWeight.w900)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
        children: [
          Card(
            child: SwitchListTile(
              secondary: const Icon(Icons.notifications_active_rounded),
              title: const Text('Bildirimler', style: TextStyle(fontWeight: FontWeight.w900)),
              subtitle: const Text('BASEBALL bildirimlerini topluca aç veya kapat.'),
              value: s.notifications,
              onChanged: (_) => notifier.toggleNotifications(),
            ),
          ),
          if (!s.notifications) ...[
            const SizedBox(height: 8),
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Row(children: [
                  Icon(Icons.notifications_off_outlined),
                  SizedBox(width: 10),
                  Expanded(child: Text('Ana bildirim anahtarı kapalı. Aşağıdaki tercihlerin saklanır ancak bildirim gönderilmez.')),
                ]),
              ),
            ),
          ],
          const SizedBox(height: 16),
          const Text('Sosyal', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Card(
            child: Column(children: [
              SwitchListTile(
                secondary: const Icon(Icons.person_add_alt_1_rounded),
                title: const Text('Yeni takipçi'),
                value: s.followNotifications,
                onChanged: s.notifications ? (v) => notifier.setNotification('follow', v) : null,
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Icons.campaign_outlined),
                title: const Text('Takip ettiklerimin paylaşımları'),
                subtitle: const Text('Takip ettiğin biri gönderi veya Reels paylaştığında bildir.'),
                value: s.followedPostNotifications,
                onChanged: s.notifications ? (v) => notifier.setNotification('following_posts', v) : null,
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Icons.favorite_border_rounded),
                title: const Text('Beğeniler'),
                value: s.likeNotifications,
                onChanged: s.notifications ? (v) => notifier.setNotification('like', v) : null,
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Icons.chat_bubble_outline_rounded),
                title: const Text('Yorumlar'),
                value: s.commentNotifications,
                onChanged: s.notifications ? (v) => notifier.setNotification('comment', v) : null,
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Icons.mail_outline_rounded),
                title: const Text('Mesajlar'),
                value: s.messageNotifications,
                onChanged: s.notifications ? (v) => notifier.setNotification('message', v) : null,
              ),
            ]),
          ),
          const SizedBox(height: 16),
          const Text('Favori Takım & Maç', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Card(
            child: Column(children: [
              SwitchListTile(
                secondary: const Icon(Icons.sports_score_rounded),
                title: const Text('Maç bildirimleri', style: TextStyle(fontWeight: FontWeight.w900)),
                subtitle: const Text('Favori takımların için seçtiğin maç olaylarını bildir.'),
                value: s.matchNotifications,
                onChanged: s.notifications ? (v) => notifier.setNotification('match', v) : null,
              ),
              if (s.matchNotifications) ...[
                const Divider(height: 1),
                _eventSwitch('Maç başlıyor', 'Yaklaşan favori takım maçı hatırlatması', s.matchStartingNotifications,
                    s.notifications ? (v) => notifier.setNotification('match_starting', v) : null),
                _eventSwitch('Maç başladı', null, s.matchStartedNotifications,
                    s.notifications ? (v) => notifier.setNotification('match_started', v) : null),
                _eventSwitch('Gol', 'Favori takımın gol attığında', s.goalNotifications,
                    s.notifications ? (v) => notifier.setNotification('goal', v) : null),
                _eventSwitch('Rakip golü', null, s.opponentGoalNotifications,
                    s.notifications ? (v) => notifier.setNotification('opponent_goal', v) : null),
                _eventSwitch('Devre arası', null, s.halftimeNotifications,
                    s.notifications ? (v) => notifier.setNotification('halftime', v) : null),
                _eventSwitch('Kırmızı kart', null, s.redCardNotifications,
                    s.notifications ? (v) => notifier.setNotification('red_card', v) : null),
                _eventSwitch('Maç bitti', null, s.matchEndNotifications,
                    s.notifications ? (v) => notifier.setNotification('match_end', v) : null),
              ],
            ]),
          ),
          const SizedBox(height: 10),
          Text(
            'Aynı olayın tekrar tekrar bildirilmemesi için sunucu tarafındaki tekilleştirme kuralları ayrıca uygulanır.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _eventSwitch(
    String title,
    String? subtitle,
    bool value,
    ValueChanged<bool>? onChanged,
  ) {
    return SwitchListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      value: value,
      onChanged: onChanged,
    );
  }
}
