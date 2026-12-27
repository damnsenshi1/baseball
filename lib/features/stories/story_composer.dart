import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';

import '../../core/design/bb.dart';
import '../../core/location/location_picker.dart';
import '../../core/media/local_video_controller.dart';
import '../../core/media/post_media_view.dart' show looksLikeVideoUrl;
import '../../core/media/video_prepare.dart';
import '../../core/media/xfile_upload.dart';
import '../../core/music/music_picker.dart';
import '../../core/music/music_service.dart';
import '../../core/social/people_picker.dart';
import '../live_scores/match_card.dart' show matchFromJson, pickMatch;
import '../live_scores/match_data.dart' show clockLabel;
import '../moderation/sanction_guard.dart';
import 'stories_providers.dart';
import 'story_overlay.dart';

class _Page {
  _Page({this.file, this.bytes, this.video = false});
  final XFile? file;
  final Uint8List? bytes;
  final bool video;
  int background = 0;
  final overlays = <StoryOverlay>[];
  MusicTrack? music;
  double scale = 1, x = 0, y = 0;
}

/// Hikâye hazırlama: fotoğraf, video ya da yazı; üstüne öğe ekle, paylaş.
class StoryComposerScreen extends ConsumerStatefulWidget {
  const StoryComposerScreen({super.key});
  @override
  ConsumerState<StoryComposerScreen> createState() => _StoryComposerState();
}

class _StoryComposerState extends ConsumerState<StoryComposerScreen> {
  final _pages = <_Page>[];
  int _i = 0, _done = 0;
  bool _busy = false, _finished = false;
  StoryOverlay? _dragging;
  bool _overTrash = false;

  _Page get _page => _pages[_i];

  Future<void> _add(List<XFile> files) async {
    final add = <_Page>[];
    for (final f in files) {
      final video = (f.mimeType ?? '').startsWith('video') || looksLikeVideoUrl(f.name);
      add.add(_Page(file: f, bytes: video ? null : await f.readAsBytes(), video: video));
    }
    if (add.isEmpty || !mounted) return;
    setState(() {
      _pages.addAll(add);
      _i = _pages.length - add.length;
    });
  }

  Future<void> _gallery() async => _add(await ImagePicker().pickMultipleMedia(imageQuality: 88, maxWidth: 1440, maxHeight: 2560, limit: 10));

  Future<void> _camera() async {
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Fotoğraf çek'), onTap: () => Navigator.pop(s, 'photo')),
          ListTile(leading: const Icon(Icons.videocam_outlined), title: const Text('Video çek'), subtitle: const Text('En fazla 60 saniye'), onTap: () => Navigator.pop(s, 'video')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (v == null) return;
    final f = v == 'photo' ? await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 88, maxWidth: 1440) : await ImagePicker().pickVideo(source: ImageSource.camera, maxDuration: const Duration(seconds: 60));
    if (f != null) await _add([f]);
  }

  Future<void> _textPage() async {
    setState(() {
      _pages.add(_Page());
      _i = _pages.length - 1;
    });
    await _text();
    if (mounted && _pages.isNotEmpty && _page.bytes == null && !_page.video && _page.overlays.isEmpty) _removePage(_i);
  }

  void _removePage(int i) => setState(() {
        _pages.removeAt(i);
        _i = _pages.isEmpty ? 0 : _i.clamp(0, _pages.length - 1);
      });

  Future<void> _text([StoryOverlay? edit]) async {
    final r = await Navigator.of(context).push<StoryOverlay>(PageRouteBuilder(opaque: false, pageBuilder: (_, a, __) => FadeTransition(opacity: a, child: _TextEditor(overlay: edit))));
    if (r == null || !mounted) return;
    setState(() {
      if (edit != null) {
        edit
          ..text = r.text
          ..color = r.color
          ..filled = r.filled;
        if (r.text.isEmpty) _page.overlays.remove(edit);
      } else if (r.text.isNotEmpty) {
        _page.overlays.add(r);
      }
    });
  }

