import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/design/bb.dart';
import '../../core/location/location_picker.dart';
import '../../core/music/music_picker.dart';
import '../../core/music/music_service.dart';
import '../../core/social/mention_text_field.dart';
import '../../core/social/people_picker.dart';
import '../../core/social/sport_suggestion.dart';
import '../../providers/user_provider.dart';
import '../gamification/gamification_providers.dart';
import '../live_scores/match_card.dart';
import '../live_scores/match_data.dart' show fullDate;
import '../moderation/sanction_guard.dart';
import '../news/news_share_bus.dart';
import '../shared/models/sport_category.dart';
import '../social/data/social_repository.dart';
import '../v23/v23_social_repository.dart';
import 'data/posts_repository.dart';
import 'edit_post_screen.dart' show PhotoEditStrip;
import 'providers/feed_providers.dart';
import 'widgets/feed_item_card.dart' show NewsCard;
import 'widgets/post_actions.dart' show visibilityIcons, visibilityLabels;

/// Fotoğrafın akışta görüneceği oran.
Future<double> photoRatio(Uint8List bytes) async {
  try {
    final img = (await (await ui.instantiateImageCodec(bytes)).getNextFrame()).image;
    final r = (img.width / img.height).clamp(.8, 1.91).toDouble();
    img.dispose();
    return r;
  } catch (_) {
    return 1;
  }
}

/// Gönderi, kısa video ve hikâye arasında geçiş.
class CreateModeBar extends StatelessWidget {
  const CreateModeBar({super.key, required this.index, required this.onChanged});
  final int index;
  final ValueChanged<int> onChanged;
  static const labels = ['Gönderi', 'Kısa video', 'Hikâye'];
  static const routes = ['/create', '/reels/create', '/story/create'];

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.surfaceContainerLow, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        for (var i = 0; i < 3; i++)
          Expanded(
            child: Semantics(
              selected: i == index,
              button: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(11),
                onTap: () => i == index ? null : onChanged(i),
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: i == index ? c.primary : null, borderRadius: BorderRadius.circular(11)),
                  child: FittedBox(child: Text(labels[i], style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: i == index ? c.onPrimary : c.onSurfaceVariant))),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

class CreatePostScreen extends ConsumerStatefulWidget {
  const CreatePostScreen({super.key, this.news, this.draft});
  final NewsShareDraft? news;

  /// content_drafts satırı; taslaklardan açılınca gelir.
  final Map<String, dynamic>? draft;
  @override
  ConsumerState<CreatePostScreen> createState() => _CreatePostScreenState();
}

class _CreatePostScreenState extends ConsumerState<CreatePostScreen> {
  final _text = TextEditingController(), _question = TextEditingController();
  final _options = [TextEditingController(), TextEditingController()];
  final _photos = <PostPhoto>[];
  final _partners = <Map<String, dynamic>>[];
  NewsShareDraft? _news;
  Map<String, dynamic>? _match;
  MusicTrack? _music;
  DateTime? _when;
  SportCategory _sport = SportCategory.all;
  String _topic = '', _place = '', _visibility = 'public', _draftMedia = '';
  double? _ratio;
  bool _poll = false, _comments = true, _hideLikes = false, _busy = false, _done = false;

  static const _topics = ['Tartışma', 'Maç günü', 'Antrenman', 'Transfer', 'Tahmin', 'İstatistik', 'Soru', 'Mizah'];

