import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/design/bb.dart';
import '../../core/location/location_picker.dart';
import '../../core/social/mention_text_field.dart';
import '../moderation/sanction_guard.dart';
import '../news/news_share_bus.dart';
import '../shared/models/sport_category.dart';
import 'create_post_screen.dart' show photoRatio;
import 'data/posts_repository.dart';
import 'models/feed_item.dart';
import 'widgets/post_actions.dart' show cleanPostText, visibilityLabels;

/// Paylaşılmış gönderiyi düzenler: yazı, fotoğraflar, kapak ve kimlerin ne göreceği.
/// Kaydedilince true döner.
class EditPostScreen extends ConsumerStatefulWidget {
  const EditPostScreen({super.key, required this.item});
  final FeedItem item;
  @override
  ConsumerState<EditPostScreen> createState() => _EditPostState();
}

class _EditPostState extends ConsumerState<EditPostScreen> {
  FeedItem get item => widget.item;
  late final _text = TextEditingController(text: cleanPostText(item.body));
  late final _photos = [if (!item.isVideo) for (final u in item.mediaUrls) PostPhoto.saved(u)];
  late var _place = item.locationLabel, _visibility = visibilityLabels.containsKey(item.visibility) ? item.visibility : 'public';
  late var _sport = item.sport;
  late var _comments = item.allowComments, _hideLikes = item.hideLikes;
  PostPhoto? _cover;
  bool _busy = false, _changed = false;

  @override
  void initState() {
    super.initState();
    _text.addListener(() {
      if (!_changed && _text.text != cleanPostText(item.body)) setState(() => _changed = true);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _set(VoidCallback f) => setState(() {
        f();
        _changed = true;
      });

  static Future<PostPhoto> _read(XFile f) async => PostPhoto.picked(await f.readAsBytes(), f.name.contains('.') ? f.name.split('.').last : 'jpg');

  Future<void> _add() async {
    final left = 10 - _photos.length;
    if (left <= 0) return showMessage(context, 'En fazla 10 fotoğraf olabilir.');
    final p = ImagePicker();
    final files = left == 1
        ? [if (await p.pickImage(source: ImageSource.gallery, imageQuality: 86, maxWidth: 1600, maxHeight: 2000) case final f?) f]
        : await p.pickMultiImage(imageQuality: 86, maxWidth: 1600, maxHeight: 2000, limit: left);
    if (files.isEmpty) return;
    final add = [for (final f in files.take(left)) await _read(f)];
    if (mounted) _set(() => _photos.addAll(add));
  }

  Future<void> _pickCover() async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 86, maxWidth: 1080, maxHeight: 1920);
    if (f == null) return;
    final p = await _read(f);
    if (mounted) _set(() => _cover = p);
  }

  Future<void> _save() async {
    final text = _text.text.trim(), news = NewsShareDraft.decode(item.body);
    if (text.isEmpty && news == null && _photos.isEmpty && !item.isVideo && item.match == null && item.pollQuestion.isEmpty) return showMessage(context, 'Bir yazı yaz ya da fotoğraf ekle.');
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    final urls = [for (final p in _photos) p.url], same = !item.isVideo && !_photos.any((p) => p.bytes != null) && urls.length == item.mediaUrls.length && [for (var i = 0; i < urls.length; i++) urls[i] == item.mediaUrls[i]].every((x) => x);
    try {
      await ref.read(postsRepositoryProvider).updatePost(
            item,
            news == null ? text : news.encode(comment: text),
            sport: _sport,
            visibility: _visibility,
            locationLabel: _place,
            allowComments: _comments,
            hideLikes: _hideLikes,
            photos: item.isVideo || same ? null : _photos,
            // Oran ilk fotoğrafa göredir; ilk fotoğraf değişmediyse eskisi kalır.
            mediaRatio: item.isVideo || same || _photos.isEmpty ? null : _photos.first.bytes != null ? await photoRatio(_photos.first.bytes!) : _photos.first.url == item.mediaUrls.firstOrNull ? item.mediaRatio : await _savedRatio(_photos.first.url),
            cover: _cover,
          );
      if (!mounted) return;
      setState(() => _changed = false);
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, e is SanctionWriteException ? e.message : 'Kaydedilemedi. Değişikliklerin duruyor, bağlantını kontrol edip tekrar dene.');
    }
  }

  Future<double> _savedRatio(String url) async {
    try {
      final d = await NetworkAssetBundle(Uri.parse(url)).load(url);
      return photoRatio(d.buffer.asUint8List());
    } catch (_) {
      return item.mediaRatio ?? 1;
    }
  }

