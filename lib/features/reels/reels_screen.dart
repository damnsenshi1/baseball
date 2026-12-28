import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:video_player/video_player.dart';

import '../../core/design/bb.dart';
import '../../core/qa/qa_diagnostics.dart';
import '../../core/social/rich_body.dart';
import '../../providers/app_settings_provider.dart';
import '../comments/comments.dart';
import '../feed/models/feed_item.dart';
import '../feed/providers/feed_providers.dart';
import '../feed/widgets/post_actions.dart';
import '../feed/widgets/post_media.dart' show HeartBurst;
import '../monetization/monetization.dart';
import '../social/providers/follow_providers.dart';

export 'reel_composer.dart';

/// Kısa videolar: tam ekran, yukarı kaydırarak sonraki.
class ReelsScreen extends ConsumerStatefulWidget {
  const ReelsScreen({super.key, this.embedded = false, this.startPostId = ''});
  final bool embedded;

  /// Akıştan açılan video ilk sırada gelir.
  final String startPostId;
  @override
  ConsumerState<ReelsScreen> createState() => _ReelsScreenState();
}

class _ReelsScreenState extends ConsumerState<ReelsScreen> {
  final _pages = PageController();
  int _i = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final feed = ref.watch(videoFeedProvider);
    final first = widget.startPostId.isEmpty ? null : ref.watch(postByIdProvider(widget.startPostId));
    final items = <FeedItem>[
      if (first?.valueOrNull case final x?) if (x.imageUrl.isNotEmpty) x,
      for (final x in feed.valueOrNull ?? const <FeedItem>[]) if (x.imageUrl.isNotEmpty && x.id != widget.startPostId) x,
    ];
    final waiting = (first?.isLoading ?? false) || (feed.isLoading && items.isEmpty);
    final Widget body;
    if (waiting) {
      body = const Center(child: CircularProgressIndicator(color: Colors.white70));
    } else if (items.isEmpty) {
      body = feed.hasError
          ? EmptyNote(text: 'Videolar yüklenemedi. Bağlantını kontrol et.', action: 'Tekrar dene', onAction: () => ref.invalidate(videoFeedProvider))
          : EmptyNote(title: 'Henüz video yok', text: 'Golünü, antrenmanını ya da en iyi hareketini paylaş.', action: 'Video paylaş', onAction: () => context.push('/reels/create'));
    } else {
      final pages = withSponsors(items, watchSponsors(ref, 'video'), ref.watch(monetizationProvider).valueOrNull?.every ?? 8);
      body = PageView.builder(
        controller: _pages,
        scrollDirection: Axis.vertical,
        allowImplicitScrolling: true, // Sıradaki video önceden hazırlanır.
        itemCount: pages.length,
        onPageChanged: (i) {
          setState(() => _i = i);
          if (i > pages.length - 4) ref.read(videoFeedProvider.notifier).loadMore();
        },
        itemBuilder: (_, i) => switch (pages[i]) {
          final Sponsor s => SponsorReel(s, key: ValueKey('reklam-${s.id}')),
          final x => _ReelPage(key: ValueKey((x as FeedItem).id), item: x, active: i == _i, near: (i - _i).abs() <= 1),
        },
      );
    }
    final view = Theme(
      data: appTheme(Brightness.dark),
      child: Stack(fit: StackFit.expand, children: [
        const ColoredBox(color: Palet.nightDeep),
        body,
        SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: Row(children: [
              if (!widget.embedded) IconButton(tooltip: 'Geri', onPressed: () => context.canPop() ? context.pop() : context.go('/home'), icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white)) else const SizedBox(width: 16),
              Text('Kısa videolar', style: display(28, color: Colors.white).copyWith(shadows: const [Shadow(color: Colors.black54, blurRadius: 8)])),
              const Spacer(),
              IconButton(tooltip: 'Video paylaş', onPressed: () => context.push('/reels/create'), icon: const Icon(Icons.photo_camera_outlined, color: Colors.white, size: 28, shadows: [Shadow(color: Colors.black54, blurRadius: 8)])),
              const SizedBox(width: 4),
            ]),
          ),
        ),
      ]),
    );
    return widget.embedded ? view : AnnotatedRegion<SystemUiOverlayStyle>(value: SystemUiOverlayStyle.light, child: Scaffold(backgroundColor: Palet.nightDeep, body: view));
  }
}

