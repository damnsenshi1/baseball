import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/design/bb.dart';
import '../../auth/data/account_switcher.dart';
import '../../feed/providers/feed_providers.dart';
import '../data/social_repository.dart';

enum Follow { none, requested, following }

/// Takip durumu tek yerde tutulur; akışta takip edince profil ve video da bilir.
class FollowsNotifier extends StateNotifier<Map<String, Follow>> {
  FollowsNotifier(this._ref) : super(const {});
  final Ref _ref;
  final _busy = <String>{};

  void set(String userId, Follow value) {
    if (mounted) state = {...state, userId: value};
  }

  Future<bool> toggle(String userId, Follow current) async {
    if (!_busy.add(userId)) return true;
    final repo = _ref.read(socialRepositoryProvider);
    set(userId, current == Follow.none ? Follow.following : Follow.none);
    try {
      switch (current) {
        case Follow.following:
          await repo.unfollow(userId);
        case Follow.requested:
          await repo.cancelFollowRequest(userId);
        case Follow.none:
          set(userId, await repo.requestFollow(userId) == 'requested' ? Follow.requested : Follow.following);
      }
      _ref.invalidate(profileStatsProvider);
      _ref.invalidate(followingFeedProvider);
      return true;
    } catch (_) {
      set(userId, current);
      return false;
    } finally {
      _busy.remove(userId);
    }
  }
}

final followsProvider = StateNotifierProvider<FollowsNotifier, Map<String, Follow>>((ref) {
  ref.watch(authScopeProvider);
  return FollowsNotifier(ref);
});

/// Seni takip eden kişiyi takipçilerinden çıkarır. Gizli hesapta yeniden istek göndermesi gerekir.
Future<bool> removeFollower(BuildContext context, WidgetRef ref, String userId) async {
  try {
    await ref.read(socialRepositoryProvider).removeFollower(userId);
    ref.invalidate(profileStatsProvider);
    return true;
  } catch (_) {
    if (context.mounted) showMessage(context, 'Çıkarılamadı. Bağlantını kontrol et.');
    return false;
  }
}

class FollowButton extends ConsumerWidget {
  const FollowButton({super.key, required this.userId, required this.name, this.initial = Follow.none, this.onDark = false, this.hideWhenFollowing = false, this.large = false, this.followsMe = false});
  final String userId, name;
  final Follow initial;
  final bool onDark, hideWhenFollowing, large, followsMe;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final changed = ref.watch(followsProvider.select((m) => m[userId]));
    final s = changed ?? initial;
    if (userId.isEmpty || userId == Supabase.instance.client.auth.currentUser?.id) return const SizedBox.shrink();
    if (hideWhenFollowing && initial == Follow.following && s == Follow.following) return const SizedBox.shrink();

    Future<void> tap() async {
      if (s == Follow.following) {
        // O da seni takip ediyorsa iki yönü birden bitirebilirsin.
        final mutual = followsMe || await ref.read(socialRepositoryProvider).followsMe(userId).catchError((_) => false);
        if (!context.mounted) return;
        final v = await showModalBottomSheet<String>(
          context: context,
          builder: (sheet) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('$name takipten çıkarılsın mı?', textAlign: TextAlign.center, style: Theme.of(sheet).textTheme.titleLarge),
                const SizedBox(height: 18),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: Theme.of(sheet).colorScheme.error, foregroundColor: Theme.of(sheet).colorScheme.onError),
                  onPressed: () => Navigator.pop(sheet, 'ben'),
                  child: const Text('Takipten çık'),
                ),
                if (mutual) ...[
                  const SizedBox(height: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(foregroundColor: Theme.of(sheet).colorScheme.error),
                    onPressed: () => Navigator.pop(sheet, 'ikimiz'),
                    child: const FittedBox(child: Text('Takipten çık, o da beni bıraksın')),
                  ),
                  const SizedBox(height: 4),
                  Text('Kendisine haber verilmez.', textAlign: TextAlign.center, style: Theme.of(sheet).textTheme.bodySmall),
                ],
                TextButton(onPressed: () => Navigator.pop(sheet), child: const Text('Vazgeç')),
              ]),
            ),
          ),
        );
        if (v == null || !context.mounted) return;
        if (v == 'ikimiz' && !await removeFollower(context, ref, userId)) return;
      }
      final done = await ref.read(followsProvider.notifier).toggle(userId, s);
      if (!done && context.mounted) showMessage(context, 'Takip güncellenemedi. Bağlantını kontrol edip tekrar dene.');
    }

    final label = switch (s) { Follow.following => 'Takiptesin', Follow.requested => 'İstek gönderildi', Follow.none => followsMe ? 'Geri takip et' : 'Takip et' };
    final size = Size(0, large ? 48 : 38);
    final pad = EdgeInsets.symmetric(horizontal: large ? 20 : 16);
    const text = TextStyle(fontFamily: 'Barlow', fontSize: 15, fontWeight: FontWeight.w700);
    if (onDark) {
      return OutlinedButton(
        style: OutlinedButton.styleFrom(minimumSize: size, padding: pad, foregroundColor: Colors.white, side: const BorderSide(color: Colors.white70, width: 1.3), textStyle: text, tapTargetSize: MaterialTapTargetSize.padded),
        onPressed: tap,
        child: Text(label),
      );
    }
    return s == Follow.none
        ? FilledButton(style: FilledButton.styleFrom(minimumSize: size, padding: pad, textStyle: text), onPressed: tap, child: Text(label))
        : OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: size, padding: pad, textStyle: text), onPressed: tap, child: Text(label));
  }
}
