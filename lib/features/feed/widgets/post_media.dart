import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../../../core/design/bb.dart';
import '../../../core/media/post_media_view.dart';
import '../../../core/music/music_service.dart';
import '../../../core/music/song_player.dart';
import '../../../core/qa/qa_diagnostics.dart';
import '../../../providers/app_settings_provider.dart';
import '../models/feed_item.dart';
import 'video_parts.dart';

export 'video_parts.dart' show feedSoundProvider;

/// Gönderinin medyası: kaydırılabilir fotoğraflar ya da kendiliğinden oynayan video.
class PostMedia extends StatefulWidget {
  const PostMedia({super.key, required this.item, this.onLike, this.onOpenVideo, this.detail = false});
  final FeedItem item;

  /// Gönderi sayfası: video kırpılmaz, dokununca durur, süresi ve tam ekranı görünür.
  final bool detail;
  final VoidCallback? onLike, onOpenVideo;

  @override
  State<PostMedia> createState() => _PostMediaState();
}

class _PostMediaState extends State<PostMedia> {
  int _page = 0, _hearts = 0;
  double? _cover;

  void _like() {
    widget.onLike?.call();
    setState(() => _hearts++);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final urls = item.mediaUrls;
    if (urls.isEmpty) return const SizedBox.shrink();
    final c = Theme.of(context).colorScheme;
    final video = item.isVideo || looksLikeVideoUrl(urls.first);
    var ratio = ((video ? _cover : null) ?? item.mediaRatio ?? (video ? .8 : 1.0)).clamp(.8, 1.91).toDouble();
    if (widget.detail && video) {
      // Dikey video ekranın üçte ikisini geçmez; altta yazı ve yorumlar kalır.
      final size = MediaQuery.sizeOf(context);
      ratio = ((_cover ?? item.mediaRatio ?? .56).clamp(.5, 1.91)).toDouble();
      if (size.width / ratio > size.height * .62) ratio = size.width / (size.height * .62);
    }
    final body = video
        ? FeedVideo(url: urls.first, cover: item.coverUrl, onOpen: widget.onOpenVideo, onDoubleTap: _like, detail: widget.detail, onRatio: (r) => (r - (_cover ?? 0)).abs() < .02 ? null : setState(() => _cover = r))
        : PageView.builder(
            itemCount: urls.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (_, i) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTap: _like,
              onTap: () => showPhotoViewer(context, urls, i),
              child: Semantics(label: 'Fotoğraf ${i + 1} / ${urls.length}', image: true, child: _Photo(url: urls[i])),
            ),
          );
    return Column(mainAxisSize: MainAxisSize.min, children: [
      AspectRatio(
        aspectRatio: ratio,
        child: Stack(fit: StackFit.expand, children: [
          ColoredBox(color: c.surfaceContainerLow, child: body),
          if (!video && item.song != null) Positioned(right: 4, bottom: 2, child: PhotoSong(id: item.id, song: item.song!)),
          if (_hearts > 0) HeartBurst(key: ValueKey(_hearts)),
          if (urls.length > 1)
            Positioned(
              right: 12,
              top: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .6), borderRadius: BorderRadius.circular(20)),
                child: Text('${_page + 1}/${urls.length}', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
              ),
            ),
        ]),
      ),
      if (urls.length > 1)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < urls.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: i == _page ? 8 : 6,
                height: i == _page ? 8 : 6,
                margin: const EdgeInsets.symmetric(horizontal: 2.5),
                decoration: BoxDecoration(shape: BoxShape.circle, color: i == _page ? c.primary : c.outline),
              ),
          ]),
        ),
    ]);
  }
}

/// Şarkılı fotoğraf ekrandayken, akışın sesi açıksa şarkısı çalar.
class PhotoSong extends ConsumerStatefulWidget {
  const PhotoSong({super.key, required this.id, required this.song});
  final String id;
  final MusicTrack song;
  @override
  ConsumerState<PhotoSong> createState() => _PhotoSongState();
}

class _PhotoSongState extends ConsumerState<PhotoSong> with WidgetsBindingObserver {
  final _p = SongPlayer();
  bool _seen = false, _on = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _p.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused) _p.pause();
    if (s == AppLifecycleState.resumed && _on) _p.resume();
  }

  Future<void> _sync() async {
    final want = _seen && ref.read(feedSoundProvider);
    if (want == _on) return;
    _on = want;
    if (!want) return _p.stop();
    if (!await _p.play(widget.song.audioUrl, start: widget.song.start)) _on = false;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(feedSoundProvider, (_, __) => _sync());
    final on = ref.watch(feedSoundProvider);
    return VisibilityDetector(
      key: ValueKey('sarki-${widget.id}'),
      onVisibilityChanged: (v) {
        if (!mounted) return;
        _seen = v.visibleFraction > .6;
        _sync();
      },
      child: VideoButton(icon: on ? Icons.volume_up_rounded : Icons.volume_off_rounded, label: on ? 'Sesi kapat' : 'Sesi aç', onTap: ref.read(feedSoundProvider.notifier).toggle),
    );
  }
}