  void _put(StoryOverlay o) => setState(() {
        if (const {'location', 'music', 'match'}.contains(o.kind)) _page.overlays.removeWhere((x) => x.kind == o.kind);
        _page.overlays.add(o..y = (.35 + (_page.overlays.length % 4) * .12));
      });

  Future<void> _person() async {
    final p = await showPeoplePicker(context, ref, title: 'Kimden bahsedeceksin?');
    final u = '${p?['username'] ?? ''}';
    if (u.isNotEmpty && mounted) _put(StoryOverlay(kind: 'mention', text: '@$u'));
  }

  Future<void> _workout() async {
    final r = await showModalBottomSheet<({String value, String label})>(context: context, isScrollControlled: true, builder: (_) => const _WorkoutSheet());
    if (r != null && mounted) _put(StoryOverlay(kind: 'workout', text: '${r.value} ${r.label}'.trim(), data: {'value': r.value, 'label': r.label}));
  }

  Future<void> _musicPick() async {
    final m = await showMusicPicker(context);
    if (m == null || !mounted) return;
    _page.music = m;
    _put(StoryOverlay(kind: 'music', text: m.artist.isEmpty ? m.title : '${m.title}, ${m.artist}'));
  }

  Future<void> _more() async {
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.location_on_outlined), title: const Text('Konum'), onTap: () => Navigator.pop(s, 'place')),
          ListTile(leading: const Icon(Icons.scoreboard_outlined), title: const Text('Maç skoru'), onTap: () => Navigator.pop(s, 'match')),
          ListTile(leading: const Icon(Icons.add_photo_alternate_outlined), title: const Text('Başka fotoğraf ya da video'), onTap: () => Navigator.pop(s, 'media')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (!mounted || v == null) return;
    if (v == 'media') return _gallery();
    if (v == 'place') {
      final p = await showLocationPicker(context);
      if (p != null && mounted) _put(StoryOverlay(kind: 'location', text: p.label));
      return;
    }
    final m = await pickMatch(context);
    if (m == null || !mounted) return;
    final e = matchFromJson(m);
    _put(StoryOverlay(kind: 'match', text: '${e.home} – ${e.away}', data: {'sport': m['sport'], 'league': e.league, 'id': e.id, 'home': e.home, 'away': e.away, 'score': e.live || e.completed ? '${e.homeScore} – ${e.awayScore}' : clockLabel(e.date)}));
  }

  Future<void> _share({required bool close}) async {
    if (_busy || _pages.isEmpty) return;
    setState(() {
      _busy = true;
      _done = 0;
    });
    final repo = ref.read(storiesRepositoryProvider);
    final uid = Supabase.instance.client.auth.currentUser?.id ?? '';
    final total = _pages.length;
    try {
      while (_pages.isNotEmpty) {
        final p = _pages.first;
        final ext = p.file != null && p.file!.name.contains('.') ? p.file!.name.split('.').last : (p.video ? 'mp4' : 'jpg');
        final url = p.video ? await uploadXFileToStorage(file: (await prepareVideo(p.file!)).file, bucket: 'post-media', folder: '$uid/stories', extension: 'mp4', maxBytes: maxVideoBytes).timeout(const Duration(minutes: 5)) : '';
        String first(String k) => p.overlays.where((o) => o.kind == k).firstOrNull?.text ?? '';
        await repo.create(
          text: [for (final o in p.overlays) if (o.kind == 'text' || o.kind == 'mention') o.text].join('\n').ifBlank(p.overlays.isEmpty ? '' : p.overlays.first.text),
          imageUrl: url,
          imageBytes: p.bytes,
          imageExtension: ext,
          closeFriendsOnly: close,
          mediaType: p.video ? 'video' : (p.bytes == null ? 'text' : 'image'),
          locationLabel: first('location'),
          matchTag: first('match'),
          musicLabel: p.music?.title ?? '',
          audioUrl: p.music?.audioUrl ?? '',
          audioTitle: p.music?.title ?? '',
          editorOverlays: [if (p.file == null) {'kind': 'background', 'color': p.background}, for (final o in p.overlays) o.toJson()],
          mediaScale: p.scale,
          mediaX: p.x,
          mediaY: p.y,
        );
        // Paylaşılan sayfa listeden düşer; yarıda kalırsa tekrar gönderilmez.
        if (_pages.length > 1 && mounted) {
          setState(() {
            _pages.removeAt(0);
            _i = 0;
            _done++;
          });
        } else {
          break;
        }
      }
      ref.invalidate(storiesProvider);
      if (!mounted) return;
      setState(() => _finished = true);
      final m = ScaffoldMessenger.of(context);
      context.canPop() ? context.pop() : context.go('/home');
      m.showSnackBar(SnackBar(content: Text(total == 1 ? 'Hikâyen paylaşıldı.' : '$total hikâye paylaşıldı.')));
    } catch (e) {
      ref.invalidate(storiesProvider);
      if (mounted) showMessage(context, e is VideoTooLarge ? '$e' : e is SanctionWriteException ? e.message : 'Paylaşılamadı. Bağlantını kontrol edip tekrar dene.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exit() async {
    if (_busy) return;
    if (_pages.isNotEmpty) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('Hikâyeden çıkılsın mı?'),
          content: const Text('Hazırladıkların silinir.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Düzenlemeye dön')),
            TextButton(style: TextButton.styleFrom(foregroundColor: Theme.of(d).colorScheme.error), onPressed: () => Navigator.pop(d, true), child: const Text('Sil ve çık')),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    setState(() => _finished = true);
    context.canPop() ? context.pop() : context.go('/home');
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _finished || (_pages.isEmpty && !_busy),
        onPopInvokedWithResult: (did, _) {
          if (!did) _exit();
        },
        child: Theme(
          data: appTheme(Brightness.dark),
          child: Scaffold(
            backgroundColor: Palet.nightDeep,
            resizeToAvoidBottomInset: false,
            body: SafeArea(child: _pages.isEmpty ? _startView() : _editor()),
          ),
        ),
      );

  Widget _startView() {
    Widget choice(IconData icon, String title, String text, VoidCallback tap) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Material(
            color: Palet.nightCard,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: tap,
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Row(children: [
                  Icon(icon, size: 34, color: Palet.cream),
                  const SizedBox(width: 18),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: display(24, color: Palet.nightText)), Text(text, style: const TextStyle(fontSize: 15, color: Palet.nightMuted))])),
                ]),
              ),
            ),
          ),
        );
    return Column(children: [
      Row(children: [
        IconButton(tooltip: 'Kapat', onPressed: _exit, icon: const Icon(Icons.close_rounded, size: 28)),
        Text('Hikâye ekle', style: display(28, color: Palet.nightText)),
      ]),
      Expanded(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(children: [
              choice(Icons.photo_library_outlined, 'Galeri', 'Fotoğraf ve video, en fazla 10', _gallery),
              choice(Icons.photo_camera_outlined, 'Kamera', 'Şimdi çek', _camera),
              choice(Icons.title_rounded, 'Yazı', 'Renkli zemin üzerine yaz', _textPage),
              const SizedBox(height: 8),
              const Text('Hikâyen 24 saat sonra kaybolur, arşivinde kalır.', textAlign: TextAlign.center, style: TextStyle(color: Palet.nightMuted, fontSize: 15)),
            ]),
          ),
        ),
      ),
    ]);
  }

  Widget _editor() {
    final p = _page;
    return Column(children: [
      Expanded(
        child: Center(
          child: AspectRatio(
            aspectRatio: 9 / 16,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: LayoutBuilder(builder: (context, box) {
                final size = box.biggest;
                return Stack(fit: StackFit.expand, children: [
                  KeyedSubtree(key: ObjectKey(p), child: _media(p, size)),
                  for (final o in p.overlays)
                    PlacedOverlay(
                      overlay: o,
                      child: _Draggable(
                        key: ObjectKey(o),
                        overlay: o,
                        canvas: size,
                        onChanged: () => setState(() {
                          _dragging = o;
                          _overTrash = o.y > .86 && (o.x - .5).abs() < .2;
                        }),
                        onEnd: () => setState(() {
                          if (_overTrash) {
                            p.overlays.remove(o);
                            if (o.kind == 'music') p.music = null;
                          }
                          _dragging = null;
                          _overTrash = false;
                        }),
                        onTap: o.kind == 'text' ? () => _text(o) : null,
                      ),
                    ),
                  Positioned(
                    left: 6,
                    top: 6,
                    child: IconButton(tooltip: 'Kapat', onPressed: _exit, icon: CircleAvatar(radius: 21, backgroundColor: Colors.black.withValues(alpha: .55), child: const Icon(Icons.close_rounded, color: Colors.white))),
                  ),
                  if (p.file == null)
                    Positioned(
                      right: 6,
                      top: 6,
                      child: IconButton(
                        tooltip: 'Zemin rengi',
                        onPressed: () => setState(() => p.background = (p.background + 1) % storyBackgrounds.length),
                        icon: CircleAvatar(radius: 21, backgroundColor: Colors.white, child: CircleAvatar(radius: 17, backgroundColor: storyBackgrounds[(p.background + 1) % storyBackgrounds.length])),
                      ),
                    ),
                  if (_dragging != null)
                    Align(
                      alignment: const Alignment(0, .93),
                      child: IgnorePointer(child: CircleAvatar(radius: _overTrash ? 30 : 24, backgroundColor: _overTrash ? Palet.red : Colors.black54, child: const Icon(Icons.delete_outline_rounded, color: Colors.white))),
                    ),
                  if (_busy)
                    ColoredBox(
                      color: Colors.black54,
                      child: Center(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          const CircularProgressIndicator(color: Colors.white),
                          const SizedBox(height: 14),
                          Text(_pages.length + _done > 1 ? '${_done + 1} / ${_pages.length + _done} yükleniyor' : 'Yükleniyor', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 16)),
                        ]),
                      ),
                    ),
                ]);
              }),
            ),
          ),
        ),
      ),
      if (_pages.length > 1)
        SizedBox(
          height: 58,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            itemCount: _pages.length,
            itemBuilder: (_, i) {
              final x = _pages[i];
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: GestureDetector(
                  onTap: () => setState(() => _i = i),
                  onLongPress: () => _removePage(i),
                  child: Container(
                    width: 38,
                    decoration: BoxDecoration(
                      color: storyBackgrounds[x.background],
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: i == _i ? Palet.cream : Colors.white30, width: i == _i ? 2.5 : 1),
                      image: x.bytes == null ? null : DecorationImage(image: ResizeImage(MemoryImage(x.bytes!), width: 120), fit: BoxFit.cover),
                    ),
                    child: x.video ? const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 20) : null,
                  ),
                ),
              );
            },
          ),
        ),
      Row(children: [
        for (final (icon, label, tap) in [
          (Icons.title_rounded, 'Yazı', () => _text()),
          (Icons.alternate_email_rounded, 'Kişi', _person),
          (Icons.monitor_heart_outlined, 'Antrenman', _workout),
          (Icons.music_note_outlined, 'Müzik', _musicPick),
          (Icons.add_circle_outline_rounded, 'Daha çok', _more),
        ])
          Expanded(
            child: InkWell(
              onTap: _busy ? null : tap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
                child: Column(children: [Icon(icon, color: Palet.nightText, size: 25), const SizedBox(height: 3), FittedBox(child: Text(label, style: const TextStyle(color: Palet.nightText, fontSize: 14, fontWeight: FontWeight.w600)))]),
              ),
            ),
          ),
      ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
        child: Row(children: [
          Expanded(child: OutlinedButton(style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)), onPressed: _busy ? null : () => _share(close: true), child: const FittedBox(child: Text('Yakın arkadaşlar')))),
          const SizedBox(width: 10),
          Expanded(child: FilledButton(style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)), onPressed: _busy ? null : () => _share(close: false), child: const FittedBox(child: Text('Hikâyene ekle')))),
        ]),
      ),
    ]);
  }

  Widget _media(_Page p, Size size) {
    if (p.file == null) return GestureDetector(onTap: _text, child: ColoredBox(color: storyBackgrounds[p.background]));
    return ColoredBox(
      color: Colors.black,
      child: _PinchArea(
        page: p,
        size: size,
        onChanged: () => setState(() {}),
        child: Transform.translate(
          offset: Offset(p.x * size.width, p.y * size.height),
          child: Transform.scale(scale: p.scale, child: p.video ? _LocalVideo(file: p.file!) : Image.memory(p.bytes!, fit: BoxFit.cover, gaplessPlayback: true)),
        ),
      ),
    );
  }
}

