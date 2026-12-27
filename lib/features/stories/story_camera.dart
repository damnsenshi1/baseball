import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../core/design/bb.dart';
import 'story_gallery.dart';

/// Hikâyenin ilk ekranı: canlı kamera. Dokununca fotoğraf, basılı tutunca video.
class StoryCamera extends StatefulWidget {
  const StoryCamera({super.key, required this.onFile, required this.onAssets, required this.onText, required this.onClose, required this.onMode});
  final Future<void> Function(XFile file, {required bool video}) onFile;
  final Future<void> Function(List<AssetEntity> assets) onAssets;
  final VoidCallback onText, onClose;

  /// 0 gönderi, 1 kısa video
  final ValueChanged<int> onMode;
  @override
  State<StoryCamera> createState() => _StoryCameraState();
}

enum _Cam { starting, ready, denied, none }

class _StoryCameraState extends State<StoryCamera> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const _max = Duration(seconds: 60);
  static List<CameraDescription> _cameras = const [];
  static bool _front = false;

  late final _ring = AnimationController(vsync: this, duration: _max)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _stop();
    });
  CameraController? _c;
  _Cam _state = _Cam.starting;
  FlashMode _flash = FlashMode.off;
  double _zoom = 1, _zoomFrom = 1, _zoomMax = 1;
  int _timer = 0, _count = 0;
  bool _busy = false, _recording = false, _holding = false;
  Offset? _focusAt;
  Timer? _focusOff;
  Uint8List? _last;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
    _lastPhoto();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focusOff?.cancel();
    _ring.dispose();
    _c?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // Kamera arkada açık kalmaz; dönünce yeniden başlar.
    if (s == AppLifecycleState.paused) {
      final old = _c;
      _c = null;
      _recording = false;
      _ring.reset();
      old?.dispose();
      if (mounted) setState(() => _state = _Cam.starting);
    } else if (s == AppLifecycleState.resumed && _c == null) {
      _start();
    }
  }

  Future<void> _start() async {
    try {
      final r = await [Permission.camera, Permission.microphone].request();
      if (!mounted) return;
      if (r[Permission.camera]?.isGranted != true) return setState(() => _state = _Cam.denied);
      if (_cameras.isEmpty) _cameras = await availableCameras();
      if (!mounted) return;
      if (_cameras.isEmpty) return setState(() => _state = _Cam.none);
      final want = _front ? CameraLensDirection.front : CameraLensDirection.back;
      final c = CameraController(_cameras.firstWhere((x) => x.lensDirection == want, orElse: () => _cameras.first), ResolutionPreset.veryHigh, enableAudio: r[Permission.microphone]?.isGranted == true);
      final old = _c;
      _c = c;
      await old?.dispose();
      await c.initialize();
      if (!mounted || _c != c) return c.dispose();
      await c.lockCaptureOrientation(DeviceOrientation.portraitUp).catchError((_) {});
      _zoomMax = min(8, await c.getMaxZoomLevel().catchError((_) => 1.0));
      _zoom = 1;
      if (_flash != FlashMode.off) await c.setFlashMode(_flash).catchError((_) {});
      if (mounted) setState(() => _state = _Cam.ready);
    } catch (_) {
      if (mounted) setState(() => _state = _Cam.none);
    }
  }

  Future<void> _lastPhoto() async {
    try {
      if (!(await PhotoManager.getPermissionState(requestOption: const PermissionRequestOption())).hasAccess) return;
      final paths = await PhotoManager.getAssetPathList(onlyAll: true, type: RequestType.common);
      if (paths.isEmpty) return;
      final first = await paths.first.getAssetListPaged(page: 0, size: 1);
      final b = first.isEmpty ? null : await first.first.thumbnailDataWithSize(const ThumbnailSize.square(160));
      if (mounted && b != null) setState(() => _last = b);
    } catch (_) {
      // Galeri düğmesi simgeyle durur.
    }
  }

  Future<void> _flip() async {
    if (_busy || _recording || _state != _Cam.ready) return;
    HapticFeedback.selectionClick();
    _front = !_front;
    setState(() => _state = _Cam.starting);
    await _start();
  }

  Future<void> _nextFlash() async {
    const order = [FlashMode.off, FlashMode.auto, FlashMode.always];
    final next = order[(order.indexOf(_flash) + 1) % 3];
    setState(() => _flash = next);
    await _c?.setFlashMode(next).catchError((_) {});
  }

  /// Zamanlayıcı seçiliyse geri sayar. Vazgeçilirse false döner.
  Future<bool> _countdown() async {
    for (_count = _timer; _count > 0; _count--) {
      setState(() {});
      HapticFeedback.selectionClick();
      await Future<void>.delayed(const Duration(seconds: 1));
      if (!mounted || _count == 0) return false;
    }
    setState(() {});
    return true;
  }

  Future<void> _photo() async {
    if (_count > 0) return setState(() => _count = 0);
    final c = _c;
    if (c == null || _busy || _recording || _state != _Cam.ready) return;
    _busy = true;
    try {
      if (_timer > 0 && !await _countdown()) return;
      HapticFeedback.mediumImpact();
      final f = await c.takePicture();
      if (mounted) await widget.onFile(f, video: false);
    } catch (_) {
      if (mounted) showMessage(context, 'Fotoğraf çekilemedi. Tekrar dene.');
    } finally {
      _busy = false;
    }
  }

  Future<void> _record() async {
    final c = _c;
    if (c == null || _busy || _recording || _state != _Cam.ready) return;
    _busy = true;
    try {
      if (_flash == FlashMode.always) await c.setFlashMode(FlashMode.torch).catchError((_) {});
      await c.startVideoRecording();
      HapticFeedback.heavyImpact();
      if (!mounted) return;
      setState(() => _recording = true);
      _ring.forward(from: 0);
    } catch (_) {
      if (mounted) showMessage(context, 'Video başlatılamadı. Tekrar dene.');
    } finally {
      _busy = false;
      // Kayıt başlarken parmak kalktıysa hemen bitirilir.
      if (_recording && !_holding) _stop();
    }
  }

  Future<void> _stop() async {
    final c = _c;
    if (c == null || !_recording) return;
    final length = _ring.value * _max.inMilliseconds;
    if (length < 600) await Future<void>.delayed(Duration(milliseconds: 650 - length.round()));
    if (!mounted || !_recording) return;
    _ring.stop();
    setState(() => _recording = false);
    try {
      final f = await c.stopVideoRecording();
      if (_flash == FlashMode.always) await c.setFlashMode(_flash).catchError((_) {});
      HapticFeedback.mediumImpact();
      if (mounted) await widget.onFile(f, video: true);
    } catch (_) {
      if (mounted) showMessage(context, 'Video kaydedilemedi. Tekrar dene.');
    }
    _ring.reset();
  }

  Future<void> _setZoom(double v) async {
    final z = v.clamp(1.0, _zoomMax);
    if ((z - _zoom).abs() < .02) return;
    setState(() => _zoom = z);
    await _c?.setZoomLevel(z).catchError((_) {});
  }

  Future<void> _focus(Offset at, Size size) async {
    if (_state != _Cam.ready) return;
    setState(() => _focusAt = at);
    _focusOff?.cancel();
    _focusOff = Timer(const Duration(milliseconds: 900), () => mounted ? setState(() => _focusAt = null) : null);
    final p = Offset((at.dx / size.width).clamp(0, 1), (at.dy / size.height).clamp(0, 1));
    await _c?.setFocusPoint(p).catchError((_) {});
    await _c?.setExposurePoint(p).catchError((_) {});
  }

  Future<void> _gallery() async {
    final list = await showStoryGallery(context);
    if (list != null && list.isNotEmpty && mounted) await widget.onAssets(list);
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: LayoutBuilder(
              builder: (context, box) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => _focus(d.localPosition, box.biggest),
                onDoubleTap: _flip,
                onScaleStart: (_) => _zoomFrom = _zoom,
                onScaleUpdate: (d) {
                  if (d.pointerCount > 1) _setZoom(_zoomFrom * d.scale);
                },
                onScaleEnd: (d) {
                  if (d.pointerCount == 0 && d.velocity.pixelsPerSecond.dy < -700) _gallery();
                },
                child: Stack(fit: StackFit.expand, children: [
                  _preview(),
                  const IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: [0, .16, .7, 1], colors: [Color(0x8A000000), Colors.transparent, Colors.transparent, Color(0x9E000000)])))),
                  if (_focusAt != null)
                    Positioned(
                      left: _focusAt!.dx - 34,
                      top: _focusAt!.dy - 34,
                      child: TweenAnimationBuilder(tween: Tween(begin: 1.35, end: 1.0), duration: const Duration(milliseconds: 180), builder: (_, v, child) => Transform.scale(scale: v, child: child), child: Container(width: 68, height: 68, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Palet.cream, width: 2)))),
                    ),
                  if (_count > 0) Center(child: Text('$_count', style: display(140, color: Colors.white))),
                  _top(),
                  if (!_recording) _tools(),
                  Align(alignment: Alignment.bottomCenter, child: _shutterRow()),
                ]),
              ),
            ),
          ),
        ),
        SizedBox(height: 58, child: _recording ? null : _modes()),
      ]);

  Widget _preview() {
    final c = _c;
    if (_state == _Cam.ready && c != null && c.value.isInitialized) {
      final s = c.value.previewSize ?? const Size(1920, 1080);
      return FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: SizedBox(width: min(s.width, s.height), height: max(s.width, s.height), child: CameraPreview(c)));
    }
    return ColoredBox(
      color: Palet.nightCard,
      child: _state == _Cam.starting
          ? const Center(child: CircularProgressIndicator(color: Palet.cream))
          : Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.photo_camera_outlined, size: 54, color: Palet.cream),
                  const SizedBox(height: 14),
                  Text(_state == _Cam.denied ? 'Kameranı aç' : 'Kamera açılamadı', style: display(30, color: Colors.white)),
                  const SizedBox(height: 6),
                  Text(_state == _Cam.denied ? 'Fotoğraf ve video çekmek için kamera ve mikrofona izin ver.' : 'Galerinden seçebilir ya da yazı hikâyesi hazırlayabilirsin.', textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, color: Palet.nightMuted)),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: () async {
                      if (_state == _Cam.denied && await Permission.camera.isPermanentlyDenied) {
                        await openAppSettings();
                      } else {
                        setState(() => _state = _Cam.starting);
                        await _start();
                      }
                    },
                    child: Text(_state == _Cam.denied ? 'İzin ver' : 'Yeniden dene'),
                  ),
                ]),
              ),
            ),
    );
  }

  Widget _round(IconData icon, String tip, VoidCallback tap, {String label = ''}) => IconButton(
        tooltip: tip,
        onPressed: tap,
        icon: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: Color(0x59000000), shape: BoxShape.circle),
          child: label.isEmpty ? Icon(icon, color: Colors.white, size: 25) : Text(label, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
        ),
      );

  Widget _top() => Positioned(
        left: 6,
        right: 6,
        top: 6,
        child: _recording
            ? Center(
                child: AnimatedBuilder(
                  animation: _ring,
                  builder: (_, __) => Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(color: Palet.red, borderRadius: BorderRadius.circular(20)),
                    child: Text('0:${(_ring.value * _max.inSeconds).floor().toString().padLeft(2, '0')}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16)),
                  ),
                ),
              )
            : Row(children: [
                _round(Icons.close_rounded, 'Kapat', widget.onClose),
                const Spacer(),
                if (_state == _Cam.ready) _round(switch (_flash) { FlashMode.off => Icons.flash_off_rounded, FlashMode.auto => Icons.flash_auto_rounded, _ => Icons.flash_on_rounded }, switch (_flash) { FlashMode.off => 'Flaş kapalı', FlashMode.auto => 'Flaş otomatik', _ => 'Flaş açık' }, _nextFlash),
              ]),
      );

  Widget _tools() => Align(
        alignment: const Alignment(-1, -.25),
        child: Padding(
          padding: const EdgeInsets.only(left: 6),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _round(Icons.title_rounded, 'Yazı hikâyesi', widget.onText, label: 'Aa'),
            if (_state == _Cam.ready) _round(Icons.timer_outlined, 'Zamanlayıcı', () => setState(() => _timer = _timer == 0 ? 3 : _timer == 3 ? 10 : 0), label: _timer == 0 ? '' : '$_timer'),
            if (_zoomMax > 1.5) _round(Icons.zoom_in_rounded, 'Yakınlaştır', () => _setZoom(_zoom < 1.9 ? 2 : 1), label: '${_zoom.toStringAsFixed(_zoom == _zoom.roundToDouble() ? 0 : 1)}x'),
          ]),
        ),
      );

  Widget _shutterRow() => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
        child: SizedBox(height: 92, child: Row(children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: _recording
                  ? null
                  : Semantics(
                      button: true,
                      label: 'Galeri',
                      child: GestureDetector(
                        onTap: _gallery,
                        child: Container(
                          width: 50,
                          height: 50,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(color: Palet.navy, borderRadius: BorderRadius.circular(13), border: Border.all(color: Colors.white, width: 2)),
                          child: _last == null ? const Icon(Icons.photo_library_outlined, color: Colors.white) : Image.memory(_last!, fit: BoxFit.cover),
                        ),
                      ),
                    ),
            ),
          ),
          if (_state == _Cam.ready || _state == _Cam.starting) Semantics(
            button: true,
            label: _recording ? 'Kaydı bitir' : 'Fotoğraf çek, video için basılı tut',
            child: Listener(
              onPointerUp: (_) {
                _holding = false;
                if (_recording) _stop();
              },
              onPointerCancel: (_) {
                _holding = false;
                if (_recording) _stop();
              },
              child: GestureDetector(
                onTap: _photo,
                onLongPressStart: (_) {
                  _holding = true;
                  _zoomFrom = _zoom;
                  _record();
                },
                // Basılıyken yukarı kaydırınca yakınlaşır.
                onLongPressMoveUpdate: (d) => _setZoom(_zoomFrom + max(0, -d.localOffsetFromOrigin.dy) / 90),
                child: SizedBox(
                  width: 92,
                  height: 92,
                  child: AnimatedBuilder(
                    animation: _ring,
                    builder: (_, __) => Stack(alignment: Alignment.center, children: [
                      AnimatedContainer(duration: const Duration(milliseconds: 160), width: _recording ? 90 : 78, height: _recording ? 90 : 78, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: _recording ? Colors.white30 : Colors.white, width: 5))),
                      AnimatedContainer(duration: const Duration(milliseconds: 160), width: _recording ? 38 : 62, height: _recording ? 38 : 62, decoration: BoxDecoration(color: _recording ? Palet.red : Colors.white, borderRadius: BorderRadius.circular(_recording ? 10 : 31))),
                      if (_recording) SizedBox(width: 85, height: 85, child: CircularProgressIndicator(value: _ring.value, strokeWidth: 5, color: Palet.red)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
          Expanded(child: Align(alignment: Alignment.centerRight, child: _recording || _state != _Cam.ready ? null : _round(Icons.cameraswitch_outlined, 'Kamerayı çevir', _flip))),
        ])),
      );

  Widget _modes() => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (final (i, label) in const ['Gönderi', 'Video', 'Hikâye'].indexed)
          Semantics(
            selected: i == 2,
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: i == 2 ? null : () => widget.onMode(i),
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14), child: Text(label, style: TextStyle(fontSize: 17, fontWeight: i == 2 ? FontWeight.w700 : FontWeight.w500, color: i == 2 ? Palet.cream : Palet.nightMuted))),
            ),
          ),
      ]);
}
