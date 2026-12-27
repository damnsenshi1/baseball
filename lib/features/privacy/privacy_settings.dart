import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/design/bb.dart';
import '../auth/data/account_switcher.dart';
import '../social/data/social_repository.dart';

/// Gizlilik tercihleri sunucuda durur ve sunucu tarafından uygulanır.
class PrivacySettings {
  const PrivacySettings({this.privateAccount = false, this.messages = 'everyone', this.mentions = 'everyone', this.showOnlineStatus = true, this.loaded = false});
  final bool privateAccount, showOnlineStatus, loaded;

  /// everyone, following, nobody
  final String messages, mentions;

  PrivacySettings copyWith({bool? privateAccount, String? messages, String? mentions, bool? showOnlineStatus}) => PrivacySettings(
        privateAccount: privateAccount ?? this.privateAccount,
        messages: messages ?? this.messages,
        mentions: mentions ?? this.mentions,
        showOnlineStatus: showOnlineStatus ?? this.showOnlineStatus,
        loaded: true,
      );
}

class PrivacySettingsNotifier extends StateNotifier<PrivacySettings> {
  PrivacySettingsNotifier() : super(const PrivacySettings()) {
    load();
  }
  final _c = Supabase.instance.client;

  Future<bool> load() async {
    final uid = _c.auth.currentUser?.id;
    if (uid == null) return false;
    try {
      final r = await _c.from('profiles').select('is_private,dm_policy,mention_policy,show_online').eq('id', uid).single();
      if (mounted) state = PrivacySettings(privateAccount: r['is_private'] == true, messages: '${r['dm_policy'] ?? 'everyone'}', mentions: '${r['mention_policy'] ?? 'everyone'}', showOnlineStatus: r['show_online'] != false, loaded: true);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> change(PrivacySettings next, Map<String, dynamic> row) async {
    final before = state;
    state = next;
    try {
      await _c.from('profiles').update(row).eq('id', _c.auth.currentUser!.id);
      return true;
    } catch (_) {
      if (mounted) state = before;
      return false;
    }
  }
}

final privacySettingsProvider = StateNotifierProvider<PrivacySettingsNotifier, PrivacySettings>((ref) {
  ref.watch(authScopeProvider);
  return PrivacySettingsNotifier();
});

final blockedPeopleProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  ref.watch(authScopeProvider);
  final c = Supabase.instance.client;
  final uid = c.auth.currentUser?.id;
  if (uid == null) return const [];
  final rows = await c.from('blocks').select('blocked_id').eq('blocker_id', uid);
  if (rows.isEmpty) return const [];
  return c.from('profiles').select('id,username,display_name,avatar_url').inFilter('id', [for (final r in rows) r['blocked_id']]);
});

const _who = {'everyone': 'Herkes', 'following': 'Takip ettiklerim', 'nobody': 'Hiç kimse'};

class PrivacySettingsScreen extends ConsumerWidget {
  const PrivacySettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(privacySettingsProvider);
    final n = ref.read(privacySettingsProvider.notifier);
    Future<void> save(PrivacySettings next, Map<String, dynamic> row) async {
      if (!await n.change(next, row) && context.mounted) showMessage(context, 'Kaydedilemedi. Bağlantını kontrol et.');
    }

    Future<void> pick(String title, String value, void Function(String) done) async {
      final v = await showModalBottomSheet<String>(
        context: context,
        builder: (sheet) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: Theme.of(sheet).textTheme.titleLarge),
            const SizedBox(height: 8),
            for (final e in _who.entries) ListTile(title: Text(e.value), trailing: e.key == value ? const Icon(Icons.check_rounded) : null, onTap: () => Navigator.pop(sheet, e.key)),
            const SizedBox(height: 8),
          ]),
        ),
      );
      if (v != null && v != value) done(v);
    }

    Widget row(String title, String value, VoidCallback tap) => ListTile(
          title: Text(title),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [Text(value, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)), const SizedBox(width: 4), const Icon(Icons.chevron_right_rounded)]),
          onTap: tap,
        );
    return Scaffold(
      appBar: const PageHeader(title: 'Gizlilik'),
      body: !s.loaded
          ? EmptyNote(text: 'Gizlilik tercihlerin yükleniyor.', action: 'Yenile', onAction: n.load)
          : ListView(children: [
              SwitchListTile(title: const Text('Gizli hesap'), subtitle: const Text('Gönderi ve videolarını yalnızca kabul ettiğin takipçiler görür.'), value: s.privateAccount, onChanged: (v) => save(s.copyWith(privateAccount: v), {'is_private': v})),
              const Divider(),
              row('Kim mesaj atabilir', _who[s.messages] ?? '', () => pick('Kim mesaj atabilir', s.messages, (v) => save(s.copyWith(messages: v), {'dm_policy': v}))),
              const Divider(),
              row('Kim etiketleyebilir', _who[s.mentions] ?? '', () => pick('Kim etiketleyebilir', s.mentions, (v) => save(s.copyWith(mentions: v), {'mention_policy': v}))),
              const Divider(),
              SwitchListTile(title: const Text('Çevrimiçi görün'), subtitle: const Text('Sohbet ettiğin kişi o an sohbette olduğunu görür.'), value: s.showOnlineStatus, onChanged: (v) => save(s.copyWith(showOnlineStatus: v), {'show_online': v})),
              const Divider(),
              ListTile(title: const Text('Yakın arkadaşlar'), trailing: const Icon(Icons.chevron_right_rounded), onTap: () => context.push('/close-friends')),
              const Divider(),
              ListTile(title: const Text('Engellenenler'), trailing: const Icon(Icons.chevron_right_rounded), onTap: () => showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => const _Blocked())),
              const Divider(),
            ]),
    );
  }
}

class _Blocked extends ConsumerWidget {
  const _Blocked();
  @override
  Widget build(BuildContext context, WidgetRef ref) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .6,
          child: Column(children: [
            Text('Engellenenler', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Expanded(
              child: ref.watch(blockedPeopleProvider).when(
                    loading: () => const Center(child: CircularProgressIndicator()),
                    error: (_, __) => EmptyNote(text: 'Liste yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(blockedPeopleProvider)),
                    data: (list) => list.isEmpty
                        ? const EmptyNote(text: 'Engellediğin kimse yok.')
                        : ListView.builder(
                            itemCount: list.length,
                            itemBuilder: (_, i) {
                              final p = list[i];
                              final user = '${p['username'] ?? ''}', name = '${p['display_name'] ?? ''}'.isEmpty ? user : '${p['display_name']}';
                              return ListTile(
                                leading: Avatar(name: name, url: '${p['avatar_url'] ?? ''}', size: 44),
                                title: Text(name),
                                subtitle: Text('@$user'),
                                trailing: OutlinedButton(
                                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
                                  onPressed: () async {
                                    try {
                                      await ref.read(socialRepositoryProvider).unblockUser('${p['id']}');
                                      ref.invalidate(blockedPeopleProvider);
                                    } catch (_) {
                                      if (context.mounted) showMessage(context, 'Engel kaldırılamadı. Tekrar dene.');
                                    }
                                  },
                                  child: const Text('Engeli kaldır'),
                                ),
                              );
                            },
                          ),
                  ),
            ),
          ]),
        ),
      );
}
