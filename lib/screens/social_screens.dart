import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:go_router/go_router.dart';

import '../core/design/bb.dart';
import '../features/social/data/social_repository.dart';
import '../features/social/providers/follow_providers.dart';

/// Kişi satırı: profil resmi, ad, takip düğmesi.
class PersonTile extends StatelessWidget {
  const PersonTile({super.key, required this.user, this.trailing});
  final SocialUser user;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => ListTile(
        onTap: () => context.push('/user/${user.id}'),
        leading: Avatar(name: user.displayName, url: user.avatarUrl, size: 48),
        title: Text(user.displayName, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(user.bio.isEmpty ? '@${user.username}' : user.bio, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: trailing ?? FollowButton(userId: user.id, name: user.displayName, initial: user.following ? Follow.following : Follow.none),
      );
}

class PeopleScreen extends ConsumerStatefulWidget {
  const PeopleScreen({super.key});
  @override
  ConsumerState<PeopleScreen> createState() => _PeopleState();
}

class _PeopleState extends ConsumerState<PeopleScreen> {
  Timer? _wait;
  String _q = '';
  Future<List<SocialUser>>? _found;

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  void _search() => setState(() {_found = _q.length < 2 ? null : ref.read(socialRepositoryProvider).searchUsers(_q);});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const PageHeader(title: 'Sporcu bul'),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(hintText: 'Ad ya da kullanıcı adı', prefixIcon: Icon(Icons.search_rounded)),
              onChanged: (v) {
                _q = v.trim();
                _wait?.cancel();
                _wait = Timer(const Duration(milliseconds: 350), _search);
              },
            ),
          ),
          Expanded(
            child: _found == null
                ? const EmptyNote(text: 'Aradığın sporcunun adını yaz.')
                : FutureBuilder(
                    future: _found,
                    builder: (_, s) {
                      if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
                      if (s.hasError) return EmptyNote(text: 'Arama yapılamadı.', action: 'Tekrar dene', onAction: _search);
                      final list = s.data!;
                      if (list.isEmpty) return const EmptyNote(text: 'Bu adda bir sporcu yok.');
                      return ListView(children: [for (final u in list) PersonTile(user: u)]);
                    },
                  ),
          ),
        ]),
      );
}

class ConnectionsScreen extends ConsumerStatefulWidget {
  const ConnectionsScreen({super.key, required this.userId, required this.showFollowers});
  final String userId;
  final bool showFollowers;
  @override
  ConsumerState<ConnectionsScreen> createState() => _ConnectionsState();
}

class _ConnectionsState extends ConsumerState<ConnectionsScreen> {
  late final _data = {true: _load(true), false: _load(false)};
  String _q = '';

  Future<List<SocialUser>> _load(bool followers) {
    final r = ref.read(socialRepositoryProvider);
    return followers ? r.followers(widget.userId) : r.following(widget.userId);
  }

  Widget _list(bool followers) => FutureBuilder(
        future: _data[followers],
        builder: (_, s) {
          if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (s.hasError) return EmptyNote(text: 'Liste yüklenemedi.', action: 'Tekrar dene', onAction: () => setState(() {_data[followers] = _load(followers);}));
          final all = s.data!;
          if (all.isEmpty) return EmptyNote(text: followers ? 'Henüz takipçi yok.' : 'Henüz kimse takip edilmiyor.');
          final list = [for (final u in all) if (_q.isEmpty || u.displayName.toLowerCase().contains(_q) || u.username.toLowerCase().contains(_q)) u];
          return list.isEmpty ? const EmptyNote(text: 'Bu adda biri yok.') : ListView(children: [for (final u in list) PersonTile(user: u, trailing: followers && _mine ? _removable(u) : null)]);
        },
      );

  bool get _mine => widget.userId == Supabase.instance.client.auth.currentUser?.id;

  Widget _removable(SocialUser u) => Row(mainAxisSize: MainAxisSize.min, children: [
        FollowButton(userId: u.id, name: u.displayName, initial: u.following ? Follow.following : Follow.none),
        IconButton(tooltip: 'Takipçiyi çıkar', onPressed: () => _remove(u), icon: const Icon(Icons.close_rounded)),
      ]);

  Future<void> _remove(SocialUser u) async {
    if (!await askConfirm(context, title: '${u.displayName} takipçilerinden çıkarılsın mı?', text: 'Kendisine haber verilmez.', yes: 'Çıkar', danger: true)) return;
    try {
      await ref.read(socialRepositoryProvider).removeFollower(u.id);
      ref.invalidate(profileStatsProvider);
      if (mounted) setState(() {_data[true] = _load(true);});
    } catch (_) {
      if (mounted) showMessage(context, 'Çıkarılamadı. Bağlantını kontrol et.');
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        initialIndex: widget.showFollowers ? 0 : 1,
        child: Scaffold(
          appBar: const PageHeader(title: 'Bağlantılar'),
          body: Column(children: [
            const TabBar(tabAlignment: TabAlignment.fill, tabs: [Tab(text: 'Takipçiler'), Tab(text: 'Takip edilenler')]),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: TextField(decoration: const InputDecoration(hintText: 'Listede ara', prefixIcon: Icon(Icons.search_rounded)), onChanged: (v) => setState(() => _q = v.trim().toLowerCase())),
            ),
            Expanded(child: TabBarView(children: [_list(true), _list(false)])),
          ]),
        ),
      );
}