  @override
  void initState() {
    super.initState();
    _news = widget.news;
    final d = widget.draft;
    if (d != null) {
      final p = Map<String, dynamic>.from(d['payload'] as Map? ?? const {});
      String s(String k) => (p[k] ?? '').toString();
      _text.text = s('content');
      _sport = SportCategoryX.fromDb(s('sport'));
      _topic = _topics.contains(s('topic')) ? s('topic') : '';
      _place = s('location');
      _visibility = visibilityLabels.containsKey(s('visibility')) ? s('visibility') : 'public';
      _comments = p['allow_comments'] != false;
      _hideLikes = p['hide_likes'] == true;
      _draftMedia = s('media_url');
      _ratio = (p['media_ratio'] as num?)?.toDouble();
      _match = p['match'] is Map ? Map<String, dynamic>.from(p['match'] as Map) : null;
      if (s('news_payload').isNotEmpty) _news = NewsShareDraft.decode(s('news_payload'));
      if (s('music_url').isNotEmpty) _music = MusicTrack.read(s('music_url'), s('music_title'), p['music_meta'], artist: s('music_artist'));
      _partners.addAll([for (final x in p['collaborators'] as List? ?? const []) Map<String, dynamic>.from(x as Map)]);
      final o = [for (final x in p['poll_options'] as List? ?? const []) x.toString()];
      if (p['poll_enabled'] == true) {
        _poll = true;
        _question.text = s('poll_question');
        for (var i = 0; i < o.length && i < 4; i++) {
          if (i >= _options.length) _options.add(TextEditingController());
          _options[i].text = o[i];
        }
      }
      _when = DateTime.tryParse('${d['scheduled_for'] ?? ''}')?.toLocal();
      if (_when?.isBefore(DateTime.now()) ?? false) _when = null;
    }
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    for (final c in [_text, _question, ..._options]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _dirty => !_done && (_text.text.trim().isNotEmpty || _photos.isNotEmpty || _draftMedia.isNotEmpty || _news != null || _match != null || _poll);
  bool get _canPost => !_busy && (_text.text.trim().isNotEmpty || _photos.isNotEmpty || _draftMedia.isNotEmpty || _news != null || _match != null || _poll);

  Future<void> _addPhotos() async {
    final left = 10 - _photos.length;
    if (left <= 0) return showMessage(context, 'En fazla 10 fotoğraf ekleyebilirsin.');
    final picker = ImagePicker();
    final files = left == 1
        ? [if (await picker.pickImage(source: ImageSource.gallery, imageQuality: 86, maxWidth: 1600, maxHeight: 2000) case final f?) f]
        : await picker.pickMultiImage(imageQuality: 86, maxWidth: 1600, maxHeight: 2000, limit: left);
    if (files.isEmpty) return;
    final add = [for (final f in files.take(left)) PostPhoto.picked(await f.readAsBytes(), f.name.contains('.') ? f.name.split('.').last : 'jpg')];
    if (mounted) {
      setState(() {
        _draftMedia = '';
        _photos.addAll(add);
      });
    }
  }

  Future<void> _submit() async {
    if (!_canPost) return;
    final options = [for (final o in _options) if (o.text.trim().isNotEmpty) o.text.trim()];
    if (_poll && (_question.text.trim().isEmpty || options.length < 2)) return showMessage(context, 'Ankete bir soru ve en az iki seçenek yaz.');
    final comment = _text.text.trim();
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    final later = _when != null && _when!.isAfter(DateTime.now());
    try {
      await ref.read(postsRepositoryProvider).createPost(
            content: _news?.encode(comment: comment) ?? comment,
            sport: _sport,
            photos: [for (final p in _photos) (bytes: p.bytes!, extension: p.extension)],
            existingMediaUrl: _draftMedia,
            mediaRatio: _photos.isNotEmpty ? await photoRatio(_photos.first.bytes!) : _draftMedia.isEmpty ? null : _ratio ?? 1,
            match: _match,
            pollQuestion: _poll ? _question.text.trim() : '',
            pollOptions: _poll ? options : const [],
            topic: _topic,
            visibility: _visibility,
            allowComments: _comments,
            hideLikes: _hideLikes,
            locationLabel: _place,
            mediaType: _photos.isEmpty && _draftMedia.isEmpty ? 'none' : 'image',
            audioUrl: _music?.audioUrl ?? '',
            audioTitle: _music?.title ?? '',
            audioArtist: _music?.artist ?? '',
            audioMeta: _music?.meta,
            scheduledFor: later ? _when : null,
            collaboratorUserIds: [for (final p in _partners) p['id'].toString()],
          );
      if (widget.draft != null) {
        ref.read(v23SocialRepositoryProvider).deleteDraft(widget.draft!['id'].toString()).then((_) => ref.invalidate(draftsProvider), onError: (_) {});
      }
      ref.invalidate(feedItemsProvider);
      ref.invalidate(sportFeedProvider);
      ref.invalidate(followingFeedProvider);
      ref.invalidate(myPostsProvider);
      ref.invalidate(profileStatsProvider);
      ref.read(gamificationProvider.notifier)
        ..track('daily_posts')
        ..track('posts');
      if (!mounted) return;
      setState(() => _done = true);
      final messenger = ScaffoldMessenger.of(context);
      context.canPop() ? context.pop(true) : context.go('/home');
      messenger.showSnackBar(SnackBar(content: Text(later ? 'Gönderin ${fullDate(_when!.toUtc())} için zamanlandı.' : 'Gönderin paylaşıldı.')));
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showMessage(context, e is SanctionWriteException ? e.message : 'Paylaşılamadı. Yazdıkların duruyor, bağlantını kontrol edip tekrar dene.');
      }
    }
  }

  Future<bool> _saveDraft() async {
    final repo = ref.read(v23SocialRepositoryProvider);
    setState(() => _busy = true);
    try {
      final media = _photos.isEmpty ? _draftMedia : await repo.uploadDraftMedia(_photos.first.bytes!, _photos.first.extension);
      await repo.saveDraft(
        id: widget.draft?['id']?.toString(),
        kind: 'post',
        payload: {
          'content': _text.text.trim(), 'sport': _sport.dbValue, 'topic': _topic, 'visibility': _visibility, 'location': _place, 'allow_comments': _comments, 'hide_likes': _hideLikes,
          'music_title': _music?.title ?? '', 'music_artist': _music?.artist ?? '', 'music_url': _music?.audioUrl ?? '', 'music_meta': _music?.meta,
          'collaborators': [for (final e in _partners) {'id': e['id'], 'username': e['username'], 'display_name': e['display_name']}],
          'media_url': media, 'media_type': media.isEmpty ? 'none' : 'image', 'media_ratio': _photos.isEmpty ? _ratio : await photoRatio(_photos.first.bytes!), 'match': _match,
          'poll_enabled': _poll, 'poll_question': _question.text.trim(), 'poll_options': [for (final o in _options) if (o.text.trim().isNotEmpty) o.text.trim()],
          if (_news != null) 'news_payload': _news!.encode(comment: ''),
        },
        scheduledFor: _when,
      );
      ref.invalidate(draftsProvider);
      return true;
    } catch (_) {
      if (mounted) showMessage(context, 'Taslak kaydedilemedi. Bağlantını kontrol et.');
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _leave() async {
    if (!_dirty) return true;
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (s) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Gönderi paylaşılmadı', textAlign: TextAlign.center, style: Theme.of(s).textTheme.titleLarge),
            if (_photos.length > 1) const Padding(padding: EdgeInsets.only(top: 6), child: Text('Taslakta yalnızca ilk fotoğraf saklanır.', textAlign: TextAlign.center)),
            const SizedBox(height: 16),
            FilledButton(onPressed: () => Navigator.pop(s, 'save'), child: const Text('Taslaklara kaydet')),
            const SizedBox(height: 8),
            OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: Theme.of(s).colorScheme.error), onPressed: () => Navigator.pop(s, 'drop'), child: const Text('Sil ve çık')),
            TextButton(onPressed: () => Navigator.pop(s), child: const Text('Yazmaya devam et')),
          ]),
        ),
      ),
    );
    if (v == 'drop') return true;
    return v == 'save' && await _saveDraft();
  }

  Future<void> _exit([String? to]) async {
    if (_busy || !await _leave() || !mounted) return;
    setState(() => _done = true);
    if (to != null) {
      context.pushReplacement(to);
    } else {
      context.canPop() ? context.pop() : context.go('/home');
    }
  }

  Future<void> _pickVisibility() async {
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final e in visibilityLabels.entries)
            ListTile(leading: Icon(visibilityIcons[e.key]), title: Text(e.value), trailing: e.key == _visibility ? const Icon(Icons.check_rounded) : null, onTap: () => Navigator.pop(s, e.key)),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (v != null) setState(() => _visibility = v);
  }

  Future<void> _pickTime(StateSetter sheet) async {
    final now = DateTime.now();
    final day = await showDatePicker(context: context, firstDate: now, lastDate: now.add(const Duration(days: 180)), initialDate: _when ?? now);
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_when ?? now.add(const Duration(hours: 1))));
    if (time == null || !mounted) return;
    final v = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    if (v.isBefore(now)) return showMessage(context, 'İleri bir saat seç.');
    sheet(() => _when = v);
    setState(() {});
  }

  void _options2() => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => StatefulBuilder(builder: (context, sheet) {
          void both(VoidCallback f) {
            sheet(f);
            setState(() {});
          }

          final t = Theme.of(context).textTheme;
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Gönderi ayarları', style: t.titleLarge),
                const SizedBox(height: 16),
                DropdownButtonFormField<SportCategory>(
                  initialValue: _sport,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Spor'),
                  items: [for (final x in SportCategory.values) DropdownMenuItem(value: x, child: Text(x == SportCategory.all ? 'Seçilmedi' : x.title))],
                  onChanged: (v) => both(() => _sport = v ?? SportCategory.all),
                ),
                const SizedBox(height: 16),
                Text('Konu', style: t.titleSmall),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [for (final x in _topics) ChoiceChip(label: Text(x), selected: _topic == x, labelStyle: TextStyle(color: _topic == x ? Theme.of(context).colorScheme.onPrimary : null), onSelected: (v) => both(() => _topic = v ? x : ''))]),
                const SizedBox(height: 10),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Birlikte paylaş'),
                  subtitle: Text(_partners.isEmpty ? 'Davet kabul edilince onun adı da görünür' : [for (final p in _partners) '@${p['username']}'].join(', ')),
                  trailing: _partners.isEmpty ? const Icon(Icons.chevron_right_rounded) : IconButton(tooltip: 'Kaldır', onPressed: () => both(_partners.clear), icon: const Icon(Icons.close_rounded)),
                  onTap: () async {
                    final p = await showPeoplePicker(context, ref, title: 'Kiminle paylaşıyorsun?');
                    if (p != null && !_partners.any((x) => x['id'] == p['id'])) both(() => _partners.add(p));
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Müzik'),
                  subtitle: Text(_music == null ? 'Eklenmedi' : _music!.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: _music == null ? const Icon(Icons.chevron_right_rounded) : IconButton(tooltip: 'Kaldır', onPressed: () => both(() => _music = null), icon: const Icon(Icons.close_rounded)),
                  onTap: () async {
                    final m = await showMusicPicker(context, current: _music);
                    if (m != null) both(() => _music = m.id == MusicTrack.none.id ? null : m);
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Zamanla'),
                  subtitle: Text(_when == null ? 'Hemen paylaşılır' : fullDate(_when!.toUtc())),
                  trailing: _when == null ? const Icon(Icons.chevron_right_rounded) : IconButton(tooltip: 'Kaldır', onPressed: () => both(() => _when = null), icon: const Icon(Icons.close_rounded)),
                  onTap: () => _pickTime(sheet),
                ),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Yorumlara izin ver'), value: _comments, onChanged: (v) => both(() => _comments = v)),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Beğeni sayısını gizle'), value: _hideLikes, onChanged: (v) => both(() => _hideLikes = v)),
                const SizedBox(height: 8),
                SizedBox(width: double.infinity, child: FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Tamam'))),
              ]),
            ),
          );
        }),
      );

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final me = ref.watch(userProfileProvider);
    final name = me.displayName.isNotEmpty ? me.displayName : me.username;
    final suggested = _sport == SportCategory.all ? suggestSportFromText(_text.text) : null;
    final settings = [if (_sport != SportCategory.all) _sport.title, if (_topic.isNotEmpty) _topic, if (_when != null) fullDate(_when!.toUtc()), if (_partners.isNotEmpty) '${_partners.length} ortak', if (_music != null) 'Müzik', if (!_comments) 'Yorumlar kapalı', if (_hideLikes) 'Beğeni sayısı gizli'];

    return PopScope(
      canPop: !_dirty && !_busy,
      onPopInvokedWithResult: (did, _) {
        if (!did) _exit();
      },
      child: Scaffold(
        appBar: PageHeader(
          title: 'Yeni gönderi',
          close: true,
          onBack: _exit,
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(92, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                onPressed: _canPost ? _submit : null,
                child: _busy ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: c.primary)) : Text(_when == null ? 'Paylaş' : 'Zamanla'),
              ),
            ),
          ],
        ),
        body: Column(children: [
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          CreateModeBar(index: 0, onChanged: (i) => _exit(CreateModeBar.routes[i])),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 16), children: [
              Row(children: [
                Avatar(name: name, url: me.avatarUrl, size: 44),
                const SizedBox(width: 12),
                Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium)),
                const SizedBox(width: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 42), padding: const EdgeInsets.symmetric(horizontal: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)), textStyle: t.titleSmall),
                  onPressed: _pickVisibility,
                  child: Text(visibilityLabels[_visibility]!),
                ),
              ]),
              const SizedBox(height: 6),
              MentionTextField(
                controller: _text,
                enabled: !_busy,
                autofocus: widget.draft == null && _news == null,
                minLines: _photos.isEmpty ? 4 : 2,
                maxLines: null,
                maxLength: 2000,
                hintText: _news == null ? 'Bugün sahada ne oldu?' : 'Bu haber hakkında ne düşünüyorsun?',
                decoration: InputDecoration(
                  hintText: _news == null ? 'Bugün sahada ne oldu?' : 'Bu haber hakkında ne düşünüyorsun?',
                  hintStyle: TextStyle(fontSize: 19, color: c.onSurfaceVariant),
                  filled: false,
                  counterText: '',
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                ),
              ),
              if (suggested != null) Align(alignment: Alignment.centerLeft, child: ActionChip(label: Text('Spor: ${suggested.title}'), avatar: const Icon(Icons.add_rounded, size: 18), onPressed: () => setState(() => _sport = suggested))),
              if (_place.isNotEmpty)
                Row(children: [
                  Icon(Icons.location_on_outlined, size: 20, color: c.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Expanded(child: Text(_place, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.labelMedium)),
                  IconButton(tooltip: 'Konumu kaldır', onPressed: () => setState(() => _place = ''), icon: const Icon(Icons.close_rounded, size: 20)),
                ]),
              if (_photos.isNotEmpty || _draftMedia.isNotEmpty) _photoStrip(),
              if (_match != null) Padding(padding: const EdgeInsets.only(top: 10), child: MatchCard(match: _match!, onRemove: () => setState(() => _match = null))),
              if (_news != null) Padding(padding: const EdgeInsets.only(top: 10), child: NewsCard(news: _news!, onRemove: () => setState(() => _news = null))),
              if (_poll) _pollEditor(t),
            ]),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              _Tool(icon: Icons.image_outlined, label: 'Fotoğraf', onTap: _busy ? null : _addPhotos),
              _Tool(icon: Icons.bar_chart_rounded, label: 'Anket', on: _poll, onTap: _busy ? null : () => setState(() => _poll = !_poll)),
              _Tool(
                icon: Icons.scoreboard_outlined,
                label: 'Maç ekle',
                on: _match != null,
                onTap: _busy
                    ? null
                    : () async {
                        final m = await pickMatch(context);
                        if (m != null && mounted) setState(() => _match = m);
                      },
              ),
              _Tool(
                icon: Icons.location_on_outlined,
                label: 'Konum',
                on: _place.isNotEmpty,
                onTap: _busy
                    ? null
                    : () async {
                        final p = await showLocationPicker(context, initialQuery: _place);
                        if (p != null && mounted) setState(() => _place = p.label);
                      },
              ),
            ]),
          ),
          const Divider(),
          SafeArea(
            top: false,
            child: InkWell(
              onTap: _busy ? null : _options2,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                child: Row(children: [
                  Expanded(child: Text(settings.isEmpty ? 'Spor, zamanlama ve yorum ayarları' : settings.join(', '), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall)),
                  Text('${_text.text.characters.length} / 2000', style: t.bodySmall),
                  const SizedBox(width: 4),
                  const Icon(Icons.chevron_right_rounded),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _photoStrip() => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: _draftMedia.isEmpty
            ? PhotoEditStrip(photos: _photos, height: 190, onAdd: _busy ? () {} : _addPhotos, onChanged: () => setState(() {}))
            : Align(
                alignment: Alignment.centerLeft,
                child: Stack(children: [
                  ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.network(_draftMedia, fit: BoxFit.cover, height: 190, width: 190 * (_ratio ?? 1))),
                  Positioned(
                    right: 0,
                    top: 0,
                    child: IconButton(
                      tooltip: 'Fotoğrafı kaldır',
                      onPressed: _busy ? null : () => setState(() => _draftMedia = ''),
                      icon: CircleAvatar(radius: 15, backgroundColor: Colors.black.withValues(alpha: .65), child: const Icon(Icons.close_rounded, size: 19, color: Colors.white)),
                    ),
                  ),
                ]),
              ),
      );

  Widget _pollEditor(TextTheme t) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [Expanded(child: Text('Anket', style: t.titleMedium)), IconButton(tooltip: 'Anketi kaldır', onPressed: () => setState(() => _poll = false), icon: const Icon(Icons.close_rounded))]),
          TextField(controller: _question, maxLength: 180, decoration: const InputDecoration(labelText: 'Soru', counterText: '')),
          for (var i = 0; i < _options.length; i++) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _options[i],
              maxLength: 80,
              decoration: InputDecoration(
                labelText: '${i + 1}. seçenek',
                counterText: '',
                suffixIcon: i < 2 ? null : IconButton(tooltip: 'Seçeneği kaldır', onPressed: () => setState(() => _options.removeAt(i).dispose()), icon: const Icon(Icons.close_rounded)),
              ),
            ),
          ],
          if (_options.length < 4) Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: () => setState(() => _options.add(TextEditingController())), child: const Text('Seçenek ekle'))),
        ]),
      );
}

class _Tool extends StatelessWidget {
  const _Tool({required this.icon, required this.label, required this.onTap, this.on = false});
  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final color = on ? Theme.of(context).colorScheme.tertiary : Theme.of(context).colorScheme.onSurface;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Column(children: [Icon(icon, size: 27, color: color), const SizedBox(height: 4), FittedBox(child: Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: color)))]),
        ),
      ),
    );
  }
}
