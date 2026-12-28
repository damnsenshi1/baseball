import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';

import '../../core/music/music_picker.dart';
import '../../core/music/song_player.dart';
import '../../core/design/bb.dart';
import '../../core/social/people_picker.dart';
import '../../core/social/rich_body.dart';
import '../social/data/messages_repository.dart';
import '../v23/v23_social_repository.dart';
import 'stories_providers.dart';
import 'story_overlay.dart';

/// Hikâyeleri açar: kişiler arasında kaydırılır, biten kişiden sonrakine geçer.
Future<void> openStories(BuildContext context, WidgetRef ref, List<List<Story>> groups, {int start = 0}) async {
  final full = [for (final g in groups) if (g.isNotEmpty) g];
  if (full.isEmpty) return;
  await Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
    opaque: false,
    transitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (_, a, __) => FadeTransition(opacity: a, child: StoryViewerScreen(groups: full, start: start.clamp(0, full.length - 1))),
  ));
  if (context.mounted) ref.invalidate(viewedStoryIdsProvider);
}

class StoryViewerScreen extends ConsumerStatefulWidget {
  const StoryViewerScreen({super.key, this.stories = const [], this.groups = const [], this.start = 0});
  final List<Story> stories;
  final List<List<Story>> groups;
  final int start;
  @override
  ConsumerState<StoryViewerScreen> createState() => _StoryViewerState();
}

class _StoryViewerState extends ConsumerState<StoryViewerScreen> {
  late final _groups = widget.groups.isNotEmpty ? widget.groups : [widget.stories];
  late final _pages = PageController(initialPage: widget.start);
  late int _page = widget.start;
  double _drag = 0;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _move(int by) {
    final to = _page + by;
    if (to < 0) return;
    if (to >= _groups.length) {
      Navigator.maybePop(context);
      return;
    }
    _pages.animateToPage(to, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: Palet.nightDeep),
        child: GestureDetector(
          onVerticalDragUpdate: (d) => setState(() => _drag = (_drag + d.delta.dy).clamp(0, 600)),
          onVerticalDragEnd: (d) {
            if (_drag > 120 || (d.primaryVelocity ?? 0) > 700) {
              Navigator.maybePop(context);
            } else {
              setState(() => _drag = 0);
            }
          },
          child: Transform.translate(
            offset: Offset(0, _drag),
            child: Scaffold(
              backgroundColor: Palet.nightDeep,
              resizeToAvoidBottomInset: true,
              body: PageView.builder(
                controller: _pages,
                onPageChanged: (i) => setState(() => _page = i),
                itemCount: _groups.length,
                itemBuilder: (_, i) => _PersonStories(key: ValueKey(_groups[i].first.userId), stories: _groups[i], active: i == _page, onNext: () => _move(1), onBack: () => _move(-1)),
              ),
            ),
          ),
        ),
      );
}

class _PersonStories extends ConsumerStatefulWidget {
  const _PersonStories({super.key, required this.stories, required this.active, required this.onNext, required this.onBack});
  final List<Story> stories;
  final bool active;
  final VoidCallback onNext, onBack;
  @override
  ConsumerState<_PersonStories> createState() => _PersonStoriesState();
}

