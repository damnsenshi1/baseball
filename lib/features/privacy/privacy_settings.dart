import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/design/bb.dart';
import '../../core/social/people_picker.dart';
import '../auth/data/account_switcher.dart';
import '../social/data/social_repository.dart';

/// Gizlilik tercihleri sunucuda durur ve sunucu tarafından uygulanır.
class PrivacySettings {
  const PrivacySettings({this.privateAccount = false, this.messages = 'everyone', this.mentions = 'everyone', this.showOnlineStatus = true, this.hideLikes = false, this.readReceipts = true, this.loaded = false});
  final bool privateAccount, showOnlineStatus, hideLikes, readReceipts, loaded;

  /// everyone, following, nobody
  final String messages, mentions;

  PrivacySettings copyWith({bool? privateAccount, String? messages, String? mentions, bool? showOnlineStatus, bool? hideLikes, bool? readReceipts}) => PrivacySettings(
        privateAccount: privateAccount ?? this.privateAccount,
        messages: messages ?? this.messages,
        mentions: mentions ?? this.mentions,
        showOnlineStatus: showOnlineStatus ?? this.showOnlineStatus,
        hideLikes: hideLikes ?? this.hideLikes,
        readReceipts: readReceipts ?? this.readReceipts,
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
      final r = await _c.from('profiles').select('is_private,dm_policy,mention_policy,show_online,hide_likes,read_receipts').eq('id', uid).single();
      if (mounted) state = PrivacySettings(privateAccount: r['is_private'] == true, messages: '${r['dm_policy'] ?? 'everyone'}', mentions: '${r['mention_policy'] ?? 'everyone'}', showOnlineStatus: r['show_online'] != false, hideLikes: r['hide_likes'] == true, readReceipts: r['read_receipts'] != false, loaded: true);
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

/// Kişi listeleri: hikâyenin gizlendiği ve kısıtlanan kişiler. Karşıdakine söylenmez.
class PeopleList {
  const PeopleList._(this._c);
  static PeopleList of(WidgetRef ref) => PeopleList._(Supabase.instance.client);
  final SupabaseClient _c;
  static const stories = ('story_hidden_from', 'viewer_id'), restricted = ('user_restrictions', 'target_id');

  Future<bool> has((String, String) l, String user) async => (await _c.from(l.$1).select(l.$2).eq('owner_id', _c.auth.currentUser!.id).eq(l.$2, user)).isNotEmpty;

  Future<void> set((String, String) l, String user, bool on) async {
    final me = _c.auth.currentUser!.id;
    if (on) {
      await _c.from(l.$1).upsert({'owner_id': me, l.$2: user}, onConflict: 'owner_id,${l.$2}', ignoreDuplicates: true);
    } else {
      await _c.from(l.$1).delete().eq('owner_id', me).eq(l.$2, user);
    }
  }

  Future<List<Map<String, dynamic>>> all((String, String) l) async {
    final rows = await _c.from(l.$1).select(l.$2).eq('owner_id', _c.auth.currentUser!.id);
    return rows.isEmpty ? const [] : _c.from('profiles').select('id,username,display_name,avatar_url').inFilter('id', [for (final r in rows) r[l.$2]]);
  }
}

final _peopleProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, (String, String)>((ref, l) {
  ref.watch(authScopeProvider);
  return PeopleList._(Supabase.instance.client).all(l);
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
          : ListView(padding: const EdgeInsets.only(bottom: 28), children: [
              SwitchListTile(title: const Text('Gizli hesap'), subtitle: const Text('Seni yalnızca onayladığın kişiler takip eder; paylaşımlarını ve takipçi listeni onlar görür.'), value: s.privateAccount, onChanged: (v) => save(s.copyWith(privateAccount: v), {'is_private': v})),
              SwitchListTile(title: const Text('Beğeni sayılarını gizle'), subtitle: const Text('Paylaşımlarının kaç beğeni aldığını yalnızca sen görürsün.'), value: s.hideLikes, onChanged: (v) => save(s.copyWith(hideLikes: v), {'hide_likes': v})),
              const SectionTitle('Mesajlar ve etiketler'),
              row('Kim mesaj atabilir', _who[s.messages] ?? '', () => pick('Kim mesaj atabilir', s.messages, (v) => save(s.copyWith(messages: v), {'dm_policy': v}))),
              row('Kim etiketleyebilir', _who[s.mentions] ?? '', () => pick('Kim etiketleyebilir', s.mentions, (v) => save(s.copyWith(mentions: v), {'mention_policy': v}))),
              SwitchListTile(title: const Text('Okundu bilgisi'), subtitle: const Text('Kapatırsan yazdıkları mesajda "Görüldü" çıkmaz.'), value: s.readReceipts, onChanged: (v) => save(s.copyWith(readReceipts: v), {'read_receipts': v})),
              SwitchListTile(title: const Text('Çevrimiçi görün'), subtitle: const Text('Sohbet ettiğin kişi o an sohbette olduğunu görür.'), value: s.showOnlineStatus, onChanged: (v) => save(s.copyWith(showOnlineStatus: v), {'show_online': v})),
              const SectionTitle('Yorumlar'),
              SettingRow('Gizli kelimeler', note: 'Bu kelimelerin geçtiği yorumlar başkalarına görünmez.', onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HiddenWordsScreen()))),
              const SectionTitle('Kişiler'),
              SettingRow('Yakın arkadaşlar', onTap: () => context.push('/close-friends')),
              SettingRow('Hikâyemi gizlediklerim', onTap: () => _people(context, PeopleList.stories, 'Hikâyemi gizlediklerim', 'Bu kişiler hikâyelerini görmez, haberleri olmaz.', 'Göster')),
              SettingRow('Kısıtladıklarım', onTap: () => _people(context, PeopleList.restricted, 'Kısıtladıklarım', 'Yorumlarını yalnızca kendileri görür, mesajları isteklere düşer.', 'Kaldır')),
              SettingRow('Engellenenler', onTap: () => showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => const _Blocked())),
            ]),
    );
  }
}