extension on String {
  String ifBlank(String other) => trim().isEmpty ? other : this;
}

class _PinchArea extends StatefulWidget {
  const _PinchArea({required this.page, required this.size, required this.onChanged, required this.child});
  final _Page page;
  final Size size;
  final VoidCallback onChanged;
  final Widget child;
  @override
  State<_PinchArea> createState() => _PinchAreaState();
}

class _PinchAreaState extends State<_PinchArea> {
  double _base = 1;
  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onScaleStart: (_) => _base = widget.page.scale,
        onScaleUpdate: (d) {
          final p = widget.page;
          p.scale = (_base * d.scale).clamp(.5, 4.0);
          p.x = (p.x + d.focalPointDelta.dx / widget.size.width).clamp(-1, 1);
          p.y = (p.y + d.focalPointDelta.dy / widget.size.height).clamp(-1, 1);
          widget.onChanged();
        },
        child: widget.child,
      );
}

class _Draggable extends StatefulWidget {
  const _Draggable({super.key, required this.overlay, required this.canvas, required this.onChanged, required this.onEnd, this.onTap});
  final StoryOverlay overlay;
  final Size canvas;
  final VoidCallback onChanged, onEnd;
  final VoidCallback? onTap;
  @override
  State<_Draggable> createState() => _DraggableState();
}