class _PersonStoriesState extends ConsumerState<_PersonStories> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final _progress = AnimationController(vsync: this)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _next();
    });
  final _audio = SongPlayer();
  final _reply = TextEditingController();
  final _focus = FocusNode();
  VideoPlayerController? _video;
  late int _i = _firstUnseen();
  int _gen = 0, _holds = 0;
  bool _muted = false, _sending = false, _failed = false;

  Story get _story => widget.stories[_i];
  bool get _mine => _story.userId == Supabase.instance.client.auth.currentUser?.id;
  bool get _paused => _holds > 0 || !widget.active;

  int _firstUnseen() {
    final seen = ref.read(viewedStoryIdsProvider).valueOrNull ?? const <String>{};
    final i = widget.stories.indexWhere((s) => !seen.contains(s.id));
    return i < 0 ? 0 : i;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _focus.addListener(() => _focus.hasFocus ? _hold() : _release());
    if (widget.active) _start();
  }

  @override
  void didUpdateWidget(_PersonStories old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      _start();
    } else if (!widget.active && old.active) {
      _stopAll();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused) _hold();
    if (s == AppLifecycleState.resumed && _holds > 0) _release();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _gen++;
    _video?.dispose();
    _audio.dispose();
    _progress.dispose();
    _reply.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _stopAll() {
    _gen++;
    _progress.stop();
    _audio.stop();
    _video?.dispose();
    _video = null;
  }

  Future<void> _start() async {
    _stopAll();
    final gen = _gen, s = _story;
    _failed = false;
    _progress.reset();
    if (mounted) setState(() {});
    unawaited(ref.read(storiesRepositoryProvider).markViewed(s.id, ownerId: s.userId));
    if (s.audioUrl.isNotEmpty && !_muted) {
      unawaited(_audio.play(s.audioUrl, start: s.song!.start, overVideo: s.isVideo).then((ok) {
        if (!mounted || gen != _gen) return;
        // Şarkı açılamazsa video kendi sesiyle sürer.
        if (!ok) {
          _video?.setVolume(_muted ? 0 : 1);
        } else if (_paused) {
          _audio.pause();
        }
      }));
    }
    if (!s.isVideo) {
      final words = s.text.split(RegExp(r'\s+')).length;
      _progress.duration = Duration(milliseconds: s.audioUrl.isNotEmpty ? 15000 : (5000 + (words > 12 ? (words - 12) * 250 : 0)).clamp(5000, 12000));
      if (!_paused) unawaited(_progress.forward());
      return;
    }
    final v = VideoPlayerController.networkUrl(Uri.parse(s.imageUrl));
    try {
      await v.initialize().timeout(const Duration(seconds: 20));
      if (!mounted || gen != _gen) return unawaited(v.dispose());
      await v.setVolume(_muted || s.audioUrl.isNotEmpty ? 0 : 1);
      _video = v;
      _progress.duration = v.value.duration > Duration.zero ? v.value.duration : const Duration(seconds: 10);
      setState(() {});
      if (!_paused) {
        await v.play();
        if (gen == _gen) unawaited(_progress.forward());
      }
    } catch (_) {
      unawaited(v.dispose());
      if (mounted && gen == _gen) setState(() => _failed = true);
    }
  }

  void _hold() {
    _holds++;
    _progress.stop();
    _video?.pause();
    _audio.pause();
  }

  void _release() {
    if (_holds > 0) _holds--;
    if (_paused || !mounted) return;
    if (!_story.isVideo || _video != null) _progress.forward();
    _video?.play();
    if (!_muted && _story.audioUrl.isNotEmpty) _audio.resume();
  }

  Future<T?> _while<T>(Future<T?> Function() f) async {
    _hold();
    try {
      return await f();
    } finally {
      _release();
    }
  }

  void _next() {
    if (_i < widget.stories.length - 1) {
      _i++;
      _start();
    } else {
      widget.onNext();
    }
  }

  void _back() {
    if (_i > 0) {
      _i--;
      _start();
    } else {
      widget.onBack();
      _start();
    }
  }

  Future<void> _like(bool liked) async {
    HapticFeedback.lightImpact();
    final s = _story;
    try {
      await ref.read(storiesRepositoryProvider).setLiked(s.id, !liked);
      ref.invalidate(likedStoryIdsProvider);
    } catch (_) {
      if (mounted) showMessage(context, 'Beğeni kaydedilemedi.');
    }
  }

  Future<void> _send([String? emoji]) async {
    final text = emoji ?? _reply.text.trim();
    if (text.isEmpty || _sending) return;
    final s = _story;
    setState(() => _sending = true);
    try {
      await ref.read(messagesRepositoryProvider).send(s.userId, emoji == null ? 'Hikâyene yanıt verdi:\n$text' : 'Hikâyene tepki verdi: $text');
      ref.invalidate(conversationsProvider);
      _reply.clear();
      _focus.unfocus();
      if (mounted) showMessage(context, 'Gönderildi.');
    } catch (_) {
      if (mounted) showMessage(context, 'Gönderilemedi. Yazın duruyor, tekrar dene.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _forward() => _while<void>(() async {
        final s = _story;
        final p = await showPeoplePicker(context, ref, title: 'Kime gönderilsin?');
        if (p == null || !mounted) return;
        try {
          await ref.read(messagesRepositoryProvider).send('${p['id']}', '${s.authorName} hikâyesi${s.text.isEmpty ? '' : ': ${s.text}'}${s.imageUrl.isEmpty ? '' : '\n${s.imageUrl}'}');
          if (mounted) showMessage(context, 'Gönderildi.');
        } catch (_) {
          if (mounted) showMessage(context, 'Gönderilemedi. Tekrar dene.');
        }
      });

  Future<void> _viewers() => _while<void>(() => showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => _Viewers(storyId: _story.id)));

  Future<void> _menu() async {
    final s = _story, mine = _mine;
    await _while<void>(() async {
      final red = Theme.of(context).colorScheme.error;
      final v = await showModalBottomSheet<String>(
        context: context,
        builder: (sheet) {
          Widget row(String id, IconData icon, String text, {bool danger = false}) => ListTile(leading: Icon(icon, color: danger ? red : null), title: Text(text, style: danger ? TextStyle(color: red) : null), onTap: () => Navigator.pop(sheet, id));
          return SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (mine) ...[
                row('viewers', Icons.visibility_outlined, 'Görenler'),
                row('highlight', Icons.auto_awesome_outlined, 'Öne çıkar'),
                row('archive', Icons.history_rounded, 'Hikâye arşivi'),
                row('delete', Icons.delete_outline_rounded, 'Hikâyeyi sil', danger: true),
              ] else ...[
                row('hide', Icons.visibility_off_outlined, '${s.authorName} hikâyelerini gizle'),
                row('report', Icons.flag_outlined, 'Şikâyet et', danger: true),
              ],
              const SizedBox(height: 8),
            ]),
          );
        },
      );
      if (v == null || !mounted) return;
      final repo = ref.read(storiesRepositoryProvider);
      try {
        switch (v) {
          case 'viewers':
            await _viewers();
          case 'archive':
            await context.push('/story-archive');
          case 'highlight':
            await _highlight(s);
          case 'delete':
            final yes = await showDialog<bool>(
              context: context,
              builder: (d) => AlertDialog(
                title: const Text('Hikâye silinsin mi?'),
                content: const Text('Artık kimse göremez.'),
                actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Vazgeç')), TextButton(style: TextButton.styleFrom(foregroundColor: red), onPressed: () => Navigator.pop(d, true), child: const Text('Sil'))],
              ),
            );
            if (yes != true) return;
            await repo.deleteOwn(s.id);
            ref.invalidate(storiesProvider);
            if (mounted) Navigator.pop(context);
          case 'hide':
            await repo.muteUser(s.userId);
            ref.invalidate(storiesProvider);
            if (mounted) Navigator.pop(context);
          case 'report':
            final ok = await repo.report(s.id);
            if (mounted) showMessage(context, ok ? 'Şikâyetin alındı.' : 'Şikâyet gönderilemedi. Tekrar dene.');
        }
      } catch (_) {
        if (mounted) showMessage(context, 'İşlem tamamlanamadı. Tekrar dene.');
      }
    });
  }

  Future<void> _highlight(Story s) async {
    final repo = ref.read(v23SocialRepositoryProvider);
    var rows = await repo.highlights();
    if (rows.isEmpty) {
      await repo.createHighlight('Öne çıkanlar');
      rows = await repo.highlights();
    }
    if (!mounted || rows.isEmpty) return;
    final picked = rows.length == 1
        ? rows.first
        : await showModalBottomSheet<Map<String, dynamic>>(
            context: context,
            builder: (sheet) => SafeArea(child: ListView(shrinkWrap: true, children: [for (final x in rows) ListTile(title: Text('${x['title'] ?? 'Öne çıkanlar'}'), onTap: () => Navigator.pop(sheet, x))])),
          );
    if (picked == null) return;
    await repo.addStoryToHighlight('${picked['id']}', s.id);
    ref.invalidate(highlightsProvider);
    if (mounted) showMessage(context, 'Profilinde öne çıkarıldı.');
  }

  Future<void> _tapOverlay(StoryOverlay o) => _while<void>(() async {
        if (o.kind == 'music' && _story.song != null) await showSong(context, _story.song!);
        if (o.kind == 'mention') await openUsername(context, o.text.replaceFirst('@', ''));
        if (o.kind == 'hashtag' && mounted) await context.push('/topic/${Uri.encodeComponent(o.text.replaceFirst('#', ''))}');
        if (o.kind == 'match' && o.data['id'] != null && mounted) await context.push('/match/${o.data['sport'] ?? 'soccer'}/${Uri.encodeComponent('${o.data['league']}')}/${Uri.encodeComponent('${o.data['id']}')}');
      });

  @override
  Widget build(BuildContext context) {
    final s = _story;
    final liked = (ref.watch(likedStoryIdsProvider).valueOrNull ?? const <String>{}).contains(s.id);
    return SafeArea(
      child: Column(children: [
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: 9 / 16,
              child: ClipRRect(borderRadius: BorderRadius.circular(16), child: _canvas(s)),
            ),
          ),
        ),
        _mine ? _ownerBar() : _replyBar(liked),
      ]),
    );
  }

  Widget _canvas(Story s) {
    final v = _video;
    return LayoutBuilder(builder: (context, box) {
      return Stack(fit: StackFit.expand, children: [
        if (s.imageUrl.isEmpty)
          ColoredBox(color: storyBackgrounds[(s.editorOverlays.where((o) => o['kind'] == 'background').firstOrNull?['color'] as num? ?? 0).toInt().clamp(0, storyBackgrounds.length - 1)])
        else
          ColoredBox(
            color: Colors.black,
            child: Transform.translate(
              offset: storyShift(s.mediaX, s.mediaY, s.mediaScale, box.biggest),
              child: Transform.scale(
                scale: s.mediaScale,
                child: storyFiltered((s.editorOverlays.where((o) => o['kind'] == 'filter').firstOrNull?['color'] as num? ?? 0).toInt(), s.isVideo
                    ? (v == null
                        ? Center(child: _failed ? const Text('Video açılamadı.', style: TextStyle(color: Colors.white)) : const CircularProgressIndicator(color: Colors.white70))
                        : FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: SizedBox(width: v.value.size.width, height: v.value.size.height, child: VideoPlayer(v))))
                    : CachedNetworkImage(imageUrl: s.imageUrl, fit: BoxFit.cover, placeholder: (_, __) => const Center(child: CircularProgressIndicator(color: Colors.white70)), errorWidget: (_, __, ___) => const Center(child: Text('Fotoğraf açılamadı.', style: TextStyle(color: Colors.white))))),
              ),
            ),
          ),
        const IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment(0, -.6), colors: [Color(0x99000000), Color(0x00000000)])))),
        // Sola dokun: önceki, sağa dokun: sonraki, basılı tut: durdur.
        Row(children: [
          for (final (flex, f, label) in [(1, _back, 'Önceki'), (2, _next, 'Sonraki')])
            Expanded(
              flex: flex,
              child: Semantics(
                label: label,
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _focus.hasFocus ? _focus.unfocus() : f(),
                  onLongPressStart: (_) => _hold(),
                  onLongPressEnd: (_) => _release(),
                ),
              ),
            ),
        ]),
        for (final o in s.editorOverlays)
          if (o['kind'] == 'draw' && o['strokes'] is List) IgnorePointer(child: CustomPaint(painter: StoryDrawing([for (final x in o['strokes'] as List) if (x is Map) Map<String, dynamic>.from(x)]))),
        for (final o in s.editorOverlays.map(StoryOverlay.from))
          if (o.kind != 'background' && o.text.isNotEmpty || o.data.isNotEmpty)
            PlacedOverlay(
              overlay: o,
              child: const {'mention', 'hashtag', 'match', 'music'}.contains(o.kind) ? GestureDetector(onTap: () => _tapOverlay(o), child: StoryOverlayView(overlay: o)) : IgnorePointer(child: StoryOverlayView(overlay: o)),
            ),
        if (s.editorOverlays.isEmpty && s.text.isNotEmpty) IgnorePointer(child: Center(child: StoryOverlayView(overlay: StoryOverlay(kind: 'text', text: s.text)))),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
              child: AnimatedBuilder(
                animation: _progress,
                builder: (_, __) => Row(children: [
                  for (var i = 0; i < widget.stories.length; i++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(minHeight: 3, value: i < _i ? 1 : i == _i ? _progress.value : 0, color: Colors.white, backgroundColor: Colors.white38)),
                      ),
                    ),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 2, 0),
              child: Row(children: [
                Avatar(name: s.authorName, url: s.authorAvatarUrl, size: 42, onTap: () => _while<void>(() => context.push('/user/${s.userId}'))),
                const SizedBox(width: 10),
                Expanded(
                  child: GestureDetector(
                    onTap: () => _while<void>(() => context.push('/user/${s.userId}')),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(s.authorName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700, height: 1.2)),
                      Text([shortAgo(s.createdAt), if (s.closeFriendsOnly) 'Yakın arkadaşlar'].join(', '), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.3)),
                      if (s.song case final song?)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _while<void>(() => showSong(context, song)),
                          child: Row(children: [
                            const Icon(Icons.music_note_rounded, size: 15, color: Colors.white),
                            const SizedBox(width: 3),
                            Flexible(child: Text(song.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.4, fontWeight: FontWeight.w600))),
                          ]),
                        ),
                    ]),
                  ),
                ),
                if (s.isVideo || s.audioUrl.isNotEmpty)
                  IconButton(
                    tooltip: _muted ? 'Sesi aç' : 'Sesi kapat',
                    onPressed: () {
                      setState(() => _muted = !_muted);
                      _video?.setVolume(_muted || s.audioUrl.isNotEmpty ? 0 : 1);
                      if (s.audioUrl.isNotEmpty) _muted ? _audio.pause() : (_audio.ready ? _audio.resume() : _start());
                    },
                    icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: Colors.white),
                  ),
                IconButton(tooltip: 'Seçenekler', onPressed: _menu, icon: const Icon(Icons.more_horiz_rounded, color: Colors.white)),
                IconButton(tooltip: 'Kapat', onPressed: () => Navigator.maybePop(context), icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28)),
              ]),
            ),
          ]),
        ),
        if (_focus.hasFocus)
          Positioned.fill(
            top: 90,
            child: GestureDetector(
              onTap: _focus.unfocus,
              child: ColoredBox(
                color: Colors.black54,
                child: Center(
                  child: Wrap(spacing: 18, runSpacing: 18, alignment: WrapAlignment.center, children: [
                    for (final e in const ['❤️', '🔥', '👏', '💪', '😂', '😮']) GestureDetector(onTap: () => _send(e), child: Text(e, style: const TextStyle(fontSize: 42))),
                  ]),
                ),
              ),
            ),
          ),
      ]);
    });
  }

  Widget _ownerBar() => SizedBox(
        height: 64,
        child: Row(children: [
          TextButton.icon(style: TextButton.styleFrom(foregroundColor: Colors.white), onPressed: _viewers, icon: const Icon(Icons.visibility_outlined), label: const Text('Görenler')),
          const Spacer(),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: () => _while<void>(() async {
              try {
                await _highlight(_story);
              } catch (_) {
                if (mounted) showMessage(context, 'Öne çıkarılamadı. Tekrar dene.');
              }
            }),
            icon: const Icon(Icons.auto_awesome_outlined),
            label: const Text('Öne çıkar'),
          ),
          const SizedBox(width: 6),
        ]),
      );

  Widget _replyBar(bool liked) {
    final typing = _focus.hasFocus;
    OutlineInputBorder line(double w) => OutlineInputBorder(borderRadius: BorderRadius.circular(26), borderSide: BorderSide(color: Colors.white70, width: w));
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 9, 4, 9),
      child: Row(children: [
        Expanded(
          child: TextField(
            controller: _reply,
            focusNode: _focus,
            style: const TextStyle(color: Colors.white, fontSize: 16),
            cursorColor: Colors.white,
            textInputAction: TextInputAction.send,
            maxLength: 500,
            onTapOutside: (_) {},
            onSubmitted: (_) => _send(),
            decoration: InputDecoration(
              hintText: '${_story.authorName.split(' ').first} için mesaj yaz',
              hintMaxLines: 1,
              hintStyle: const TextStyle(color: Colors.white, fontSize: 16),
              counterText: '',
              filled: false,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              border: line(1.3),
              enabledBorder: line(1.3),
              focusedBorder: line(2),
            ),
          ),
        ),
        if (typing)
          IconButton(tooltip: 'Gönder', onPressed: _sending ? null : _send, icon: _sending ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 28))
        else ...[
          IconButton(tooltip: liked ? 'Beğeniyi kaldır' : 'Beğen', onPressed: () => _like(liked), icon: Icon(liked ? Icons.favorite_rounded : Icons.favorite_border_rounded, color: liked ? Palet.live : Colors.white, size: 29)),
          IconButton(tooltip: 'Birine gönder', onPressed: _forward, icon: const Icon(Icons.send_outlined, color: Colors.white, size: 26)),
        ],
      ]),
    );
  }
}

