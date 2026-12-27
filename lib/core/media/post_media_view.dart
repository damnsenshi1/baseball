import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../qa/qa_diagnostics.dart';
import '../../providers/app_settings_provider.dart';

bool looksLikeVideoUrl(String url) {
  final u = url.toLowerCase().split('?').first;
  return u.endsWith('.mp4') ||
      u.endsWith('.mov') ||
      u.endsWith('.m4v') ||
      u.endsWith('.webm') ||
      u.endsWith('.m3u8');
}

Future<void> showPostMediaViewer(
  BuildContext context, {
  required String url,
  String mediaType = 'auto',
}) async {
  if (url.trim().isEmpty) return;
  await Navigator.of(context, rootNavigator: true).push<void>(
    PageRouteBuilder<void>(
      opaque: true,
      barrierColor: Colors.black,
      transitionDuration: const Duration(milliseconds: 180),
      reverseTransitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (_, animation, __) => FadeTransition(
        opacity: animation,
        child: _FullScreenMediaViewer(url: url, mediaType: mediaType),
      ),
    ),
  );
}

/// Ortak post/Reels medya oynatıcısı. Gönderideki görsel/video tam ekran
/// açılabilir; video tek dokunmada oynat/duraklat, çift dokunmada büyütür.
class PostMediaView extends ConsumerWidget {
  const PostMediaView({
    super.key,
    required this.url,
    this.mediaType = 'auto',
    this.maxHeight = 420,
    this.onOpen,
    this.onDoubleTap,
  });