class _DraggableState extends State<_Draggable> {
  double _scale = 1, _turn = 0;
  @override
  Widget build(BuildContext context) {
    final o = widget.overlay;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onScaleStart: (_) {
        _scale = o.scale;
        _turn = o.rotation;
      },
      onScaleUpdate: (d) {
        o
          ..x = (o.x + d.focalPointDelta.dx / widget.canvas.width).clamp(-.1, 1.1)
          ..y = (o.y + d.focalPointDelta.dy / widget.canvas.height).clamp(-.05, 1.05);
        if (d.pointerCount > 1) {
          o
            ..scale = (_scale * d.scale).clamp(.4, 4.0)
            ..rotation = _turn + d.rotation;
        }
        widget.onChanged();
      },
      onScaleEnd: (_) => widget.onEnd(),
      child: StoryOverlayView(overlay: o),
    );
  }
}

class _LocalVideo extends StatefulWidget {
  const _LocalVideo({required this.file});
  final XFile file;
  @override
  State<_LocalVideo> createState() => _LocalVideoState();
}

class _LocalVideoState extends State<_LocalVideo> {
  VideoPlayerController? _c;
  bool _failed = false;
  @override
  void initState() {
    super.initState();
    _go();
  }

  Future<void> _go() async {
    final c = localVideoController(widget.file.path);
    try {
      await c.initialize();
      await c.setLooping(true);
      if (!mounted) return c.dispose();
      setState(() => _c = c);
      await c.play();
    } catch (_) {
      c.dispose();
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (c == null) return Center(child: _failed ? const Text('Bu video önizlenemiyor.', style: TextStyle(color: Colors.white)) : const CircularProgressIndicator(color: Colors.white70));
    return FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: SizedBox(width: c.value.size.width, height: c.value.size.height, child: VideoPlayer(c)));
  }
}