class _Viewers extends ConsumerWidget {
  const _Viewers({required this.storyId});
  final String storyId;
  @override
  Widget build(BuildContext context, WidgetRef ref) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .6,
          child: ref.watch(_viewersProvider(storyId)).when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, __) => EmptyNote(text: 'Görenler yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(_viewersProvider(storyId))),
                data: (rows) => Column(children: [
                  Text(rows.isEmpty ? 'Görenler' : '${rows.length} kişi gördü', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Expanded(
                    child: rows.isEmpty
                        ? const EmptyNote(text: 'Hikâyeni henüz kimse görmedi.')
                        : ListView.builder(
                            itemCount: rows.length,
                            itemBuilder: (_, i) {
                              final p = rows[i];
                              final user = '${p['username'] ?? ''}', name = '${p['display_name'] ?? ''}'.trim().isEmpty ? user : '${p['display_name']}';
                              return ListTile(
                                leading: Avatar(name: name, url: '${p['avatar_url'] ?? ''}', size: 46),
                                title: Text(name),
                                subtitle: Text('@$user'),
                                trailing: p['liked'] == true ? Icon(Icons.favorite_rounded, color: Theme.of(context).colorScheme.tertiary, semanticLabel: 'Beğendi') : null,
                                onTap: () => context.push('/user/${p['id']}'),
                              );
                            },
                          ),
                  ),
                ]),
              ),
        ),
      );
}

final _viewersProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, id) => ref.read(storiesRepositoryProvider).viewers(id));
