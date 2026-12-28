import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:photo_manager/photo_manager.dart' show AssetEntity;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';

import '../../core/design/bb.dart';
import '../../core/location/location_picker.dart';
import '../../core/media/local_video_controller.dart';
import '../../core/media/upload_queue.dart';
import '../../core/media/video_prepare.dart';
import '../../core/media/xfile_upload.dart';
import '../../core/music/music_picker.dart';
import '../../core/music/music_service.dart';
import '../../core/music/song_player.dart';
import '../../core/social/people_picker.dart';
import '../../core/system_bars.dart';
import '../../providers/user_provider.dart';
import '../feed/create_post_screen.dart' show CreateModeBar;
import '../live_scores/match_card.dart' show matchFromJson, pickMatch;
import '../live_scores/match_data.dart' show clockLabel;
import 'stories_providers.dart';
import 'story_camera.dart';
import 'story_gallery.dart';
import 'story_overlay.dart';

class _Page {
  _Page({this.file, this.bytes, this.video = false});
  final XFile? file;
  final Uint8List? bytes;
  final bool video;
  int background = 0, filter = 0;
  final strokes = <Map<String, dynamic>>[];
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

class _StoryComposerState extends ConsumerState<StoryComposerScreen> with WidgetsBindingObserver {
  final _song = SongPlayer();
  String _heard = '';
  bool _picking = false, _mute = false;
  final _pages = <_Page>[];
  int _i = 0;
  bool _finished = false;
  StoryOverlay? _dragging;
  bool _overTrash = false, _drawing = false, _filters = false;
  int _pen = 0xFFFDECCD;
  double _penWidth = .015;

