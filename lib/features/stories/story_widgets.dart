import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/design/bb.dart';
import '../../providers/user_provider.dart';
import '../shop/shop_art.dart' show FramedAvatar;
import 'stories_providers.dart';
import 'story_overlay.dart';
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

/// Kişinin güncel hikâyeleri ve hepsinin görülüp görülmediği. Kendinin ve takip ettiklerinin.
final storyOfProvider = Provider.family<({List<Story> list, bool seen}), String>((ref, id) {
  final viewed = ref.watch(viewedStoryIdsProvider).valueOrNull ?? const <String>{};
  final list = [for (final s in ref.watch(storiesProvider).valueOrNull ?? const <Story>[]) if (s.userId == id && !s.expired) s];
  return (list: list, seen: list.isNotEmpty && list.every((s) => viewed.contains(s.id)));
});

/// Profil resmi: hikâyesi varsa halkalıdır ve dokununca hikâye açılır; basılı
/// tutunca ya da hikâye yoksa [onTap] çalışır. Kapladığı yer değişmez.
class StoryAvatar extends ConsumerWidget {
  const StoryAvatar({super.key, required this.userId, required this.name, this.url = '', this.size = 42, this.frame = '', this.animate = false, this.onTap, this.stories});
  final String userId, name, url, frame;
  final double size;
  final bool animate;
  final VoidCallback? onTap;

  /// Takip edilmeyen birinin profilinde hikâyeler ayrıca verilir.
  final List<Story>? stories;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final own = stories == null ? ref.watch(storyOfProvider(userId)) : null;
    final viewed = stories == null ? const <String>{} : ref.watch(viewedStoryIdsProvider).valueOrNull ?? const <String>{};
    final list = own?.list ?? stories!, seen = own?.seen ?? list.every((s) => viewed.contains(s.id));
    final framed = FramedAvatar.has(frame), c = Theme.of(context).colorScheme;
    if (list.isEmpty) {
      return framed ? FramedAvatar(frame: frame, size: size, animate: animate, child: Avatar(name: name, url: url, size: size, onTap: onTap)) : Avatar(name: name, url: url, size: size, onTap: onTap);
    }
    // Halka çerçevenin dışındadır; çerçeve küçülür, toplam yer aynı kalır.
    final full = framed ? size * FramedAvatar.scale : size, line = full > 70 ? 3.5 : 2.5, gap = full > 70 ? 3.0 : 2.0, inner = full - (line + gap) * 2;
    return Semantics(
      button: true,
      label: '$name hikâyesi',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => openStories(context, ref, [list]),
        onLongPress: onTap,
        child: Container(
          width: full,
          height: full,
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, color: c.surface, border: Border.all(color: seen ? c.outline : c.tertiary, width: line)),
          child: framed ? FramedAvatar(frame: frame, size: inner / FramedAvatar.scale, animate: animate, child: Avatar(name: name, url: url, size: inner / FramedAvatar.scale)) : Avatar(name: name, url: url, size: inner),
        ),
      ),
    );
  }
}

/// Hikâyenin küçük hâli: zemin, fotoğraf, çizim ve yazılar yerinde.
class StoryThumb extends StatelessWidget {
  const StoryThumb(this.story, {super.key});
  final Story story;

  @override
  Widget build(BuildContext context) {
    final s = story;
    num part(String kind) => s.editorOverlays.where((o) => o['kind'] == kind).firstOrNull?['color'] as num? ?? 0;
    const full = Size(360, 640);
    return IgnorePointer(
      child: MediaQuery.withNoTextScaling(
        child: FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox.fromSize(
            size: full,
            child: Stack(fit: StackFit.expand, clipBehavior: Clip.hardEdge, children: [
              if (s.imageUrl.isEmpty)
                ColoredBox(color: storyBackgrounds[part('background').toInt().clamp(0, storyBackgrounds.length - 1)])
              else if (s.isVideo)
                const ColoredBox(color: Palet.navy, child: Icon(Icons.play_circle_outline_rounded, color: Palet.cream, size: 120))
              else
                Transform.translate(
                  offset: storyShift(s.mediaX, s.mediaY, s.mediaScale, full),
                  child: Transform.scale(scale: s.mediaScale, child: storyFiltered(part('filter').toInt(), CachedNetworkImage(imageUrl: s.imageUrl, fit: BoxFit.cover, memCacheWidth: 420, errorWidget: (_, __, ___) => const ColoredBox(color: Palet.navy)))),
                ),
              for (final o in s.editorOverlays)
                if (o['kind'] == 'draw' && o['strokes'] is List) CustomPaint(painter: StoryDrawing([for (final x in o['strokes'] as List) if (x is Map) Map<String, dynamic>.from(x)])),
              for (final o in s.editorOverlays.map(StoryOverlay.from))
                if (o.kind != 'background' && o.text.isNotEmpty || o.data.isNotEmpty) PlacedOverlay(overlay: o),
              if (s.editorOverlays.isEmpty && s.text.isNotEmpty) Center(child: StoryOverlayView(overlay: StoryOverlay(kind: 'text', text: s.text))),
            ]),
          ),
        ),
      ),
    );
  }
}