class _Photo extends ConsumerWidget {
  const _Photo({required this.url});
  final String url;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saver = ref.watch(appSettingsProvider.select((s) => s.dataSaver));
    final c = Theme.of(context).colorScheme;
    return CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      memCacheWidth: saver ? 720 : 1280,
      fadeInDuration: const Duration(milliseconds: 150),
      placeholder: (_, __) => ColoredBox(color: c.surfaceContainerHigh),
      errorWidget: (_, __, ___) => Center(child: Icon(Icons.image_not_supported_outlined, color: c.onSurfaceVariant, size: 34)),
    );
  }
}

/// Çift dokununca beliren kalp.
class HeartBurst extends StatefulWidget {
  const HeartBurst({super.key});
  @override
  State<HeartBurst> createState() => _HeartBurstState();
}

class _HeartBurstState extends State<HeartBurst> with SingleTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 700))..forward();
  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: _a,
          builder: (_, __) {
            final t = _a.value;
            if (t == 1) return const SizedBox.shrink();
            final scale = t < .3 ? Curves.easeOutBack.transform(t / .3) : 1.0;
            return Center(
              child: Opacity(
                opacity: t < .65 ? 1 : (1 - (t - .65) / .35).clamp(0.0, 1.0),
                child: Transform.scale(scale: scale, child: const Icon(Icons.favorite_rounded, color: Colors.white, size: 108, shadows: [Shadow(color: Colors.black38, blurRadius: 18)])),
              ),
            );
          },
        ),
      );
}

/// Ekrana gelince sessiz oynar, çıkınca durur, uzaklaşınca bellekten atılır.
class FeedVideo extends ConsumerStatefulWidget {
  const FeedVideo({super.key, required this.url, this.cover = '', this.onOpen, this.onDoubleTap, this.detail = false, this.onRatio});
  final String url, cover;
  final bool detail;
  final ValueChanged<double>? onRatio;
  final VoidCallback? onOpen, onDoubleTap;
  @override
  ConsumerState<FeedVideo> createState() => _FeedVideoState();
}

class _FeedVideoState extends ConsumerState<FeedVideo> with WidgetsBindingObserver {
  VideoPlayerController? _c;
  bool _loading = false, _failed = false, _wanted = false, _allowed = false, _stopped = false;
  int _taps = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) {
      _c?.pause();
    } else if (_wanted && !_stopped) {
      _c?.play();
    }
  }

  void _seen(VisibilityInfo v) {
    if (!mounted) return;
    final saver = ref.read(appSettingsProvider).dataSaver && !_allowed;
    _wanted = v.visibleFraction > .55 && !saver;
    if (_wanted) {
      if (_c == null) {
        _load();
      } else if (!_stopped) {
        _c!.play();
      }
    } else {
      _c?.pause();
    }
  }

  Future<void> _load() async {
    if (_loading || _failed) return;
    _loading = true;
    final c = VideoPlayerController.networkUrl(Uri.parse(widget.url), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
    try {
      await c.initialize().timeout(const Duration(seconds: 20));
      if (!mounted) return unawaited(c.dispose());
      await c.setLooping(true);
      await c.setVolume(ref.read(feedSoundProvider) ? 1 : 0);
      if (!mounted) return unawaited(c.dispose());
      setState(() => _c = c);
      if (widget.cover.isEmpty) widget.onRatio?.call(c.value.aspectRatio);
      if (_wanted && !_stopped) await c.play();
    } catch (e, st) {
      unawaited(c.dispose());
      QaDiagnostics.record(e, stack: st, kind: 'post_video_init', context: widget.url);
      if (mounted) setState(() => _failed = true);
    } finally {
      _loading = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _c?.dispose();
    super.dispose();
  }

  void _tap(bool saver) {
    if (_failed) {
      setState(() => _failed = false);
      _allowed = _wanted = true;
      _load();
    } else if (_c == null && saver && !_allowed) {
      setState(() => _allowed = _wanted = true);
      _load();
    } else if (widget.detail && _c != null) {
      setState(() {
        _stopped = !_stopped;
        _taps++;
      });
      _stopped ? _c!.pause() : _c!.play();
    } else {
      _open();
    }
  }

  void _open() {
    _c?.pause();
    widget.onOpen?.call();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(feedSoundProvider, (_, on) => _c?.setVolume(on ? 1 : 0));
    final sound = ref.watch(feedSoundProvider);
    final saver = ref.watch(appSettingsProvider.select((s) => s.dataSaver));
    final c = _c, waiting = saver && !_allowed, fit = widget.detail ? BoxFit.contain : BoxFit.cover;
    final mute = VideoButton(icon: sound ? Icons.volume_up_rounded : Icons.volume_off_rounded, label: sound ? 'Sesi kapat' : 'Sesi aç', onTap: ref.read(feedSoundProvider.notifier).toggle);
    return VisibilityDetector(
      key: ValueKey('video-${widget.url}'),
      onVisibilityChanged: _seen,
      child: Stack(fit: StackFit.expand, children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _tap(saver),
          onDoubleTap: widget.onDoubleTap,
          child: Stack(fit: StackFit.expand, children: [
            const ColoredBox(color: Palet.nightDeep),
            VideoCover(url: widget.cover, fit: fit, onRatio: widget.onRatio),
            if (c != null) FittedBox(fit: fit, clipBehavior: Clip.hardEdge, child: SizedBox(width: c.value.size.width, height: c.value.size.height, child: VideoPlayer(c))),
            if (_failed)
              const ColoredBox(color: Colors.black54, child: Center(child: Text('Video açılamadı.\nTekrar denemek için dokun.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 16))))
            else if ((c == null && waiting) || _stopped)
              const Center(child: Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 68, shadows: [Shadow(color: Colors.black45, blurRadius: 14)])),
            if (_taps > 0 && !_stopped) VideoFlash(Icons.play_arrow_rounded, key: ValueKey(_taps)),
          ]),
        ),
        if (!_failed && !(c == null && waiting))
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black54])),
              child: widget.detail
                  ? Column(mainAxisSize: MainAxisSize.min, children: [
                      Row(children: [
                        const SizedBox(width: 14),
                        Expanded(child: c == null ? const SizedBox.shrink() : ValueListenableBuilder(valueListenable: c, builder: (_, v, __) => Text('${clock(v.position)} / ${clock(v.duration)}', style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()])))),
                        mute, VideoButton(icon: Icons.fullscreen_rounded, label: 'Tam ekran', onTap: _open), const SizedBox(width: 4)]),
                      Padding(padding: const EdgeInsets.only(bottom: 4), child: VideoSeekBar(c, inset: 14)),
                    ])
                  : Row(children: [
                      const SizedBox(width: 14),
                      if (c != null)
                        Expanded(
                          child: ValueListenableBuilder(
                            valueListenable: c,
                            builder: (_, v, __) => Text(clock(v.duration - v.position), style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()])),
                          ),
                        )
                      else
                        const Expanded(child: LinearProgressIndicator(minHeight: 3, color: Colors.white, backgroundColor: Colors.white24, semanticsLabel: 'Video yükleniyor')),
                      mute,
                    ]),
            ),
          ),
      ]),
    );
  }
}

