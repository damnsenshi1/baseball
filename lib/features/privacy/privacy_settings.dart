import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/design/tokens.dart';
import '../../core/session/user_prefs.dart';
import '../auth/data/account_switcher.dart';

/// Modül 12 — Sosyal gizlilik ayarları. Kullanıcıya özel saklanır.
class PrivacySettings {
  const PrivacySettings({
    this.whoCanFollow = 'everyone', // everyone | approved
    this.whoCanMessage = 'everyone', // everyone | following | nobody
    this.profileVisibility = 'public', // public | followers | private
    this.showLastSeen = true,
    this.showOnlineStatus = true,
    this.allowMentions = 'everyone', // everyone | following | nobody
    this.shareLocation = false, // Modül 16: konum gizliliği
  });

  final String whoCanFollow;
  final String whoCanMessage;
  final String profileVisibility;
  final bool showLastSeen;
  final bool showOnlineStatus;
  final String allowMentions;
  final bool shareLocation;

  PrivacySettings copyWith({
    String? whoCanFollow,
    String? whoCanMessage,
    String? profileVisibility,
    bool? showLastSeen,
    bool? showOnlineStatus,
    String? allowMentions,
    bool? shareLocation,
  }) =>
      PrivacySettings(
        whoCanFollow: whoCanFollow ?? this.whoCanFollow,
        whoCanMessage: whoCanMessage ?? this.whoCanMessage,
        profileVisibility: profileVisibility ?? this.profileVisibility,
        showLastSeen: showLastSeen ?? this.showLastSeen,
        showOnlineStatus: showOnlineStatus ?? this.showOnlineStatus,
        allowMentions: allowMentions ?? this.allowMentions,
        shareLocation: shareLocation ?? this.shareLocation,
      );
}

class PrivacySettingsNotifier extends StateNotifier<PrivacySettings> {
  PrivacySettingsNotifier() : super(const PrivacySettings()) {
    _load();
  }

  Future<void> _load() async {
    final s = PrivacySettings(
      whoCanFollow: await UserPrefs.getString('privacy_follow') ?? 'everyone',
      whoCanMessage:
          await UserPrefs.getString('privacy_message') ?? 'everyone',
      profileVisibility:
          await UserPrefs.getString('privacy_profile') ?? 'public',
      showLastSeen: await UserPrefs.getBool('privacy_last_seen') ?? true,
      showOnlineStatus: await UserPrefs.getBool('privacy_online') ?? true,
      allowMentions:
          await UserPrefs.getString('privacy_mentions') ?? 'everyone',
      shareLocation: await UserPrefs.getBool('privacy_location') ?? false,
    );
    var resolved=s;
    final uid=Supabase.instance.client.auth.currentUser?.id;
    if(uid!=null){try{final row=await Supabase.instance.client.from('profiles').select('follow_approval_required').eq('id',uid).maybeSingle();resolved=s.copyWith(whoCanFollow:row?['follow_approval_required']==true?'approved':'everyone');}catch(_){}}
    if (mounted) state = resolved;
  }

  Future<void> setWhoCanFollow(String v) async {
    state = state.copyWith(whoCanFollow: v);
    await UserPrefs.setString('privacy_follow', v);
    final uid=Supabase.instance.client.auth.currentUser?.id;
    if(uid!=null){await Supabase.instance.client.from('profiles').update({'follow_approval_required':v=='approved'}).eq('id',uid);}
  }

  Future<void> setWhoCanMessage(String v) async {
    state = state.copyWith(whoCanMessage: v);
    await UserPrefs.setString('privacy_message', v);
  }

  Future<void> setProfileVisibility(String v) async {
    state = state.copyWith(profileVisibility: v);
    await UserPrefs.setString('privacy_profile', v);
  }

  Future<void> setShowLastSeen(bool v) async {
    state = state.copyWith(showLastSeen: v);
    await UserPrefs.setBool('privacy_last_seen', v);
  }

  Future<void> setShowOnlineStatus(bool v) async {
    state = state.copyWith(showOnlineStatus: v);
    await UserPrefs.setBool('privacy_online', v);
  }

  Future<void> setAllowMentions(String v) async {
    state = state.copyWith(allowMentions: v);
    await UserPrefs.setString('privacy_mentions', v);
  }

  Future<void> setShareLocation(bool v) async {
    state = state.copyWith(shareLocation: v);
    await UserPrefs.setBool('privacy_location', v);
  }
}

final privacySettingsProvider =
    StateNotifierProvider<PrivacySettingsNotifier, PrivacySettings>((ref) {
  ref.watch(authScopeProvider);
  return PrivacySettingsNotifier();
});

/// Gizlilik ayarları ekranı.
class PrivacySettingsScreen extends ConsumerWidget {
  const PrivacySettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(privacySettingsProvider);
    final n = ref.read(privacySettingsProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: const Text('Gizlilik')),
      body: ListView(
        padding: const EdgeInsets.all(AppTokens.s16),
        children: [
          _choiceTile(
            context,
            title: 'Kim takip edebilir',
            value: s.whoCanFollow,
            options: const {
              'everyone': 'Herkes',
              'approved': 'Onayladıklarım',
            },
            onChanged: n.setWhoCanFollow,
          ),
          _choiceTile(
            context,
            title: 'Kim mesaj atabilir',
            value: s.whoCanMessage,
            options: const {
              'everyone': 'Herkes',
              'following': 'Takip ettiklerim',
              'nobody': 'Hiç kimse',
            },
            onChanged: n.setWhoCanMessage,
          ),
          _choiceTile(
            context,
            title: 'Profil görünürlüğü',
            value: s.profileVisibility,
            options: const {
              'public': 'Herkese açık',
              'followers': 'Takipçilerim',
              'private': 'Gizli',
            },
            onChanged: n.setProfileVisibility,
          ),
          _choiceTile(
            context,
            title: 'Bahsetme (mention) izni',
            value: s.allowMentions,
            options: const {
              'everyone': 'Herkes',
              'following': 'Takip ettiklerim',
              'nobody': 'Hiç kimse',
            },
            onChanged: n.setAllowMentions,
          ),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Son görülme'),
                  subtitle: const Text('Son görülme zamanın gösterilsin'),
                  value: s.showLastSeen,
                  onChanged: n.setShowLastSeen,
                ),
                SwitchListTile(
                  title: const Text('Çevrimiçi durumu'),
                  subtitle: const Text('Çevrimiçi olduğun görünsün'),
                  value: s.showOnlineStatus,
                  onChanged: n.setShowOnlineStatus,
                ),
                SwitchListTile(
                  title: const Text('Konum paylaşımı'),
                  subtitle:
                      const Text('Fan Match için yaklaşık konum kullanılır'),
                  value: s.shareLocation,
                  onChanged: n.setShareLocation,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _choiceTile(
    BuildContext context, {
    required String title,
    required String value,
    required Map<String, String> options,
    required Future<void> Function(String) onChanged,
  }) {
    return Card(
      child: ListTile(
        title: Text(title),
        subtitle: Text(options[value] ?? value),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => showModalBottomSheet(
          context: context,
          showDragHandle: true,
          builder: (ctx) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                    title: Text(title,
                        style:
                            const TextStyle(fontWeight: FontWeight.bold))),
                for (final e in options.entries)
                  ListTile(
                    title: Text(e.value),
                    trailing: value == e.key
                        ? const Icon(Icons.check_circle)
                        : null,
                    onTap: () {
                      onChanged(e.key);
                      Navigator.of(ctx).pop();
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
