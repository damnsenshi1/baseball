import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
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
import '../../core/social/mention_text_field.dart';
import '../../core/social/people_picker.dart';
import '../../core/social/sport_suggestion.dart';
import '../feed/create_post_screen.dart' show CreateModeBar;
import '../feed/data/posts_repository.dart';
import '../feed/providers/feed_providers.dart';
import '../feed/widgets/post_actions.dart' show visibilityLabels;
import '../gamification/gamification_providers.dart';
import '../live_scores/match_data.dart' show fullDate;
import '../shared/models/sport_category.dart';
import '../social/data/social_repository.dart';
import '../v23/v23_social_repository.dart';
import '../../core/media/media_name.dart';

/// Kısa video paylaşma.
class ReelComposerScreen extends ConsumerStatefulWidget {
  const ReelComposerScreen({super.key, this.initialDraft});
  final Map<String, dynamic>? initialDraft;
  @override
  ConsumerState<ReelComposerScreen> createState() => _ReelComposerState();
}

class _ReelComposerState extends ConsumerState<ReelComposerScreen> {
  final _text = TextEditingController();
  final _partners = <Map<String, dynamic>>[];
  XFile? _file;
  VideoPlayerController? _video;
  String _draftUrl = '', _place = '', _visibility = 'public', _busyText = '';
  SportCategory _sport = SportCategory.all;
  MusicTrack? _music;
  DateTime? _when;
  double? _progress;
  bool _comments = true, _hideLikes = false, _busy = false, _done = false;

  @override
  void initState() {
    super.initState();
    final p = Map<String, dynamic>.from(widget.initialDraft?['payload'] as Map? ?? const {});
    String s(String k) => (p[k] ?? '').toString();
    _text.text = s('caption');
    _sport = SportCategoryX.fromDb(s('sport'));
    if (visibilityLabels.containsKey(s('visibility'))) _visibility = s('visibility');
    _comments = p['allow_comments'] != false;
    _hideLikes = p['hide_likes'] == true;
    _place = s('location');
    _draftUrl = s('media_url');
    if (s('music_url').isNotEmpty) _music = MusicTrack.read(s('music_url'), s('music_title'), p['music_meta'], artist: s('music_artist'));
    _partners.addAll([for (final x in p['collaborators'] as List? ?? const []) Map<String, dynamic>.from(x as Map)]);
    _when = DateTime.tryParse('${widget.initialDraft?['scheduled_for'] ?? ''}')?.toLocal();
    if (_when?.isBefore(DateTime.now()) ?? false) _when = null;
    _text.addListener(() => setState(() {}));
    if (_draftUrl.isNotEmpty) _preview(VideoPlayerController.networkUrl(Uri.parse(_draftUrl)));
  }

  @override
  void dispose() {
    _text.dispose();
    _video?.dispose();
    // Paylaşım arka planda sürer; yalnızca yarıda kalan taslak durdurulur.
    if (_busy) cancelVideoPrepare();
    super.dispose();
  }

  bool get _hasVideo => _file != null || _draftUrl.isNotEmpty;

  Future<void> _preview(VideoPlayerController c) async {
    final old = _video;
    setState(() => _video = null);
    await old?.dispose();
    try {
      await c.initialize();
      await c.setLooping(true);
      if (!mounted) return c.dispose();
      setState(() => _video = c);
      await c.play();
    } catch (_) {
      await c.dispose();
      if (mounted) showMessage(context, 'Video önizlenemedi, yine de paylaşabilirsin.');
    }
  }

  Future<void> _pick(ImageSource source) async {
    final f = await ImagePicker().pickVideo(source: source, maxDuration: const Duration(minutes: 3));
    if (f == null || !mounted) return;
    setState(() {
      _file = f;
      _draftUrl = '';
    });
    await _preview(localVideoController(f.path));
  }

  void _step(String text, [double? value]) {
    if (mounted) {
      setState(() {
        _busyText = text;
        _progress = value;
      });
    }
  }