/// Fotoğrafları tam ekran, yakınlaştırarak ve kaydırarak gösterir.
Future<void> showPhotoViewer(BuildContext context, List<String> urls, [int start = 0]) => Navigator.of(context, rootNavigator: true).push(PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (_, a, __) => FadeTransition(opacity: a, child: _PhotoViewer(urls: urls, start: start)),
    ));

class _PhotoViewer extends StatefulWidget {
  const _PhotoViewer({required this.urls, required this.start});
  final List<String> urls;
  final int start;
  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final _pages = PageController(initialPage: widget.start);
  late int _page = widget.start;
  bool _zoomed = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: Stack(children: [
          PageView.builder(
            controller: _pages,
            physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
            onPageChanged: (i) => setState(() => _page = i),
            itemCount: widget.urls.length,
            itemBuilder: (_, i) => _Zoom(url: widget.urls[i], onZoom: (z) => z == _zoomed ? null : setState(() => _zoomed = z)),
          ),
          SafeArea(
            child: Row(children: [
              IconButton(tooltip: 'Kapat', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28)),
              const Spacer(),
              if (widget.urls.length > 1) Text('${_page + 1}/${widget.urls.length}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              const SizedBox(width: 18),
            ]),
          ),
        ]),
      );
}

class _Zoom extends StatefulWidget {
  const _Zoom({required this.url, required this.onZoom});
  final String url;
  final ValueChanged<bool> onZoom;
  @override
  State<_Zoom> createState() => _ZoomState();
}

class _ZoomState extends State<_Zoom> {
  final _t = TransformationController();
  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        onDoubleTapDown: (d) {
          final on = _t.value.getMaxScaleOnAxis() > 1.05;
          final p = d.localPosition;
          _t.value = on ? Matrix4.identity() : (Matrix4.identity()..translateByDouble(-p.dx * 1.4, -p.dy * 1.4, 0, 1)..scaleByDouble(2.4, 2.4, 1, 1));
          widget.onZoom(!on);
        },
        child: InteractiveViewer(
          transformationController: _t,
          maxScale: 5,
          onInteractionEnd: (_) => widget.onZoom(_t.value.getMaxScaleOnAxis() > 1.05),
          child: Center(
            child: CachedNetworkImage(
              imageUrl: widget.url,
              fit: BoxFit.contain,
              placeholder: (_, __) => const CircularProgressIndicator(color: Colors.white70),
              errorWidget: (_, __, ___) => const Text('Fotoğraf açılamadı.', style: TextStyle(color: Colors.white)),
            ),
          ),
        ),
      );
}