class _ReelPage extends ConsumerStatefulWidget {
  const _ReelPage({super.key, required this.item, required this.active, required this.near});
  final FeedItem item;
  final bool active, near;
  @override
  ConsumerState<_ReelPage> createState() => _ReelPageState();
}

class _ReelPageState extends ConsumerState<_ReelPage> with WidgetsBindingObserver {
  VideoPlayerController? _c;
  AudioPlayer? _music;
  bool _loading = false, _failed = false, _stopped = false, _allowed = false;
  int _hearts = 0;

  FeedItem get item => widget.item;
  bool get _play => widget.active && !_stopped && TickerMode.of(context);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync(); // Üstüne sayfa açılınca TickerMode kapanır, video durur.
  }

  @override
  void didUpdateWidget(_ReelPage old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      _stopped = false;
      _c?.seekTo(Duration.zero);
    }
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _sync();
    } else {
      _c?.pause();
      _music?.pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _c?.dispose();
    _music?.dispose();
    super.dispose();
  }

  void _sync() {
    if (!widget.near) {
      _c?.dispose();
      _c = null;
      _music?.dispose();
      _music = null;
      return;
    }
    final saver = ref.read(appSettingsProvider).dataSaver;
    if (_c == null) {
      if (!saver || (widget.active && _allowed)) _load();
      return;
    }
    if (_play) {
      _c!.play();
      _playMusic();
    } else {
      _c!.pause();
      _music?.pause();
    }
  }

  Future<void> _playMusic() async {
    final a = item.audioUrl;
    if (a.isEmpty) return;
    try {
      if (_music != null) return _music!.resume();
      final p = _music = AudioPlayer();
      await p.setReleaseMode(ReleaseMode.loop);
      await p.play(a.startsWith('asset://') ? AssetSource(a.substring(8)) : UrlSource(a));
    } catch (_) {
      // Müzik açılamazsa video kendi sesiyle sürer.
      _c?.setVolume(1);
    }
  }

  Future<void> _load() async {
    if (_loading || _failed) return;
    _loading = true;
    final c = VideoPlayerController.networkUrl(Uri.parse(item.imageUrl));
    try {
      await c.initialize().timeout(const Duration(seconds: 25));
      await c.setLooping(true);
      await c.setVolume(item.audioUrl.isEmpty ? 1 : 0);
      if (!mounted || !widget.near) return unawaited(c.dispose());
      setState(() => _c = c);
      _sync();
    } catch (e, st) {
      unawaited(c.dispose());
      QaDiagnostics.record(e, stack: st, kind: 'reel_video', context: item.imageUrl);
      if (mounted) setState(() => _failed = true);
    } finally {
      _loading = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(postStateProvider.select((m) => m[item.id])) ?? PostState.of(item);
    final a = PostActions(context, ref, item);
    final saver = ref.watch(appSettingsProvider.select((x) => x.dataSaver));
    final text = cleanPostText(item.body);
    final c = _c;
    final wide = (c?.value.aspectRatio ?? .56) > .8;
    const shadow = [Shadow(color: Colors.black54, blurRadius: 8)];
    Widget act(IconData icon, String label, String hint, VoidCallback tap, {Color color = Colors.white}) => Semantics(
          button: true,
          label: hint,
          excludeSemantics: true,
          child: InkResponse(
            onTap: tap,
            radius: 34,
            child: SizedBox(
              width: 66,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(children: [Icon(icon, color: color, size: 32, shadows: shadow), const SizedBox(height: 3), Text(label, maxLines: 1, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600, shadows: shadow))]),
              ),
            ),
          ),
        );

    return Stack(fit: StackFit.expand, children: [
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: () {
          a.like(only: true);
          setState(() => _hearts++);
        },
        onTap: () {
          if (_failed) {
            setState(() => _failed = false);
            _load();
          } else if (c == null) {
            _allowed = true;
            _load();
            setState(() {});
          } else {
            setState(() => _stopped = !_stopped);
            _sync();
          }
        },
        child: Stack(fit: StackFit.expand, children: [
          if (item.coverUrl.isNotEmpty) CachedNetworkImage(imageUrl: item.coverUrl, fit: (item.mediaRatio ?? .56) > .8 ? BoxFit.contain : BoxFit.cover, errorWidget: (_, __, ___) => const SizedBox.shrink()),
          // Yatay video kırpılmaz, dikey video ekranı doldurur.
          if (c != null) FittedBox(fit: wide ? BoxFit.contain : BoxFit.cover, clipBehavior: Clip.hardEdge, child: SizedBox(width: c.value.size.width, height: c.value.size.height, child: VideoPlayer(c))),
          if (_failed)
            const Center(child: Text('Video açılamadı.\nTekrar denemek için dokun.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 16)))
          else if (c == null)
            Center(child: saver && !_allowed ? const Icon(Icons.play_circle_fill_rounded, size: 76, color: Colors.white) : const CircularProgressIndicator(color: Colors.white70))
          else if (_stopped)
            const Center(child: Icon(Icons.play_arrow_rounded, size: 92, color: Colors.white70)),
          if (_hearts > 0) HeartBurst(key: ValueKey(_hearts)),
        ]),
      ),
      const IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment(0, .15), end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xB3000000)])))),
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 4, 12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Row(children: [
                      Avatar(name: item.author, url: item.authorAvatarUrl, size: 42, onTap: () => context.push('/user/${item.userId}')),
                      const SizedBox(width: 10),
                      Flexible(
                        child: GestureDetector(
                          onTap: () => context.push('/user/${item.userId}'),
                          child: Text(item.author, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700, shadows: shadow)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      FollowButton(userId: item.userId, name: item.author, initial: item.isFollowing ? Follow.following : Follow.none, onDark: true, hideWhenFollowing: true),
                    ]),
                    if (text.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .35),
                          child: SingleChildScrollView(child: RichBody(text, collapsedLines: 2, linkColor: Palet.cream, style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.35, shadows: shadow))),
                        ),
                      ),
                    if (item.audioTitle.isNotEmpty || item.locationLabel.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Row(children: [
                          Icon(item.audioTitle.isNotEmpty ? Icons.music_note_rounded : Icons.location_on_outlined, size: 17, color: Colors.white),
                          const SizedBox(width: 5),
                          Flexible(child: Text(item.audioTitle.isNotEmpty ? item.audioTitle : item.locationLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500))),
                        ]),
                      ),
                  ]),
                ),
                Column(mainAxisSize: MainAxisSize.min, children: [
                  act(s.liked ? Icons.favorite_rounded : Icons.favorite_border_rounded, s.likes > 0 && !item.likesHidden ? compactCount(s.likes) : 'Beğen', '${s.liked ? 'Beğeniyi kaldır' : 'Beğen'}${item.likesHidden ? '' : ', ${s.likes} beğeni'}', a.like, color: s.liked ? Palet.live : Colors.white),
                  act(Icons.mode_comment_outlined, s.comments > 0 ? compactCount(s.comments) : 'Yorum', 'Yorumlar, ${s.comments}', () => showComments(context, item)),
                  act(Icons.send_outlined, 'Gönder', 'Gönder', a.share),
                  act(s.saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded, s.saved ? 'Kayıtlı' : 'Kaydet', s.saved ? 'Kaydedilenlerden çıkar' : 'Kaydet', a.save),
                  act(Icons.more_horiz_rounded, 'Diğer', 'Diğer seçenekler', a.menu),
                ]),
              ]),
            ),
            if (c != null)
              VideoProgressIndicator(c, allowScrubbing: true, padding: EdgeInsets.zero, colors: const VideoProgressColors(playedColor: Palet.cream, bufferedColor: Colors.white30, backgroundColor: Colors.white24))
            else
              const SizedBox(height: 4),
          ]),
        ),
      ),
    ]);
  }
}
