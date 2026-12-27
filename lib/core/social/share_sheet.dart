import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/data/account_switcher.dart';
import '../../features/social/data/messages_repository.dart';
import '../../features/social/data/social_repository.dart';
import '../design/bb.dart';

const appDownloadUrl = 'https://github.com/damnsenshi1/baseball/releases/latest';

/// Mesajla gönderilen gönderi bu bağlantıyla taşınır, sohbette kart olarak açılır.
String postLink(String id) => 'baseball://post/$id';

/// Mesajın içindeki gönderi kimliği ve kalan yazı.
({String postId, String text}) splitSharedPost(String body) {
  final m = RegExp(r'baseball://post/([0-9a-fA-F-]{36})').firstMatch(body);
  if (m == null) return (postId: '', text: body);
  return (postId: m[1]!, text: body.replaceFirst(m[0]!, '').trim());
}

/// Önce konuştukların, sonra takip ettiklerin.
final sharePeopleProvider = FutureProvider.autoDispose<List<({String id, String name, String avatar})>>((ref) async {
  ref.watch(authScopeProvider);
  final uid = Supabase.instance.client.auth.currentUser?.id;
  if (uid == null) return const [];
  final chats = await ref.read(messagesRepositoryProvider).conversations();
  final follows = await ref.read(socialRepositoryProvider).following(uid);
  final seen = <String>{};
  return [
    for (final c in chats) if (seen.add(c.userId)) (id: c.userId, name: c.displayName, avatar: c.avatarUrl),
    for (final f in follows) if (seen.add(f.id)) (id: f.id, name: f.displayName, avatar: f.avatarUrl),
  ];
});

/// Gönderiyi uygulama içinde birine yolla ya da dışarıda paylaş.
Future<void> showPostShareSheet(BuildContext context, {required String postId, required String author, required String text}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ShareSheet(postId: postId, author: author, text: text),
    );

class _ShareSheet extends ConsumerStatefulWidget {
  const _ShareSheet({required this.postId, required this.author, required this.text});
  final String postId, author, text;
  @override
  ConsumerState<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends ConsumerState<_ShareSheet> {
  final _picked = <String>{};
  final _note = TextEditingController();
  String _q = '';
  bool _sending = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  String get _outside {
    final t = widget.text.trim();
    final short = t.length > 140 ? '${t.substring(0, 140)}…' : t;
    return '${widget.author}${short.isEmpty ? '' : ': $short'}\n\nBASEBALL uygulamasında gör:\n${postLink(widget.postId)}\nUygulamayı indir: $appDownloadUrl';
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    final note = _note.text.trim();
    final repo = ref.read(messagesRepositoryProvider);
    try {
      await Future.wait([for (final id in _picked) repo.send(id, '${postLink(widget.postId)}${note.isEmpty ? '' : '\n$note'}')]);
      ref.invalidate(conversationsProvider);
      if (!mounted) return;
      final n = _picked.length;
      Navigator.pop(context);
      showMessage(context, n == 1 ? 'Gönderildi.' : '$n kişiye gönderildi.');
    } catch (_) {
      if (mounted) {
        setState(() => _sending = false);
        showMessage(context, 'Gönderilemedi. Bağlantını kontrol edip tekrar dene.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final people = ref.watch(sharePeopleProvider);
    final c = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .58,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
                decoration: const InputDecoration(hintText: 'Kişi ara', prefixIcon: Icon(Icons.search_rounded)),
              ),
            ),
            Expanded(
              child: people.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, __) => Center(child: TextButton(onPressed: () => ref.invalidate(sharePeopleProvider), child: const Text('Kişiler yüklenemedi. Tekrar dene'))),
                data: (all) {
                  final list = _q.isEmpty ? all : all.where((p) => p.name.toLowerCase().contains(_q)).toList();
                  if (list.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Text(_q.isEmpty ? 'Birini takip edince ya da mesajlaşınca burada görünür.' : 'Bu adla kimse yok.', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
                      ),
                    );
                  }
                  return GridView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisExtent: 104),
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final p = list[i];
                      final on = _picked.contains(p.id);
                      return InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => setState(() => on ? _picked.remove(p.id) : _picked.add(p.id)),
                        child: Column(children: [
                          Stack(clipBehavior: Clip.none, children: [
                            Avatar(name: p.name, url: p.avatar, size: 60),
                            if (on)
                              Positioned(
                                right: -2,
                                bottom: -2,
                                child: CircleAvatar(radius: 12, backgroundColor: c.surface, child: CircleAvatar(radius: 10, backgroundColor: c.primary, child: Icon(Icons.check_rounded, size: 15, color: c.onPrimary))),
                              ),
                          ]),
                          const SizedBox(height: 6),
                          Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: Theme.of(context).textTheme.labelMedium),
                        ]),
                      );
                    },
                  );
                },
              ),
            ),
            const Divider(),
            if (_picked.isEmpty)
              Row(children: [
                Expanded(
                  child: TextButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: _outside));
                      if (context.mounted) {
                        Navigator.pop(context);
                        showMessage(context, 'Bağlantı kopyalandı.');
                      }
                    },
                    icon: const Icon(Icons.link_rounded),
                    label: const Text('Bağlantıyı kopyala'),
                  ),
                ),
                Expanded(
                  child: TextButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      Share.share(_outside);
                    },
                    icon: const Icon(Icons.ios_share_rounded),
                    label: const Text('Başka uygulama'),
                  ),
                ),
              ])
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Row(children: [
                  Expanded(child: TextField(controller: _note, maxLength: 500, decoration: const InputDecoration(hintText: 'Mesaj ekle', counterText: ''))),
                  const SizedBox(width: 10),
                  FilledButton(onPressed: _sending ? null : _send, child: Text(_sending ? 'Gidiyor…' : 'Gönder')),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}
