import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../../core/design/bb.dart';
import '../../../core/session/user_prefs.dart';

/// Ses tercihi: birinde değişince hepsinde değişir, telefonda hatırlanır.
class SoundNotifier extends StateNotifier<bool> {
  SoundNotifier(this._key, super.first) {
    unawaited(UserPrefs.getBool(_key).then((v) {
      if (v != null && mounted) state = v;
    }, onError: (_) {}));
  }
  final String _key;
  void toggle() {
    state = !state;
    unawaited(UserPrefs.setBool(_key, state));
  }
}

/// Akışta videolar sessiz başlar, kısa videolarda sesli.
final feedSoundProvider = StateNotifierProvider<SoundNotifier, bool>((ref) => SoundNotifier('akis_sesi', false));
final reelSoundProvider = StateNotifierProvider<SoundNotifier, bool>((ref) => SoundNotifier('video_sesi', true));

String clock(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// Kapağın gerçek boy en oranını bildirir. Eski gönderilerde kayıtlı oran yan
/// dönmüş olabiliyor; ekranda görünen kapak esas alınır.
class VideoCover extends StatefulWidget {
  const VideoCover({super.key, required this.url, required this.fit, this.onRatio});
  final String url;
  final BoxFit fit;
  final ValueChanged<double>? onRatio;
  @override
  State<VideoCover> createState() => _VideoCoverState();
}

class _VideoCoverState extends State<VideoCover> {
  ImageStream? _stream;
  late final _listener = ImageStreamListener((i, _) {
    final r = i.image.width / i.image.height;
    i.dispose();
    if (mounted) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? widget.onRatio?.call(r) : null);
  }, onError: (_, __) {});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.url.isEmpty || widget.onRatio == null || _stream != null) return;
    _stream = CachedNetworkImageProvider(widget.url).resolve(createLocalImageConfiguration(context))..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.url.isEmpty ? const SizedBox.shrink() : CachedNetworkImage(imageUrl: widget.url, fit: widget.fit, fadeInDuration: Duration.zero, errorWidget: (_, __, ___) => const SizedBox.shrink());
}

/// İnce ilerleme çizgisi. Parmakla sürüklenince kalınlaşır, süreyi gösterir.
/// Video hazır değilken çizgi akar; ortada dönen halka kapağı kapatmaz.
class VideoSeekBar extends StatefulWidget {
  const VideoSeekBar(this.controller, {super.key, this.inset = 0, this.onDrag});
  final VideoPlayerController? controller;

  final double inset;
  final ValueChanged<bool>? onDrag;
  @override
  State<VideoSeekBar> createState() => _VideoSeekBarState();
}

class _VideoSeekBarState extends State<VideoSeekBar> {
  double? _drag;
  bool _wasPlaying = false;
  DateTime _last = DateTime(0);

  void _move(double x, double width) {
    final c = widget.controller;
    if (c == null || width <= 0) return;
    setState(() => _drag = (x / width).clamp(0.0, 1.0));
    final now = DateTime.now();
    if (now.difference(_last).inMilliseconds < 120) return;
    _last = now;
    unawaited(c.seekTo(c.value.duration * _drag!));
  }