  /// Videoyu hazırlayıp yükler. Ekran kapansa da sürebilsin diye ekrana bağlı değildir.
  static Future<({String url, String cover, double? ratio})> _upload(XFile file, double? ratio, void Function(String, [double?]) step, {UploadTask? task}) async {
    step('Video hazırlanıyor', 0);
    final v = await prepareVideo(file, onProgress: (p) => step('Video hazırlanıyor', p));
    task?.showCover(v.cover);
    task?.check();
    step('Video yükleniyor');
    final uid = Supabase.instance.client.auth.currentUser?.id ?? '';
    final ext = v.file.name.contains('.') ? v.file.name.split('.').last.toLowerCase() : 'mp4';
    final url = await uploadXFileToStorage(file: v.file, bucket: 'post-media', folder: uid, extension: ext, maxBytes: maxVideoBytes).timeout(const Duration(minutes: 8));
    task?.uploaded.add(url);
    task?.check();
    var cover = '';
    if (v.cover != null) {
      final path = '$uid/kapak-${mediaName()}.jpg';
      final bucket = Supabase.instance.client.storage.from('post-media');
      try {
        await bucket.uploadBinary(path, v.cover!, fileOptions: const FileOptions(contentType: 'image/jpeg'));
        cover = bucket.getPublicUrl(path);
        task?.uploaded.add(cover);
      } catch (_) {
        // Kapaksız da paylaşılır.
      }
    }
    return (url: url, cover: cover, ratio: v.ratio ?? ratio);
  }

  /// Ekran hemen kapanır, video arka planda hazırlanıp paylaşılır.
  void _submit() {
    if (!_hasVideo || _busy) return;
    FocusScope.of(context).unfocus();
    final later = _when != null && _when!.isAfter(DateTime.now()) ? _when : null;
    final file = _file, draftUrl = _draftUrl, ratio = _video?.value.aspectRatio, text = _text.text.trim(), sport = _sport, visibility = _visibility, comments = _comments, hideLikes = _hideLikes, place = _place, music = _music;
    final partners = [for (final p in _partners) '${p['id']}'], draft = '${widget.initialDraft?['id'] ?? ''}';
    ref.read(uploadQueueProvider.notifier).add(UploadTask(later == null ? 'Videon paylaşıldı' : 'Videon ${fullDate(later.toUtc())} için zamanlandı', (ref, task) async {
      final m = file == null ? (url: draftUrl, cover: '', ratio: ratio) : await _upload(file, ratio, task.step, task: task);
      task.check();
      task.step('Paylaşılıyor');
      await ref.read(postsRepositoryProvider).createPost(
            content: text,
            sport: sport,
            existingMediaUrl: m.url,
            coverUrl: m.cover,
            mediaRatio: m.ratio,
            mediaType: 'video',
            topic: '',
            visibility: visibility,
            allowComments: comments,
            hideLikes: hideLikes,
            locationLabel: place,
            audioUrl: music?.audioUrl ?? '',
            audioTitle: music?.title ?? '',
            audioArtist: music?.artist ?? '',
            audioMeta: music?.meta,
            scheduledFor: later,
            collaboratorUserIds: partners,
          );
      if (draft.isNotEmpty) ref.read(v23SocialRepositoryProvider).deleteDraft(draft).then((_) => ref.invalidate(draftsProvider), onError: (_) {});
      for (final p in [videoFeedProvider, feedItemsProvider, sportFeedProvider, followingFeedProvider]) {
        ref.invalidate(p);
      }
      ref
        ..invalidate(myPostsProvider)
        ..invalidate(profileStatsProvider);
      ref.read(gamificationProvider.notifier).track('posts');
    }));
    setState(() => _done = true);
    context.canPop() ? context.pop(true) : context.go('/home');
  }