  final String url;
  final String mediaType;
  final double maxHeight;
  final VoidCallback? onOpen;
  final VoidCallback? onDoubleTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dataSaver = ref.watch(appSettingsProvider.select((s) => s.dataSaver));
    final isVideo = mediaType.toLowerCase() == 'video' || looksLikeVideoUrl(url);
    final open = onOpen ??
        () => showPostMediaViewer(
              context,
              url: url,
              mediaType: isVideo ? 'video' : 'image',
            );
    if (isVideo) {
      return _InlineVideo(
        key: ValueKey(url),
        url: url,
        maxHeight: maxHeight,
        onOpen: open,
        onDoubleTap: onDoubleTap,
        lazyLoad: dataSaver,
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: open,
      onDoubleTap: onDoubleTap,
      child: Stack(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: CachedNetworkImage(
              imageUrl: url,
              width: double.infinity,
              fit: BoxFit.contain,
              memCacheHeight: dataSaver ? 900 : 1600,
              placeholder: (_, __) => const AspectRatio(
                aspectRatio: 16 / 9,
                child: ColoredBox(
                  color: Colors.black12,
                  child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                ),
              ),
              errorWidget: (_, __, ___) => const AspectRatio(
                aspectRatio: 16 / 9,
                child: ColoredBox(
                  color: Colors.black26,
                  child: Center(child: Icon(Icons.broken_image_outlined)),
                ),
              ),
            ),
          ),
          Positioned(
            right: 9,
            top: 9,
            child: Material(
              color: Colors.black54,
              shape: const CircleBorder(),
              child: IconButton(
                tooltip: 'Tam ekran',
                onPressed: open,
                icon: const Icon(Icons.open_in_full_rounded, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineVideo extends StatefulWidget {
  const _InlineVideo({
    super.key,
    required this.url,
    required this.maxHeight,
    required this.onOpen,
    required this.lazyLoad,
    this.onDoubleTap,
  });
  final String url;
  final double maxHeight;
  final VoidCallback onOpen;
  final bool lazyLoad;
  final VoidCallback? onDoubleTap;

  @override
  State<_InlineVideo> createState() => _InlineVideoState();
}

class _InlineVideoState extends State<_InlineVideo> {
  VideoPlayerController? _controller;
  bool _ready = false;
  bool _failed = false;
  bool _muted = true;

  @override
  void initState() {
    super.initState();
    if (!widget.lazyLoad) _init();
  }

  @override
  void didUpdateWidget(covariant _InlineVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      if (widget.lazyLoad) {
        final old = _controller;
        _controller = null;
        _ready = false;
        _failed = false;
        old?.dispose();
        if (mounted) setState(() {});
      } else {
        _init();
      }
    } else if (oldWidget.lazyLoad && !widget.lazyLoad && !_ready && !_failed) {
      _init();
    }
  }

  Future<void> _init() async {
    final old = _controller;
    _controller = null;
    if (mounted) {
      setState(() {
        _ready = false;
        _failed = false;
      });
    }
    if (old != null) await old.dispose();
    try {
      final c = VideoPlayerController.networkUrl(Uri.parse(widget.url));
      _controller = c;
      await c.initialize().timeout(const Duration(seconds: 14));
      await c.setLooping(false);
      await c.setVolume(_muted ? 0 : 1);
      if (mounted && identical(_controller, c)) setState(() => _ready = true);
    } catch (e, st) {
      QaDiagnostics.record(e, stack: st, kind: 'post_video_init', context: widget.url);
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _toggle() async {
    final c = _controller;
    if (c == null) return;
    if (c.value.isPlaying) {
      await c.pause();
    } else {
      if (c.value.position >= c.value.duration && c.value.duration > Duration.zero) {
        await c.seekTo(Duration.zero);
      }
      await c.play();
    }
    if (mounted) setState(() {});
  }

  Future<void> _stop() async {
    final c = _controller;
    if (c == null) return;
    await c.pause();
    await c.seekTo(Duration.zero);
    if (mounted) setState(() {});
  }

  Future<void> _openFullscreen() async {
    final c = _controller;
    if (c != null && c.value.isPlaying) {
      await c.pause();
      if (mounted) setState(() {});
    }
    widget.onOpen();
  }

  String _clock(Duration d) {
    final total = d.inSeconds.clamp(0, 24 * 60 * 60);
    final min = total ~/ 60;
    final sec = total % 60;
    return '$min:${sec.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return SizedBox(
        height: math.min(widget.maxHeight, 300),
        child: ColoredBox(
          color: Colors.black87,
          child: Center(
            child: FilledButton.tonalIcon(
              onPressed: _init,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Videoyu tekrar yükle'),
            ),
          ),
        ),
      );
    }
    if (!_ready || _controller == null) {
      return SizedBox(
        height: math.min(widget.maxHeight, 300),
        child: ColoredBox(
          color: Colors.black,
          child: Center(
            child: widget.lazyLoad
                ? FilledButton.tonalIcon(
                    onPressed: _init,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Videoyu yükle'),
                  )
                : const CircularProgressIndicator(),
          ),
        ),
      );
    }

    final c = _controller!;
    return LayoutBuilder(
      builder: (context, box) {
        final ratio = c.value.aspectRatio > 0 ? c.value.aspectRatio : 16 / 9;
        final availableWidth = box.maxWidth.isFinite ? box.maxWidth : MediaQuery.sizeOf(context).width;
        final platformCap = kIsWeb ? 380.0 : 500.0;
        final safeMaxHeight = math.min(math.min(widget.maxHeight, platformCap), MediaQuery.sizeOf(context).height * .68);
        var videoWidth = availableWidth;
        var videoHeight = videoWidth / ratio;
        if (videoHeight > safeMaxHeight) {
          videoHeight = safeMaxHeight;
          videoWidth = videoHeight * ratio;
        }
        final stageHeight = math.max(210.0, math.min(safeMaxHeight, videoHeight));
        final compactControls = math.min(videoWidth, availableWidth) < 420;

        return Container(
          width: double.infinity,
          height: stageHeight,
          color: Colors.black,
          alignment: Alignment.center,
          child: SizedBox(
            width: math.min(videoWidth, availableWidth),
            height: math.min(videoHeight, stageHeight),
            child: Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _toggle,
                  onDoubleTap: widget.onDoubleTap ?? _openFullscreen,
                  child: VideoPlayer(c),
                ),
                ValueListenableBuilder<VideoPlayerValue>(
                  valueListenable: c,
                  builder: (_, value, __) => Stack(
                    fit: StackFit.expand,
                    children: [
                      if (value.isBuffering)
                        const Center(child: CircularProgressIndicator(color: Colors.white70)),
                      Center(
                        child: AnimatedOpacity(
                          opacity: value.isPlaying || value.isBuffering ? 0 : 1,
                          duration: const Duration(milliseconds: 120),
                          child: IgnorePointer(
                            ignoring: value.isPlaying || value.isBuffering,
                            child: IconButton.filledTonal(
                              onPressed: _toggle,
                              iconSize: 38,
                              icon: const Icon(Icons.play_arrow_rounded),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 8,
                        right: 8,
                        bottom: 8,
                        child: Material(
                          color: Colors.black.withValues(alpha: .62),
                          borderRadius: BorderRadius.circular(18),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            child: Row(
                              children: [
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  constraints: const BoxConstraints.tightFor(width: 34, height: 34),
                                  padding: EdgeInsets.zero,
                                  tooltip: value.isPlaying ? 'Duraklat' : 'Oynat',
                                  onPressed: _toggle,
                                  icon: Icon(value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  constraints: const BoxConstraints.tightFor(width: 34, height: 34),
                                  padding: EdgeInsets.zero,
                                  tooltip: 'Durdur ve başa sar',
                                  onPressed: _stop,
                                  icon: const Icon(Icons.stop_rounded, color: Colors.white),
                                ),
                                if (!compactControls) Text(_clock(value.position), style: const TextStyle(color: Colors.white70, fontSize: 10)),
                                Expanded(
                                  child: VideoProgressIndicator(
                                    c,
                                    allowScrubbing: true,
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 14),
                                    colors: const VideoProgressColors(
                                      playedColor: Colors.white,
                                      bufferedColor: Colors.white38,
                                      backgroundColor: Colors.white12,
                                    ),
                                  ),
                                ),
                                if (!compactControls) Text(_clock(value.duration), style: const TextStyle(color: Colors.white70, fontSize: 10)),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  constraints: const BoxConstraints.tightFor(width: 34, height: 34),
                                  padding: EdgeInsets.zero,
                                  tooltip: _muted ? 'Sesi aç' : 'Sesi kapat',
                                  onPressed: () async {
                                    _muted = !_muted;
                                    await c.setVolume(_muted ? 0 : 1);
                                    if (mounted) setState(() {});
                                  },
                                  icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: Colors.white),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  constraints: const BoxConstraints.tightFor(width: 34, height: 34),
                                  padding: EdgeInsets.zero,
                                  tooltip: 'Tam ekran',
                                  onPressed: _openFullscreen,
                                  icon: const Icon(Icons.open_in_full_rounded, color: Colors.white),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FullScreenMediaViewer extends StatelessWidget {
  const _FullScreenMediaViewer({required this.url, required this.mediaType});
  final String url;
  final String mediaType;

  @override
  Widget build(BuildContext context) {
    final video = mediaType.toLowerCase() == 'video' || looksLikeVideoUrl(url);
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            video ? _FullScreenVideo(url: url) : _ZoomableImage(url: url),
            Positioned(
              left: 10,
              top: 10,
              child: Material(
                color: Colors.black54,
                shape: const CircleBorder(),
                child: IconButton(
                  tooltip: 'Kapat',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ZoomableImage extends StatefulWidget {
  const _ZoomableImage({required this.url});
  final String url;

  @override
  State<_ZoomableImage> createState() => _ZoomableImageState();
}

class _ZoomableImageState extends State<_ZoomableImage> {
  final TransformationController _transform = TransformationController();
  bool _zoomed = false;

  void _doubleTap() {
    _zoomed = !_zoomed;
    _transform.value = _zoomed
        ? Matrix4.diagonal3Values(2.4, 2.4, 1)
        : Matrix4.identity();
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        onDoubleTap: _doubleTap,
        child: InteractiveViewer(
          transformationController: _transform,
          minScale: .8,
          maxScale: 5,
          boundaryMargin: const EdgeInsets.all(80),
          child: Center(
            child: CachedNetworkImage(
              imageUrl: widget.url,
              fit: BoxFit.contain,
              placeholder: (_, __) => const Center(child: CircularProgressIndicator(color: Colors.white70)),
              errorWidget: (_, __, ___) => const Center(child: Icon(Icons.broken_image_outlined, color: Colors.white70, size: 44)),
            ),
          ),
        ),
      );
}

class _FullScreenVideo extends StatefulWidget {
  const _FullScreenVideo({required this.url});
  final String url;

  @override
  State<_FullScreenVideo> createState() => _FullScreenVideoState();
}

class _FullScreenVideoState extends State<_FullScreenVideo> {
  VideoPlayerController? _controller;
  bool _failed = false;
  bool _muted = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final c = VideoPlayerController.networkUrl(Uri.parse(widget.url));
      _controller = c;
      await c.initialize().timeout(const Duration(seconds: 16));
      await c.setLooping(false);
      await c.setVolume(1);
      await c.play();
      if (mounted) setState(() {});
    } catch (e, st) {
      QaDiagnostics.record(e, stack: st, kind: 'fullscreen_video_init', context: widget.url);
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _toggle() async {
    final c = _controller;
    if (c == null) return;
    c.value.isPlaying ? await c.pause() : await c.play();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (_failed) {
      return Center(
        child: FilledButton.tonalIcon(
          onPressed: () {
            setState(() => _failed = false);
            _init();
          },
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Videoyu tekrar yükle'),
        ),
      );
    }
    if (c == null || !c.value.isInitialized) {
      return const Center(child: CircularProgressIndicator(color: Colors.white70));
    }
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: c,
      builder: (_, value, __) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggle,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: AspectRatio(
                aspectRatio: value.aspectRatio > 0 ? value.aspectRatio : 16 / 9,
                child: VideoPlayer(c),
              ),
            ),
            if (value.isBuffering)
              const Center(child: CircularProgressIndicator(color: Colors.white70)),
            if (!value.isPlaying && !value.isBuffering)
              Center(
                child: IconButton.filled(
                  onPressed: _toggle,
                  iconSize: 48,
                  icon: const Icon(Icons.play_arrow_rounded),
                ),
              ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 18,
              child: Material(
                color: Colors.black.withValues(alpha: .62),
                borderRadius: BorderRadius.circular(20),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: _toggle,
                        icon: Icon(value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white),
                      ),
                      Expanded(
                        child: VideoProgressIndicator(
                          c,
                          allowScrubbing: true,
                          padding: const EdgeInsets.symmetric(vertical: 18),
                          colors: const VideoProgressColors(
                            playedColor: Colors.white,
                            bufferedColor: Colors.white38,
                            backgroundColor: Colors.white12,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: _muted ? 'Sesi aç' : 'Sesi kapat',
                        onPressed: () async {
                          _muted = !_muted;
                          await c.setVolume(_muted ? 0 : 1);
                          if (mounted) setState(() {});
                        },
                        icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