  Future<void> _end() async {
    final c = widget.controller, to = _drag;
    if (c == null || to == null) return;
    widget.onDrag?.call(false);
    await c.seekTo(c.value.duration * to);
    if (_wasPlaying) await c.play();
    if (mounted) setState(() => _drag = null);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    if (c == null || !c.value.isInitialized) {
      return Padding(
        padding: EdgeInsets.fromLTRB(widget.inset, 14, widget.inset, 0),
        child: const LinearProgressIndicator(minHeight: 3, color: Colors.white, backgroundColor: Colors.white24, semanticsLabel: 'Video yükleniyor'),
      );
    }
    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth - widget.inset * 2;
      return ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: c,
        builder: (context, v, _) {
          final total = v.duration.inMilliseconds, at = _drag ?? (total == 0 ? 0.0 : v.position.inMilliseconds / total).clamp(0.0, 1.0), held = _drag != null;
          return Semantics(
            slider: true,
            label: 'Videonun konumu',
            value: '${clock(v.duration * at)} / ${clock(v.duration)}',
            increasedValue: clock(v.position + const Duration(seconds: 5)),
            decreasedValue: clock(v.position < const Duration(seconds: 5) ? Duration.zero : v.position - const Duration(seconds: 5)),
            onIncrease: () => c.seekTo(v.position + const Duration(seconds: 5)),
            onDecrease: () => c.seekTo(v.position - const Duration(seconds: 5)),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) async {
                _wasPlaying = v.isPlaying;
                _last = DateTime.now();
                _move(d.localPosition.dx - widget.inset, width);
                await _end();
              },
              onHorizontalDragStart: (d) {
                HapticFeedback.selectionClick();
                _wasPlaying = v.isPlaying;
                widget.onDrag?.call(true);
                unawaited(c.pause());
                _move(d.localPosition.dx - widget.inset, width);
              },
              onHorizontalDragUpdate: (d) => _move(d.localPosition.dx - widget.inset, width),
              onHorizontalDragEnd: (_) => _end(),
              onHorizontalDragCancel: _end,
              child: Stack(clipBehavior: Clip.none, alignment: Alignment.bottomCenter, children: [
                if (held)
                  Positioned(
                    bottom: 34,
                    child: Text.rich(
                      TextSpan(text: clock(v.duration * at), children: [TextSpan(text: '  /  ${clock(v.duration)}', style: const TextStyle(color: Colors.white70))]),
                      style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700, shadows: [Shadow(color: Colors.black87, blurRadius: 10)]),
                    ),
                  ),
                SizedBox(
                  height: 22,
                  child: Stack(alignment: Alignment.centerLeft, clipBehavior: Clip.none, children: [
                    Positioned(left: widget.inset, right: widget.inset, child: _line(at, v, total, held ? 6 : 3)),
                    Positioned(
                      left: widget.inset + width * at - (held ? 8 : 5),
                      child: Container(width: held ? 16 : 10, height: held ? 16 : 10, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black45, blurRadius: 6)])),
                    ),
                  ]),
                ),
              ]),
            ),
          );
        },
      );
    });
  }

  Widget _line(double at, VideoPlayerValue v, int total, double h) {
    final loaded = total == 0 || v.buffered.isEmpty ? 0.0 : (v.buffered.last.end.inMilliseconds / total).clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(h),
      child: SizedBox(
        height: h,
        child: Stack(children: [
          const ColoredBox(color: Colors.white24, child: SizedBox.expand()),
          FractionallySizedBox(widthFactor: loaded, child: const ColoredBox(color: Colors.white30, child: SizedBox.expand())),
          FractionallySizedBox(widthFactor: at, child: const ColoredBox(color: Colors.white, child: SizedBox.expand())),
        ]),
      ),
    );
  }
}

/// Video üstündeki yuvarlak düğme.
class VideoButton extends StatelessWidget {
  const VideoButton({super.key, required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: label,
        onPressed: onTap,
        icon: Container(width: 36, height: 36, decoration: BoxDecoration(color: Palet.nightDeep.withValues(alpha: .6), shape: BoxShape.circle), child: Icon(icon, color: Colors.white, size: 20)),
      );
}

/// Dokununca ekranda bir an görünüp kaybolan işaret (oynat, durdur, ses).
class VideoFlash extends StatelessWidget {
  const VideoFlash(this.icon, {super.key});
  final IconData icon;
  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 650),
          builder: (_, t, __) => t == 1
              ? const SizedBox.shrink()
              : Center(
                  child: Opacity(
                    opacity: t < .5 ? 1 : (1 - t) * 2,
                    child: Transform.scale(scale: .85 + t * .25, child: Container(width: 84, height: 84, decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), shape: BoxShape.circle), child: Icon(icon, color: Colors.white, size: 46))),
                  ),
                ),
        ),
      );
}