class _TextEditor extends StatefulWidget {
  const _TextEditor({this.overlay});
  final StoryOverlay? overlay;
  @override
  State<_TextEditor> createState() => _TextEditorState();
}

class _TextEditorState extends State<_TextEditor> {
  late final _c = TextEditingController(text: widget.overlay?.text ?? '');
  late int _color = widget.overlay?.color ?? 0xFFFDECCD;
  late bool _filled = widget.overlay?.filled ?? true;
  static const _colors = [0xFFFDECCD, 0xFFFFFFFF, 0xFF00264C, 0xFFB3261E, 0xFFF2B705, 0xFF1F7A3D, 0xFF04121F];

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _ok() => Navigator.pop(context, StoryOverlay(kind: 'text', text: _c.text.trim(), color: _color, filled: _filled));

  @override
  Widget build(BuildContext context) {
    final color = Color(_color);
    final text = _filled ? (color.computeLuminance() > .5 ? Palet.navy : Palet.cream) : color;
    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: .72),
      body: SafeArea(
        child: Column(children: [
          Row(children: [
            TextButton(style: TextButton.styleFrom(foregroundColor: Colors.white), onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
            const Spacer(),
            IconButton(
              tooltip: _filled ? 'Zemini kaldır' : 'Zemin ekle',
              onPressed: () => setState(() => _filled = !_filled),
              icon: Icon(_filled ? Icons.font_download_rounded : Icons.font_download_outlined, color: Colors.white, size: 28),
            ),
            const Spacer(),
            TextButton(style: TextButton.styleFrom(foregroundColor: Colors.white), onPressed: _ok, child: const Text('Tamam')),
          ]),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  decoration: BoxDecoration(color: _filled ? color : null, borderRadius: BorderRadius.circular(10)),
                  child: IntrinsicWidth(
                    child: TextField(
                      controller: _c,
                      autofocus: true,
                      maxLines: null,
                      maxLength: 200,
                      textAlign: TextAlign.center,
                      cursorColor: text,
                      style: display(32, color: text, height: 1.2),
                      decoration: InputDecoration(hintText: 'Yaz', hintStyle: display(32, color: text.withValues(alpha: .6), height: 1.2), counterText: '', filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, contentPadding: const EdgeInsets.symmetric(vertical: 8)),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (final x in _colors)
                GestureDetector(
                  onTap: () => setState(() => _color = x),
                  child: Padding(padding: const EdgeInsets.all(6), child: CircleAvatar(radius: 17, backgroundColor: x == _color ? Colors.white : Colors.white38, child: CircleAvatar(radius: x == _color ? 13 : 15, backgroundColor: Color(x)))),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Antrenman kartı: kullanıcı kendi değerini yazar.
class _WorkoutSheet extends StatefulWidget {
  const _WorkoutSheet();
  @override
  State<_WorkoutSheet> createState() => _WorkoutSheetState();
}

class _WorkoutSheetState extends State<_WorkoutSheet> {
  final _value = TextEditingController(), _label = TextEditingController();
  static const _kinds = ['Koşu', 'Maç', 'Ağırlık', 'Basketbol', 'Bisiklet', 'Yüzme'];
  @override
  void dispose() {
    _value.dispose();
    _label.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text('Antrenman kartı', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 14),
            TextField(controller: _value, autofocus: true, maxLength: 16, decoration: const InputDecoration(labelText: 'Değer', hintText: '8,4 km', counterText: '')),
            const SizedBox(height: 12),
            TextField(controller: _label, maxLength: 40, decoration: const InputDecoration(labelText: 'Açıklama', hintText: 'Akşam koşusu, 42 dakika', counterText: '')),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [for (final k in _kinds) ActionChip(label: Text(k), onPressed: () => _label.text = k)]),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () {
                final v = _value.text.trim();
                if (v.isNotEmpty) Navigator.pop(context, (value: v, label: _label.text.trim()));
              },
              child: const Text('Ekle'),
            ),
          ]),
        ),
      );
}