void _people(BuildContext context, (String, String) list, String title, String note, String undo) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _PeopleScreen(list: list, title: title, note: note, undo: undo)));

class _PeopleScreen extends ConsumerWidget {
  const _PeopleScreen({required this.list, required this.title, required this.note, required this.undo});
  final (String, String) list;
  final String title, note, undo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> put(String id, bool on) async {
      try {
        await PeopleList.of(ref).set(list, id, on);
        ref.invalidate(_peopleProvider(list));
      } catch (_) {
        if (context.mounted) showMessage(context, 'Kaydedilemedi. Bağlantını kontrol et.');
      }
    }

    Future<void> add() async {
      final p = await showPeoplePicker(context, ref, title: 'Kişi seç');
      if (p != null) await put('${p['id']}', true);
    }

    return Scaffold(
      appBar: PageHeader(title: title, actions: [IconButton(tooltip: 'Kişi ekle', onPressed: add, icon: const Icon(Icons.person_add_alt_rounded))]),
      body: ref.watch(_peopleProvider(list)).when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, __) => EmptyNote(text: 'Liste yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(_peopleProvider(list))),
            data: (people) => people.isEmpty
                ? EmptyNote(text: note, action: 'Kişi ekle', onAction: add)
                : ListView(children: [
                    Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 10), child: Text(note, style: Theme.of(context).textTheme.bodyMedium)),
                    for (final p in people)
                      ListTile(
                        leading: Avatar(name: '${p['display_name'] ?? p['username']}', url: '${p['avatar_url'] ?? ''}', size: 44),
                        title: Text('${p['display_name'] ?? ''}'.isEmpty ? '${p['username']}' : '${p['display_name']}'),
                        subtitle: Text('@${p['username'] ?? ''}'),
                        trailing: TextButton(onPressed: () => put('${p['id']}', false), child: Text(undo)),
                      ),
                  ]),
          ),
    );
  }
}

/// Yorum süzgeci. Sunucu uygular.
class HiddenWordsScreen extends StatefulWidget {
  const HiddenWordsScreen({super.key});
  @override
  State<HiddenWordsScreen> createState() => _HiddenWordsScreenState();
}

class _HiddenWordsScreenState extends State<HiddenWordsScreen> {
  final _c = Supabase.instance.client;
  final _text = TextEditingController();
  List<String>? _words;
  bool _offensive = true, _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final r = await _c.from('comment_filters').select('words,hide_offensive').eq('user_id', _c.auth.currentUser!.id).maybeSingle();
      if (!mounted) return;
      setState(() {
        _words = [for (final w in (r?['words'] as List?) ?? const []) '$w'];
        _offensive = r?['hide_offensive'] != false;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _save(List<String> words, bool offensive) async {
    final before = (_words, _offensive);
    setState(() {
      _words = words;
      _offensive = offensive;
    });
    try {
      await _c.from('comment_filters').upsert({'user_id': _c.auth.currentUser!.id, 'words': words, 'hide_offensive': offensive, 'updated_at': DateTime.now().toUtc().toIso8601String()});
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _words = before.$1;
        _offensive = before.$2;
      });
      showMessage(context, 'Kaydedilemedi. Bağlantını kontrol et.');
    }
  }

  void _add() {
    final words = _words!;
    final add = [for (final w in _text.text.split(',')) if (w.trim().length > 1 && w.trim().length <= 60 && !words.contains(w.trim().toLowerCase())) w.trim().toLowerCase()];
    if (add.isEmpty) return;
    if (words.length + add.length > 100) return showMessage(context, 'En fazla 100 kelime ekleyebilirsin.');
    _text.clear();
    _save([...words, ...add], _offensive);
  }

  @override
  Widget build(BuildContext context) {
    final words = _words;
    return Scaffold(
      appBar: const PageHeader(title: 'Gizli kelimeler'),
      body: _failed
          ? EmptyNote(text: 'Kelimelerin yüklenemedi.', action: 'Tekrar dene', onAction: _load)
          : words == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(padding: const EdgeInsets.only(bottom: 28), children: [
                  SwitchListTile(title: const Text('Hakaret içeren yorumları gizle'), subtitle: const Text('Sen görürsün, istersen herkese açarsın.'), value: _offensive, onChanged: (v) => _save(words, v)),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: TextField(
                      controller: _text,
                      onSubmitted: (_) => _add(),
                      decoration: InputDecoration(labelText: 'Kelime ekle', helperText: 'Birden fazlasını virgülle ayır.', suffixIcon: IconButton(tooltip: 'Ekle', onPressed: _add, icon: const Icon(Icons.add_rounded))),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: Wrap(spacing: 8, runSpacing: 4, children: [for (final w in words) InputChip(label: Text(w), deleteButtonTooltipMessage: '$w kelimesini sil', onDeleted: () => _save([for (final x in words) if (x != w) x], _offensive))]),
                  ),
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