  Future<void> _close() async {
    if (_busy) return;
    if (_changed && !await askConfirm(context, title: 'Değişiklikler silinsin mi?', text: 'Kaydetmeden çıkarsan gönderi eski hâliyle kalır.', yes: 'Sil ve çık')) return;
    if (!mounted) return;
    setState(() => _changed = false);
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? Navigator.pop(context) : null);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme, c = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_changed && !_busy,
      onPopInvokedWithResult: (did, _) {
        if (!did) _close();
      },
      child: Scaffold(
        appBar: PageHeader(
          title: 'Düzenle',
          close: true,
          onBack: _close,
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(92, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                onPressed: _changed && !_busy ? _save : null,
                child: const Text('Kaydet'),
              ),
            ),
          ],
        ),
        body: AbsorbPointer(
          absorbing: _busy,
          child: Column(children: [
            if (_busy) const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
                if (item.isVideo)
                  Row(children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Container(width: 108, height: 172, color: Palet.nightDeep, child: _cover != null ? Image.memory(_cover!.bytes!, fit: BoxFit.cover) : item.coverUrl.isEmpty ? const Icon(Icons.smart_display_outlined, color: Colors.white70, size: 36) : CachedNetworkImage(imageUrl: item.coverUrl, fit: BoxFit.cover)),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Kapak fotoğrafı', style: t.titleMedium),
                        const SizedBox(height: 4),
                        Text('Profilinde ve video açılırken görünür.', style: t.bodyMedium?.copyWith(color: c.onSurfaceVariant)),
                        const SizedBox(height: 10),
                        OutlinedButton(onPressed: _pickCover, child: const Text('Kapağı değiştir')),
                      ]),
                    ),
                  ])
                else ...[
                  PhotoEditStrip(photos: _photos, onAdd: _add, onChanged: () => _set(() {})),
                  if (_photos.length > 1) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Sırayı değiştirmek için basılı tutup sürükle.', style: t.bodySmall)),
                ],
                const SizedBox(height: 16),
                MentionTextField(controller: _text, enabled: !_busy, minLines: 3, maxLines: null, maxLength: 2000, hintText: 'Bir şeyler yaz', decoration: const InputDecoration(labelText: 'Yazı', alignLabelWithHint: true)),
                const SizedBox(height: 10),
                DropdownButtonFormField<SportCategory>(
                  initialValue: _sport,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Spor'),
                  items: [for (final x in SportCategory.values) DropdownMenuItem(value: x, child: Text(x == SportCategory.all ? 'Seçilmedi' : x.title))],
                  onChanged: (v) => _set(() => _sport = v ?? SportCategory.all),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: _visibility,
                  decoration: const InputDecoration(labelText: 'Kimler görsün'),
                  items: [for (final e in visibilityLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                  onChanged: (v) => _set(() => _visibility = v ?? 'public'),
                ),
                const SizedBox(height: 6),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Konum'),
                  subtitle: Text(_place.isEmpty ? 'Eklenmedi' : _place, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: _place.isEmpty ? const Icon(Icons.chevron_right_rounded) : IconButton(tooltip: 'Konumu kaldır', onPressed: () => _set(() => _place = ''), icon: const Icon(Icons.close_rounded)),
                  onTap: () async {
                    final p = await showLocationPicker(context, initialQuery: _place);
                    if (p != null && mounted) _set(() => _place = p.label);
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Yorumlara izin ver'),
                  subtitle: Text(item.commentsLocked ? 'Yönetim bu gönderide yorumları kapattı.' : 'Kapatınca eski yorumlar silinmez, yenisi yazılamaz.'),
                  value: _comments && !item.commentsLocked,
                  onChanged: item.commentsLocked ? null : (v) => _set(() => _comments = v),
                ),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Beğeni sayısını gizle'), subtitle: const Text('Sayıyı yalnızca sen görürsün.'), value: _hideLikes, onChanged: (v) => _set(() => _hideLikes = v)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Yana kayan fotoğraf şeridi: ekle, kaldır, basılı tutup sırala.
class PhotoEditStrip extends StatelessWidget {
  const PhotoEditStrip({super.key, required this.photos, required this.onAdd, required this.onChanged, this.height = 172});
  final List<PostPhoto> photos;
  final VoidCallback onAdd, onChanged;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final add = Semantics(
      button: true,
      label: 'Fotoğraf ekle',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onAdd,
        child: Container(
          width: photos.isEmpty ? double.infinity : 108,
          height: photos.isEmpty ? 92 : height,
          decoration: BoxDecoration(color: c.surfaceContainerLow, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.outlineVariant)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.add_photo_alternate_outlined, size: 30, color: c.primary), const SizedBox(height: 6), Text('Fotoğraf ekle', textAlign: TextAlign.center, style: Theme.of(context).textTheme.labelMedium)]),
        ),
      ),
    );
    if (photos.isEmpty) return add;
    return SizedBox(
      height: height,
      child: ReorderableListView.builder(
        scrollDirection: Axis.horizontal,
        buildDefaultDragHandles: false,
        proxyDecorator: (w, _, a) => ScaleTransition(scale: Tween(begin: 1.0, end: 1.04).animate(a), child: Material(color: Colors.transparent, child: w)),
        onReorderStart: (_) => HapticFeedback.mediumImpact(),
        onReorder: (from, to) {
          photos.insert(to > from ? to - 1 : to, photos.removeAt(from));
          onChanged();
        },
        footer: photos.length < 10 ? add : null,
        itemCount: photos.length,
        itemBuilder: (_, i) => ReorderableDelayedDragStartListener(
          key: ObjectKey(photos[i]),
          index: i,
          child: Padding(
            padding: const EdgeInsets.only(right: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                width: height * .78,
                height: height,
                child: Stack(fit: StackFit.expand, children: [
                  ColoredBox(color: c.surfaceContainerHigh),
                  if (photos[i].bytes != null) Image.memory(photos[i].bytes!, fit: BoxFit.cover, cacheHeight: 570) else CachedNetworkImage(imageUrl: photos[i].url, fit: BoxFit.cover),
                  Positioned(
                    left: 8,
                    bottom: 8,
                    child: Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3), decoration: BoxDecoration(color: Colors.black.withValues(alpha: .6), borderRadius: BorderRadius.circular(20)), child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700))),
                  ),
                  Positioned(
                    right: 0,
                    top: 0,
                    child: IconButton(
                      tooltip: 'Fotoğrafı kaldır',
                      onPressed: () {
                        photos.removeAt(i);
                        onChanged();
                      },
                      icon: CircleAvatar(radius: 15, backgroundColor: Colors.black.withValues(alpha: .65), child: const Icon(Icons.close_rounded, size: 19, color: Colors.white)),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
