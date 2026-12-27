import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../feed/data/posts_repository.dart';
import '../feed/models/feed_item.dart';
import '../feed/widgets/feed_item_card.dart';
import 'v23_social_repository.dart';

class TopicScreen extends ConsumerWidget {
  const TopicScreen({super.key, required this.tag});
  final String tag;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clean = Uri.decodeComponent(tag).replaceFirst('#', '').trim().toLowerCase();
    return Scaffold(
      appBar: AppBar(title: Text('#$clean', style: const TextStyle(fontWeight: FontWeight.w900))),
      body: FutureBuilder<List<FeedItem>>(
        future: ref.read(postsRepositoryProvider).getPostsByTag(clean),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('Konu akışı yüklenemedi: ${snapshot.error}', textAlign: TextAlign.center),
            ));
          }
          final items = snapshot.data ?? const <FeedItem>[];
          if (items.isEmpty) {
            return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.tag_rounded, size: 48),
              const SizedBox(height: 12),
              Text('#$clean için henüz gönderi yok.', style: const TextStyle(fontWeight: FontWeight.w800)),
            ]));
          }
          return ListView.builder(
            padding: const EdgeInsets.only(bottom: 28),
            itemCount: items.length,
            itemBuilder: (_, i) => FeedItemCard(item: items[i]),
          );
        },
      ),
    );
  }
}

class CollaborationsScreen extends ConsumerWidget {
  const CollaborationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(collaborationOverviewProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ortak Gönderiler', style: TextStyle(fontWeight: FontWeight.w900)),
        actions: [IconButton(onPressed: () => ref.invalidate(collaborationOverviewProvider), icon: const Icon(Icons.refresh_rounded))],
      ),
      body: data.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Collab yüklenemedi: $e', textAlign: TextAlign.center))),
        data: (all) {
          final incoming = all.where((x) => x['direction'] == 'incoming' && x['status'] == 'pending').toList();
          final active = all.where((x) => x['status'] == 'accepted').toList();
          final sent = all.where((x) => x['direction'] == 'outgoing' && x['status'] == 'pending').toList();
          final declined = all.where((x) => x['status'] == 'declined').toList();
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(collaborationOverviewProvider),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 30),
              children: [
                _summary(context, incoming.length, active.length, sent.length),
                const SizedBox(height: 18),
                _section(context, ref, 'Bekleyen davetler', incoming, incomingMode: true),
                const SizedBox(height: 18),
                _section(context, ref, 'Aktif ortak gönderiler', active),
                const SizedBox(height: 18),
                _section(context, ref, 'Gönderdiğin davetler', sent),
                if (declined.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  _section(context, ref, 'Geçmiş', declined),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _summary(BuildContext context, int incoming, int active, int sent) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(colors: [Theme.of(context).colorScheme.primary.withValues(alpha: .2), Theme.of(context).colorScheme.tertiary.withValues(alpha: .1)]),
        ),
        child: Row(children: [
          Expanded(child: _count('Bekleyen', incoming)),
          Expanded(child: _count('Aktif', active)),
          Expanded(child: _count('Gönderilen', sent)),
        ]),
      );

  Widget _count(String label, int value) => Column(children: [
        Text('$value', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
        Text(label, style: const TextStyle(fontSize: 12)),
      ]);

  Widget _section(BuildContext context, WidgetRef ref, String title, List<Map<String, dynamic>> items, {bool incomingMode = false}) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
      const SizedBox(height: 8),
      if (items.isEmpty)
        Card(child: Padding(padding: const EdgeInsets.all(18), child: Text('$title bölümünde kayıt yok.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))))
      else
        for (final x in items) _card(context, ref, x, incomingMode: incomingMode),
    ]);
  }

  Widget _card(BuildContext context, WidgetRef ref, Map<String, dynamic> x, {required bool incomingMode}) {
    final peer = (x['peer'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
    final post = (x['post'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
    final avatar = (peer['avatar_url'] ?? '').toString();
    final username = (peer['username'] ?? '').toString();
    final name = (peer['display_name'] ?? username.ifEmpty('Kullanıcı')).toString();
    final content = (post['content'] ?? '').toString();
    final postId = (x['post_id'] ?? '').toString();
    final status = (x['status'] ?? 'pending').toString();
    final hidden = post['is_hidden'] == true;
    return Card(
      margin: const EdgeInsets.only(bottom: 9),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: postId.isEmpty || hidden ? null : () => context.push('/post/$postId'),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              CircleAvatar(backgroundImage: avatar.isEmpty ? null : NetworkImage(avatar), child: avatar.isEmpty ? const Icon(Icons.person_outline_rounded) : null),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900)),
                if (username.isNotEmpty) Text('@$username', style: Theme.of(context).textTheme.labelSmall),
              ])),
              _statusChip(status),
            ]),
            const SizedBox(height: 9),
            Text(hidden ? 'Bu gönderi moderasyon tarafından kaldırılmış.' : (content.isEmpty ? 'Ortak gönderi' : content), maxLines: 3, overflow: TextOverflow.ellipsis),
            if (incomingMode) ...[
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: OutlinedButton.icon(onPressed: () => _resolve(context, ref, postId, false), icon: const Icon(Icons.close_rounded), label: const Text('Reddet'))),
                const SizedBox(width: 8),
                Expanded(child: FilledButton.icon(onPressed: () => _resolve(context, ref, postId, true), icon: const Icon(Icons.check_rounded), label: const Text('Kabul et'))),
              ]),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _statusChip(String status) => Chip(
        visualDensity: VisualDensity.compact,
        label: Text(switch (status) {'accepted' => 'Aktif', 'declined' => 'Reddedildi', _ => 'Bekliyor'}),
      );

  Future<void> _resolve(BuildContext context, WidgetRef ref, String postId, bool accept) async {
    try {
      await ref.read(v23SocialRepositoryProvider).resolveCollaboration(postId, accept);
      ref.invalidate(collaborationsProvider);
      ref.invalidate(collaborationOverviewProvider);
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(accept ? 'Ortak gönderi kabul edildi.' : 'Davet reddedildi.')));
    } catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Collab işlemi başarısız: $e')));
    }
  }
}

extension on String {
  String ifEmpty(String fallback) => trim().isEmpty ? fallback : this;
}
