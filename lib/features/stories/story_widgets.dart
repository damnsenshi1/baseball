import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/design/bb.dart';
import '../../providers/user_provider.dart';
import 'stories_providers.dart';
import 'story_viewer.dart';

export 'story_composer.dart';
export 'story_viewer.dart';

/// Ana sayfanın üstündeki hikâye sırası.
class StoryBar extends ConsumerWidget {
  const StoryBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = Supabase.instance.client.auth.currentUser?.id;
    final all = ref.watch(storiesProvider).valueOrNull ?? const <Story>[];
    final viewed = ref.watch(viewedStoryIdsProvider).valueOrNull ?? const <String>{};
    final me = ref.watch(userProfileProvider);
    final mine = [for (final s in all) if (s.userId == uid) s];
    final groups = groupStories(all, viewed, except: uid);
    final c = Theme.of(context).colorScheme;
    final myName = me.displayName.isEmpty ? me.username : me.displayName;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.25,
      child: SizedBox(
        height: 106,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          itemCount: groups.length + 1,
          itemBuilder: (_, i) {
            if (i == 0) {
              return _Bubble(
                label: 'Hikâyen',
                onTap: () => mine.isEmpty ? context.push('/story/create') : openStories(context, ref, [mine]),
                child: Stack(clipBehavior: Clip.none, children: [
                  Avatar(name: myName, url: me.avatarUrl, size: 68, ring: mine.isNotEmpty),
                  Positioned(
                    right: -4,
                    bottom: -4,
                    child: Semantics(
                      button: true,
                      label: 'Hikâye ekle',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => context.push('/story/create'),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Container(width: 25, height: 25, decoration: BoxDecoration(color: c.primary, shape: BoxShape.circle, border: Border.all(color: c.surface, width: 2.5)), child: Icon(Icons.add_rounded, size: 17, color: c.onPrimary)),
                        ),
                      ),
                    ),
                  ),
                ]),
              );
            }
            final g = groups[i - 1];
            return _Bubble(
              label: g.first.authorName.split(' ').first,
              onTap: () => openStories(context, ref, groups, start: i - 1),
              child: Avatar(name: g.first.authorName, url: g.first.authorAvatarUrl, size: 68, ring: true, ringSeen: g.every((s) => viewed.contains(s.id))),
            );
          },
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.label, required this.child, required this.onTap});
  final String label;
  final Widget child;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 82,
          child: Column(children: [
            const SizedBox(height: 4),
            child,
            const SizedBox(height: 6),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 14, height: 1.2)),
          ]),
        ),
      );
}