  _Page get _page => _pages[_i];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _song.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused) _song.pause();
    if (s == AppLifecycleState.resumed && _heard.isNotEmpty) _song.resume();
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _tune();
  }

  /// Açık sayfanın şarkısı düzenlerken çalar.
  Future<void> _tune() async {
    final m = _finished || _picking || _mute || _pages.isEmpty ? null : _page.music;
    final key = m == null ? '' : '${m.audioUrl}@${m.start}';
    if (key == _heard) return;
    _heard = key;
    if (m == null) return _song.stop();
    if (!await _song.play(m.audioUrl, start: m.start, overVideo: _page.video) && mounted && _heard == key) showMessage(context, 'Şarkı şu an çalınamadı. İnternetini kontrol et.');
  }

  /// Çıkartmaya dokununca yeniden seçilir; yeri, boyu ve açısı korunur.
  Future<void> _redo(StoryOverlay o) async {
    if (o.kind == 'text') return _text(o);
    if (o.kind == 'music') return _musicPick();
    final page = _page, before = page.overlays.toList();
    await _add(switch (o.kind) { 'mention' => 'person', 'location' => 'place', 'hashtag' => 'tag', _ => o.kind });
    if (!mounted) return;
    final fresh = page.overlays.where((x) => !before.contains(x)).firstOrNull;
    if (fresh == null) return;
    setState(() {
      fresh
        ..x = o.x
        ..y = o.y
        ..scale = o.scale
        ..rotation = o.rotation;
      page.overlays.remove(o);
    });
  }

  Future<void> _addAssets(List<AssetEntity> list) async {
    final add = <_Page>[];
    for (final a in list) {
      final f = await storyFileOf(a);
      if (f != null) add.add(_Page(file: f.file, bytes: f.bytes, video: f.video));
    }
    if (!mounted) return;
    if (add.length < list.length) showMessage(context, 'Bazı dosyalar açılamadı.');
    if (add.isEmpty) return;
    setState(() {
      _pages.addAll(add);
      _i = _pages.length - add.length;
    });
  }

  Future<void> _gallery() async {
    final list = await showStoryGallery(context);
    if (list != null && mounted) await _addAssets(list);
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
        _drawing = _filters = false;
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
        final list = _page.overlays;
        if (const {'location', 'music', 'match'}.contains(o.kind)) list.removeWhere((x) => x.kind == o.kind);
        // Yeni öğe, duranların üstüne binmesin: ilk boş yere konur.
        o.y = const [.35, .5, .65, .78, .22].firstWhere((y) => list.every((x) => (x.y - y).abs() > .1), orElse: () => .5);
        list.add(o);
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
    final page = _page, old = page.overlays.where((o) => o.kind == 'music').firstOrNull;
    setState(() => _picking = true);
    final m = await showMusicPicker(context, current: page.music);
    if (!mounted) return;
    if (m == null) return setState(() => _picking = false);
    if (m.id == MusicTrack.none.id) {
      return setState(() {
        _picking = false;
        page.music = null;
        page.overlays.remove(old);
      });
    }
    page.music = m;
    _picking = false;
    _put(StoryOverlay(kind: 'music', text: m.label.length > 60 ? '${m.label.substring(0, 58)}…' : m.label));
    if (old != null) {
      setState(() => page.overlays.last
        ..x = old.x
        ..y = old.y
        ..scale = old.scale
        ..rotation = old.rotation);
    }
  }

  Future<void> _stickers() async {
    Widget tile(BuildContext s, IconData icon, String label, String value) => InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Navigator.pop(s, value),
          child: Ink(
            decoration: BoxDecoration(color: Theme.of(s).colorScheme.surfaceContainerLow, borderRadius: BorderRadius.circular(16)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(icon, size: 30, color: Theme.of(s).colorScheme.primary), const SizedBox(height: 8), FittedBox(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)))]),
          ),
        );
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (s) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: GridView.count(crossAxisCount: 3, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 1.15, children: [
            tile(s, Icons.scoreboard_outlined, 'Maç skoru', 'match'),
            tile(s, Icons.alternate_email_rounded, 'Kişi', 'person'),
            tile(s, Icons.location_on_outlined, 'Konum', 'place'),
            tile(s, Icons.music_note_outlined, 'Şarkı', 'music'),
            tile(s, Icons.tag_rounded, 'Etiket', 'tag'),
            tile(s, Icons.fitness_center_rounded, 'Antrenman', 'workout'),
          ]),
        ),
      ),
    );
    if (!mounted || v == null) return;
    await _add(v);
  }

  Future<void> _add(String v) async {
    switch (v) {
      case 'person':
        await _person();
      case 'music':
        await _musicPick();
      case 'workout':
        await _workout();
      case 'tag':
        final t = await askText(context, title: 'Etiket', hint: 'süperlig', yes: 'Ekle', max: 30);
        final tag = (t ?? '').replaceAll(RegExp(r'[^A-Za-z0-9_ğüşöçıİĞÜŞÖÇ]'), '');
        if (tag.isNotEmpty && mounted) _put(StoryOverlay(kind: 'hashtag', text: '#$tag'));
      case 'place':
        final p = await showLocationPicker(context);
        if (p != null && mounted) _put(StoryOverlay(kind: 'location', text: p.label));
      case 'match':
        final m = await pickMatch(context);
        if (m == null || !mounted) return;
        final e = matchFromJson(m);
        _put(StoryOverlay(kind: 'match', text: '${e.home} – ${e.away}', data: {'sport': m['sport'], 'league': e.league, 'id': e.id, 'home': e.home, 'away': e.away, 'score': e.started ? '${e.homeScore} – ${e.awayScore}' : clockLabel(e.date)}));
    }
  }

  /// Ekran hemen kapanır; her sayfa sırayla arka planda paylaşılır.
  void _share({required bool close}) {
    if (_pages.isEmpty || _finished) return;
    final queue = ref.read(uploadQueueProvider.notifier), total = _pages.length;
    for (final (i, p) in _pages.indexed) {
      queue.add(UploadTask(total == 1 ? 'Hikâyen paylaşıldı' : 'Hikâye ${i + 1} / $total paylaşıldı', (ref, task) async {
        final uid = Supabase.instance.client.auth.currentUser?.id ?? '';
        final ext = p.file != null && p.file!.name.contains('.') ? p.file!.name.split('.').last : (p.video ? 'mp4' : 'jpg');
        var url = '';
        if (p.video) {
          task.step('Video hazırlanıyor', 0);
          final v = await prepareVideo(p.file!, onProgress: (x) => task.step('Video hazırlanıyor', x));
          task.showCover(v.cover);
          task.check();
          task.step('Hikâye yükleniyor');
          url = await uploadXFileToStorage(file: v.file, bucket: 'post-media', folder: '$uid/stories', extension: 'mp4', maxBytes: maxVideoBytes).timeout(const Duration(minutes: 8));
          task.uploaded.add(url);
        } else {
          if (p.bytes != null) task.showCover(p.bytes);
          task.step('Hikâye yükleniyor');
        }
        task.check();
        String first(String k) => p.overlays.where((o) => o.kind == k).firstOrNull?.text ?? '';
        await ref.read(storiesRepositoryProvider).create(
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
              audioMeta: p.music?.meta,
              editorOverlays: [
                if (p.file == null) {'kind': 'background', 'color': p.background},
                if (p.filter > 0) {'kind': 'filter', 'color': p.filter},
                if (p.strokes.isNotEmpty) {'kind': 'draw', 'strokes': p.strokes},
                for (final o in p.overlays) o.toJson(),
              ],
              mediaScale: p.scale,
              mediaX: p.x,
              mediaY: p.y,
            );
        ref.invalidate(storiesProvider);
      }));
    }
    setState(() => _finished = true);
    context.canPop() ? context.pop() : context.go('/home');
  }

  Future<void> _exit() async {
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
        canPop: _finished || _pages.isEmpty,
        onPopInvokedWithResult: (did, _) {
          if (!did) _exit();
        },
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: systemBars(Brightness.dark),
          child: Theme(
            data: appTheme(Brightness.dark),
            child: Scaffold(
              backgroundColor: Colors.black,
              resizeToAvoidBottomInset: false,
              body: SafeArea(
                child: _pages.isEmpty
                    ? StoryCamera(
                        onClose: _exit,
                        onText: _textPage,
                        onFile: (f, {required video}) async {
                          final bytes = video ? null : await f.readAsBytes();
                          if (!mounted) return;
                          setState(() {
                            _pages.add(_Page(file: f, bytes: bytes, video: video));
                            _i = _pages.length - 1;
                          });
                        },
                        onAssets: _addAssets,
                        onMode: (i) => context.pushReplacement(CreateModeBar.routes[i]),
                      )
                    : _editor(),
              ),
            ),
          ),
        ),
      );

  Widget _tool(IconData icon, String tip, VoidCallback tap, {bool on = false, String label = ''}) => IconButton(
        tooltip: tip,
        onPressed: tap,
        icon: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: on ? Palet.cream : const Color(0x73000000), shape: BoxShape.circle),
          child: label.isEmpty ? Icon(icon, color: on ? Palet.navy : Colors.white, size: 25) : Text(label, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
        ),
      );

  Widget _editor() {
    final p = _page;
    return Column(children: [
      Expanded(
        child: Center(
          child: AspectRatio(
            aspectRatio: 9 / 16,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: LayoutBuilder(builder: (context, box) {
                final size = box.biggest;
                return Stack(fit: StackFit.expand, children: [
                  KeyedSubtree(key: ObjectKey(p), child: _media(p, size)),
                  if (p.strokes.isNotEmpty) IgnorePointer(child: CustomPaint(painter: StoryDrawing(p.strokes))),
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
                        onTap: () => _redo(o),
                      ),
                    ),
                  if (_drawing) _pad(p, size),
                  if (_dragging == null) ...[
                    Positioned(left: 6, top: 6, child: _tool(_drawing ? Icons.undo_rounded : Icons.close_rounded, _drawing ? 'Son çizgiyi geri al' : 'Kapat', _drawing ? () => setState(() => p.strokes.isEmpty ? null : p.strokes.removeLast()) : _back)),
                    if (_drawing)
                      Positioned(right: 8, top: 8, child: FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(0, 42)), onPressed: () => setState(() => _drawing = false), child: const Text('Tamam')))
                    else
                      Positioned(
                        right: 6,
                        top: 6,
                        child: Column(children: [
                          _tool(Icons.title_rounded, 'Yazı ekle', _text, label: 'Aa'),
                          _tool(Icons.emoji_emotions_outlined, 'Çıkartma ekle', _stickers),
                          _tool(Icons.music_note_rounded, p.music == null ? 'Şarkı ekle' : 'Şarkıyı değiştir', _musicPick, on: p.music != null),
                          if (p.music != null || p.video) _tool(_mute ? Icons.volume_off_rounded : Icons.volume_up_rounded, _mute ? 'Sesi aç' : 'Sesi kapat', () => setState(() => _mute = !_mute)),
                          _tool(Icons.draw_outlined, 'Çiz', () => setState(() => (_drawing = true, _filters = false))),
                          if (p.file == null)
                            IconButton(
                              tooltip: 'Zemin rengi',
                              onPressed: () => setState(() => p.background = (p.background + 1) % storyBackgrounds.length),
                              icon: CircleAvatar(radius: 21, backgroundColor: Colors.white, child: CircleAvatar(radius: 17, backgroundColor: storyBackgrounds[(p.background + 1) % storyBackgrounds.length])),
                            )
                          else
                            _tool(Icons.auto_awesome_rounded, 'Görünüm', () => setState(() => _filters = !_filters), on: _filters || p.filter > 0),
                        ]),
                      ),
                    if (_drawing) Positioned(left: 0, right: 0, bottom: 10, child: _pens()),
                    if (_filters && !_drawing) Positioned(left: 0, right: 0, bottom: 10, child: _filterStrip(p)),
                  ] else
                    Align(
                      alignment: const Alignment(0, .93),
                      child: IgnorePointer(child: CircleAvatar(radius: _overTrash ? 30 : 24, backgroundColor: _overTrash ? Palet.red : Colors.black54, child: const Icon(Icons.delete_outline_rounded, color: Colors.white))),
                    ),
                ]);
              }),
            ),
          ),
        ),
      ),
      SizedBox(
        height: 60,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(12, 9, 12, 0), children: [
          for (final (i, x) in _pages.indexed)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: GestureDetector(
                onTap: () => setState(() => (_i = i, _drawing = false)),
                onLongPress: () => _removePage(i),
                child: Container(
                  width: 38,
                  decoration: BoxDecoration(
                    color: storyBackgrounds[x.background],
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: i == _i ? Palet.cream : Colors.white30, width: i == _i ? 2.5 : 1),
                    image: x.bytes == null ? null : DecorationImage(image: ResizeImage(MemoryImage(x.bytes!), width: 120), fit: BoxFit.cover),
                  ),
                  child: x.video ? const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 20) : null,
                ),
              ),
            ),
          if (_pages.length < 10)
            Semantics(
              button: true,
              label: 'Başka fotoğraf ya da video ekle',
              child: GestureDetector(onTap: _gallery, child: Container(width: 38, decoration: BoxDecoration(borderRadius: BorderRadius.circular(9), border: Border.all(color: Colors.white38)), child: const Icon(Icons.add_rounded, color: Colors.white))),
            ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(children: [
          Expanded(child: _to(Avatar(name: _myName, url: ref.watch(userProfileProvider).avatarUrl, size: 28), 'Hikâyen', () => _share(close: false))),
          const SizedBox(width: 8),
          Expanded(child: _to(const CircleAvatar(radius: 14, backgroundColor: Color(0xFF1F7A3D), child: Icon(Icons.star_rounded, size: 18, color: Colors.white)), 'Yakın arkadaşlar', () => _share(close: true))),
          const SizedBox(width: 8),
          Semantics(
            button: true,
            label: 'Hikâyende paylaş',
            child: Material(color: Palet.cream, shape: const CircleBorder(), clipBehavior: Clip.antiAlias, child: InkWell(onTap: () => _share(close: false), child: const SizedBox.square(dimension: 50, child: Icon(Icons.arrow_forward_rounded, color: Palet.navy, size: 27)))),
          ),
        ]),
      ),
    ]);
  }

  String get _myName {
    final me = ref.read(userProfileProvider);
    return me.displayName.isEmpty ? me.username : me.displayName;
  }

  /// Tek sayfada kapat, kameraya döner.
  Future<void> _back() async {
    final p = _page;
    final touched = p.overlays.isNotEmpty || p.strokes.isNotEmpty;
    if (_pages.length > 1 || touched && !await askConfirm(context, title: 'Bu sayfa silinsin mi?', yes: 'Sil', danger: true)) {
      if (_pages.length > 1) await _exit();
      return;
    }
    if (mounted) _removePage(_i);
  }

  Widget _to(Widget icon, String label, VoidCallback tap) => Material(
        color: const Color(0xFF1C2733),
        borderRadius: BorderRadius.circular(25),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: tap,
          child: SizedBox(
            height: 50,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [icon, const SizedBox(width: 7), Flexible(child: FittedBox(child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w600))))]),
            ),
          ),
        ),
      );

  Widget _pad(_Page p, Size size) {
    void add(Offset o) {
      final list = p.strokes.last['p'] as List<double>;
      final x = double.parse((o.dx / size.width).toStringAsFixed(4)), y = double.parse((o.dy / size.height).toStringAsFixed(4));
      if (list.length > 600 || list.length >= 2 && (list[list.length - 2] - x).abs() + (list.last - y).abs() < .006) return;
      setState(() => list.addAll([x, y]));
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (d) {
        if (p.strokes.length >= 40) return;
        p.strokes.add({'c': _pen, 'w': _penWidth, 'p': <double>[]});
        add(d.localPosition);
      },
      onPanUpdate: (d) => p.strokes.isEmpty ? null : add(d.localPosition),
    );
  }

  Widget _pens() => Column(mainAxisSize: MainAxisSize.min, children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final w in const [.008, .015, .032])
            IconButton(
              tooltip: 'Kalem kalınlığı',
              onPressed: () => setState(() => _penWidth = w),
              icon: Container(width: 40, height: 40, alignment: Alignment.center, decoration: BoxDecoration(shape: BoxShape.circle, color: _penWidth == w ? Colors.white : const Color(0x73000000)), child: CircleAvatar(radius: 3 + w * 300, backgroundColor: _penWidth == w ? Palet.navy : Colors.white)),
            ),
        ]),
        FittedBox(
          child: Row(children: [
            for (final x in _TextEditorState._colors)
              GestureDetector(
                onTap: () => setState(() => _pen = x),
                child: Padding(padding: const EdgeInsets.all(6), child: CircleAvatar(radius: 17, backgroundColor: x == _pen ? Colors.white : Colors.white38, child: CircleAvatar(radius: x == _pen ? 13 : 15, backgroundColor: Color(x)))),
              ),
          ]),
        ),
      ]);

  Widget _filterStrip(_Page p) => SizedBox(
        height: 96,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
          for (final (i, f) in storyFilters.indexed)
            GestureDetector(
              onTap: () => setState(() => p.filter = i),
              child: Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Column(children: [
                  Container(
                    width: 62,
                    height: 62,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: i == p.filter ? Palet.cream : Colors.white54, width: i == p.filter ? 3 : 1)),
                    child: storyFiltered(i, p.bytes == null ? const ColoredBox(color: Color(0xFF2E7D4F), child: Icon(Icons.play_arrow_rounded, color: Colors.white)) : Image.memory(p.bytes!, fit: BoxFit.cover, cacheWidth: 160)),
                  ),
                  const SizedBox(height: 4),
                  Text(f.$1, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600, shadows: [Shadow(blurRadius: 6)])),
                ]),
              ),
            ),
        ]),
      );

  Widget _media(_Page p, Size size) {
    if (p.file == null) return GestureDetector(onTap: _text, child: ColoredBox(color: storyBackgrounds[p.background]));
    return ColoredBox(
      color: Colors.black,
      child: _PinchArea(
        page: p,
        size: size,
        onChanged: () => setState(() {}),
        child: Transform.translate(
          offset: storyShift(p.x, p.y, p.scale, size),
          child: Transform.scale(scale: p.scale, child: storyFiltered(p.filter, p.video ? _LocalVideo(file: p.file!, muted: _mute || p.music != null) : Image.memory(p.bytes!, fit: BoxFit.cover, gaplessPlayback: true))),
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
          final most = (p.scale - 1).abs() / 2;
          p.x = (p.x + d.focalPointDelta.dx / widget.size.width).clamp(-most, most);
          p.y = (p.y + d.focalPointDelta.dy / widget.size.height).clamp(-most, most);
          widget.onChanged();
        },
        onScaleEnd: (_) {
          final p = widget.page;
          if ((p.scale - 1).abs() < .06) {
            p
              ..scale = 1
              ..x = 0
              ..y = 0;
            widget.onChanged();
          }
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
  const _LocalVideo({required this.file, this.muted = false});
  final XFile file;
  final bool muted;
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

  @override
  void didUpdateWidget(_LocalVideo old) {
    super.didUpdateWidget(old);
    if (old.muted != widget.muted) _c?.setVolume(widget.muted ? 0 : 1);
  }

  Future<void> _go() async {
    final c = localVideoController(widget.file.path);
    try {
      await c.initialize();
      await c.setLooping(true);
      if (!mounted) return c.dispose();
      await c.setVolume(widget.muted ? 0 : 1);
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