  Future<bool> _saveDraft() async {
    setState(() => _busy = true);
    try {
      final m = _file == null ? (url: _draftUrl, cover: '', ratio: null) : await _upload(_file!, _video?.value.aspectRatio, _step);
      if (!_busy) return false;
      _step('Taslak kaydediliyor');
      await ref.read(v23SocialRepositoryProvider).saveDraft(
            id: '${widget.initialDraft?['id'] ?? ''}',
            kind: 'reel',
            payload: {
              'caption': _text.text.trim(), 'sport': _sport.dbValue, 'visibility': _visibility, 'allow_comments': _comments, 'hide_likes': _hideLikes, 'location': _place,
              'music_title': _music?.title ?? '', 'music_artist': _music?.artist ?? '', 'music_url': _music?.audioUrl ?? '', 'music_meta': _music?.meta, 'media_url': m.url, 'media_state': m.url.isEmpty ? 'none' : 'ready',
              'collaborators': [for (final e in _partners) {'id': e['id'], 'username': e['username']}],
            },
            scheduledFor: _when,
          );
      ref.invalidate(draftsProvider);
      return true;
    } catch (e) {
      if (mounted && e is! VideoCancelled) showMessage(context, e is VideoTooLarge ? '$e' : 'Taslak kaydedilemedi. Bağlantını kontrol et.');
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Kaydetme sürerken çarpı ya da geri tuşu işlemi durdurur.
  void _stop() {
    cancelVideoPrepare();
    setState(() => _busy = false);
  }

  Future<void> _exit([String? to]) async {
    if (_busy) return _stop();
    if (_hasVideo) {
      _video?.pause();
      final v = await showModalBottomSheet<String>(
        context: context,
        builder: (s) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Video paylaşılmadı', textAlign: TextAlign.center, style: Theme.of(s).textTheme.titleLarge),
              const SizedBox(height: 16),
              FilledButton(onPressed: () => Navigator.pop(s, 'save'), child: const Text('Taslaklara kaydet')),
              const SizedBox(height: 8),
              OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: Theme.of(s).colorScheme.error), onPressed: () => Navigator.pop(s, 'drop'), child: const Text('Sil ve çık')),
              TextButton(onPressed: () => Navigator.pop(s), child: const Text('Düzenlemeye devam et')),
            ]),
          ),
        ),
      );
      if (v == null || (v == 'save' && !await _saveDraft())) return;
      if (!mounted) return;
    }
    setState(() => _done = true);
    if (to != null) {
      context.pushReplacement(to);
    } else {
      context.canPop() ? context.pop() : context.go('/home');
    }
  }

  Future<void> _time() async {
    final now = DateTime.now();
    final d = await showDatePicker(context: context, firstDate: now, lastDate: now.add(const Duration(days: 180)), initialDate: _when ?? now);
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_when ?? now.add(const Duration(hours: 1))));
    if (t == null || !mounted) return;
    final v = DateTime(d.year, d.month, d.day, t.hour, t.minute);
    v.isBefore(now) ? showMessage(context, 'İleri bir saat seç.') : setState(() => _when = v);
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final v = _video;
    final suggested = _sport == SportCategory.all ? suggestSportFromText(_text.text) : null;
    Widget row(IconData icon, String title, String value, VoidCallback tap, {VoidCallback? clear}) => ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon),
          title: Text(title),
          subtitle: value.isEmpty ? null : Text(value, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: clear == null ? const Icon(Icons.chevron_right_rounded) : IconButton(tooltip: 'Kaldır', onPressed: clear, icon: const Icon(Icons.close_rounded)),
          onTap: _busy ? null : tap,
        );
    return PopScope(
      canPop: _done || (!_hasVideo && !_busy),
      onPopInvokedWithResult: (did, _) {
        if (!did) _exit();
      },
      child: Scaffold(
        appBar: PageHeader(
          title: 'Kısa video',
          close: true,
          onBack: _exit,
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(92, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                onPressed: _hasVideo && !_busy ? _submit : null,
                child: Text(_when == null ? 'Paylaş' : 'Zamanla'),
              ),
            ),
          ],
        ),
        body: Column(children: [
          if (_busy)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
              child: Column(children: [
                LinearProgressIndicator(value: _progress, minHeight: 4, borderRadius: BorderRadius.circular(2)),
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(child: Text(_progress == null ? _busyText : '$_busyText, %${(_progress! * 100).round()}', style: Theme.of(context).textTheme.labelMedium)),
                  TextButton(onPressed: _stop, child: const Text('İptal et')),
                ]),
              ]),
            )
          else
            CreateModeBar(index: 1, onChanged: (i) => _exit(CreateModeBar.routes[i])),
          Expanded(
            child: !_hasVideo
                ? Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(28),
                      child: Column(children: [
                        Icon(Icons.smart_display_outlined, size: 60, color: c.primary),
                        const SizedBox(height: 14),
                        Text('Sahadan bir an seç', style: Theme.of(context).textTheme.headlineMedium),
                        const SizedBox(height: 6),
                        Text('En fazla 3 dakika. Sen gezerken arka planda yüklenir.', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
                        const SizedBox(height: 22),
                        SizedBox(width: 260, child: FilledButton(onPressed: () => _pick(ImageSource.gallery), child: const Text('Galeriden seç'))),
                        const SizedBox(height: 10),
                        SizedBox(width: 260, child: OutlinedButton(onPressed: () => _pick(ImageSource.camera), child: const Text('Video çek'))),
                      ]),
                    ),
                  )
                : ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 24), children: [
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      GestureDetector(
                        onTap: () => v == null ? null : setState(() => v.value.isPlaying ? v.pause() : v.play()),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            width: 126,
                            height: 214,
                            color: Palet.nightDeep,
                            child: v == null ? const Center(child: CircularProgressIndicator(color: Colors.white70)) : FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: SizedBox(width: v.value.size.width, height: v.value.size.height, child: VideoPlayer(v))),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          MentionTextField(
                            controller: _text,
                            enabled: !_busy,
                            minLines: 5,
                            maxLines: 7,
                            maxLength: 2000,
                            hintText: 'Açıklama yaz',
                            decoration: const InputDecoration(hintText: 'Açıklama yaz', counterText: '', filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, disabledBorder: InputBorder.none, contentPadding: EdgeInsets.zero),
                          ),
                          TextButton(onPressed: _busy ? null : () => _pick(ImageSource.gallery), child: const Text('Videoyu değiştir')),
                        ]),
                      ),
                    ]),
                    if (suggested != null) Align(alignment: Alignment.centerLeft, child: ActionChip(label: Text('Spor: ${suggested.title}'), avatar: const Icon(Icons.add_rounded, size: 18), onPressed: () => setState(() => _sport = suggested))),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<SportCategory>(
                      key: ValueKey(_sport),
                      initialValue: _sport,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Spor'),
                      items: [for (final x in SportCategory.values) DropdownMenuItem(value: x, child: Text(x == SportCategory.all ? 'Seçilmedi' : x.title))],
                      onChanged: _busy ? null : (x) => setState(() => _sport = x ?? SportCategory.all),
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      initialValue: _visibility,
                      decoration: const InputDecoration(labelText: 'Kimler görsün'),
                      items: [for (final e in visibilityLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                      onChanged: _busy ? null : (x) => setState(() => _visibility = x ?? 'public'),
                    ),
                    const SizedBox(height: 8),
                    row(Icons.location_on_outlined, 'Konum', _place, () async {
                      final p = await showLocationPicker(context, initialQuery: _place);
                      if (p != null && mounted) setState(() => _place = p.label);
                    }, clear: _place.isEmpty ? null : () => setState(() => _place = '')),
                    row(Icons.music_note_outlined, 'Şarkı', _music?.label ?? '', () async {
                      _video?.pause();
                      final m = await showMusicPicker(context, current: _music);
                      if (m != null && mounted) setState(() => _music = m.id == MusicTrack.none.id ? null : m);
                    }, clear: _music == null ? null : () => setState(() => _music = null)),
                    row(Icons.group_add_outlined, 'Birlikte paylaş', [for (final p in _partners) '@${p['username']}'].join(', '), () async {
                      final p = await showPeoplePicker(context, ref, title: 'Kiminle paylaşıyorsun?');
                      if (p != null && mounted && !_partners.any((x) => x['id'] == p['id'])) setState(() => _partners.add(p));
                    }, clear: _partners.isEmpty ? null : () => setState(_partners.clear)),
                    row(Icons.schedule_rounded, 'Zamanla', _when == null ? '' : fullDate(_when!.toUtc()), _time, clear: _when == null ? null : () => setState(() => _when = null)),
                    SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Yorumlara izin ver'), value: _comments, onChanged: _busy ? null : (x) => setState(() => _comments = x)),
                    SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Beğeni sayısını gizle'), value: _hideLikes, onChanged: _busy ? null : (x) => setState(() => _hideLikes = x)),
                  ]),
          ),
        ]),
      ),
    );
  }
}
