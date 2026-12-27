import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../features/social/data/social_repository.dart';

class PeopleScreen extends ConsumerStatefulWidget {
  const PeopleScreen({super.key});
  @override
  ConsumerState<PeopleScreen> createState() => _PeopleState();
}

class _PeopleState extends ConsumerState<PeopleScreen> {
  final q = TextEditingController();
  List<SocialUser> users = [];
  bool loading = false;
  @override
  void dispose() {
    q.dispose();
    super.dispose();
  }

  Future<void> search() async {
    setState(() => loading = true);
    try {
      users = await ref.read(socialRepositoryProvider).searchUsers(q.text);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(title: const Text('Kullanıcı bul')),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: SearchBar(
            controller: q,
            hintText: 'Kullanıcı adı veya isim ara',
            leading: const Icon(Icons.search),
            trailing: [
              IconButton(
                onPressed: search,
                icon: const Icon(Icons.arrow_forward),
              ),
            ],
            onSubmitted: (_) => search(),
          ),
        ),
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : users.isEmpty
              ? const Center(child: Text('Aramak için en az 2 karakter yaz.'))
              : ListView.builder(
                  itemCount: users.length,
                  itemBuilder: (_, i) =>
                      _UserTile(user: users[i], refresh: search),
                ),
        ),
      ],
    ),
  );
}

class ConnectionsScreen extends ConsumerStatefulWidget {
  final String userId;
  final bool showFollowers;
  const ConnectionsScreen({
    super.key,
    required this.userId,
    required this.showFollowers,
  });
  @override
  ConsumerState<ConnectionsScreen> createState() => _ConnectionsState();
}

class _ConnectionsState extends ConsumerState<ConnectionsScreen> {
  List<SocialUser> users = [];
  bool loading = true;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    users = widget.showFollowers
        ? await ref.read(socialRepositoryProvider).followers(widget.userId)
        : await ref.read(socialRepositoryProvider).following(widget.userId);
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    appBar: AppBar(
      title: Text(widget.showFollowers ? 'Takipçiler' : 'Takip edilenler'),
    ),
    body: loading
        ? const Center(child: CircularProgressIndicator())
        : users.isEmpty
        ? Center(
            child: Text(
              widget.showFollowers
                  ? 'Henüz takipçi yok.'
                  : 'Henüz kimse takip edilmiyor.',
            ),
          )
        : ListView.builder(
            itemCount: users.length,
            itemBuilder: (_, i) => _UserTile(user: users[i], refresh: load),
          ),
  );
}

class _UserTile extends ConsumerWidget {
  final SocialUser user;
  final Future<void> Function() refresh;
  const _UserTile({required this.user, required this.refresh});
  @override
  Widget build(BuildContext c, WidgetRef ref) {
    final mine = Supabase.instance.client.auth.currentUser?.id == user.id;
    return ListTile(
      onTap: () => c.push('/user/${user.id}'),
      leading: CircleAvatar(
        backgroundImage: user.avatarUrl.isEmpty
            ? null
            : NetworkImage(user.avatarUrl),
        child: user.avatarUrl.isEmpty
            ? Text(
                user.displayName.isEmpty
                    ? '?'
                    : user.displayName[0].toUpperCase(),
              )
            : null,
      ),
      title: Text(
        user.displayName,
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
      subtitle: Text(
        '@${user.username}${user.bio.isEmpty ? '' : ' • ${user.bio}'}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: mine
          ? null
          : FilledButton.tonal(
              onPressed: () async {
                await ref
                    .read(socialRepositoryProvider)
                    .toggleFollow(user.id, user.following);
                await refresh();
              },
              child: Text(user.following ? 'Bırak' : 'Takip et'),
            ),
    );
  }
}
