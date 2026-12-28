import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../core/design/bb.dart';

/// Hikâye için uygulama içi galeri. Birden fazla seçim en çok 10.
Future<List<AssetEntity>?> showStoryGallery(BuildContext context) => showModalBottomSheet<List<AssetEntity>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => DraggableScrollableSheet(expand: false, initialChildSize: .92, minChildSize: .5, maxChildSize: 1, builder: (_, scroll) => _Gallery(scroll: scroll)),
    );

/// Seçilen fotoğrafı hikâyeye uygun boyutta getirir.
Future<({XFile file, Uint8List? bytes, bool video})?> storyFileOf(AssetEntity a) async {
  final video = a.type == AssetType.video;
  final f = await a.file;
  if (f == null) return null;
  final bytes = video ? null : await a.thumbnailDataWithSize(const ThumbnailSize(1440, 2560), quality: 90);
  if (!video && bytes == null) return null;
  return (file: XFile(f.path, name: video ? f.path.split('/').last : 'foto.jpg'), bytes: bytes, video: video);
}

class _Gallery extends StatefulWidget {
  const _Gallery({required this.scroll});
  final ScrollController scroll;
  @override
  State<_Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<_Gallery> with WidgetsBindingObserver {
  static const _size = 80;
  List<AssetPathEntity> _albums = const [];
  AssetPathEntity? _album;
  final _items = <AssetEntity>[], _picked = <AssetEntity>[];
  bool _many = false, _loading = true, _end = false, _denied = false, _limited = false;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.scroll.addListener(_more);
    _open();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.scroll.removeListener(_more);
    super.dispose();
  }

  // Telefon ayarından izin verip dönünce galeri kendiliğinden açılır.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) async {
    if (s != AppLifecycleState.resumed || !_denied) return;
    // Soru penceresi yeniden açılmasın diye önce durum okunur.
    if ((await PhotoManager.getPermissionState(requestOption: const PermissionRequestOption())).hasAccess && mounted) await _open();
  }

  Future<void> _open() async {
    try {
      final p = await PhotoManager.requestPermissionExtend();
      if (!p.hasAccess) {
        if (mounted) setState(() => (_denied = true, _loading = false));
        return;
      }
      _limited = p == PermissionState.limited;
      _albums = await PhotoManager.getAssetPathList(type: RequestType.common, filterOption: FilterOptionGroup(orders: [const OrderOption(type: OrderOptionType.createDate)]));
      _album = _albums.where((a) => a.isAll).firstOrNull ?? _albums.firstOrNull;
      _denied = false;
      await _load();
    } catch (_) {
      if (mounted) setState(() => (_denied = true, _loading = false));
    }
  }

  void _more() {
    if (!_loading && !_end && widget.scroll.position.extentAfter < 900) _load();
  }

  Future<void> _load() async {
    final a = _album;
    if (a == null) return setState(() => _loading = false);
    setState(() => _loading = true);
    final next = await a.getAssetListPaged(page: _page, size: _size);
    if (!mounted || a != _album) return;
    setState(() {
      _page++;
      _items.addAll(next);
      _end = next.length < _size;
      _loading = false;
    });
  }

  void _choose(AssetPathEntity a) {
    setState(() {
      _album = a;
      _items.clear();
      _page = 0;
      _end = false;
    });
    _load();
  }

  void _tap(AssetEntity a) {
    if (!_many) return Navigator.pop(context, [a]);
    setState(() {
      if (_picked.contains(a)) {
        _picked.remove(a);
      } else if (_picked.length < 10) {
        _picked.add(a);
      } else {
        showMessage(context, 'En fazla 10 tane seçebilirsin.');
      }
    });
  }

  static String _name(AssetPathEntity a) => a.isAll ? 'Son eklenenler' : switch (a.name) { 'Camera' => 'Kamera', 'Screenshots' => 'Ekran görüntüleri', 'Download' || 'Downloads' => 'İndirilenler', 'Movies' => 'Filmler', _ => a.name };

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Stack(children: [
      CustomScrollView(controller: widget.scroll, slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 10, 8),
            child: Row(children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _albums.isEmpty
                      ? Text('Galeri', style: Theme.of(context).textTheme.titleLarge)
                      : PopupMenuButton<AssetPathEntity>(
                          tooltip: 'Albüm seç',
                          constraints: const BoxConstraints(maxHeight: 420),
                          onSelected: _choose,
                          itemBuilder: (_) => [for (final a in _albums) PopupMenuItem(value: a, child: Text(_name(a)))],
                          child: Row(mainAxisSize: MainAxisSize.min, children: [Flexible(child: Text(_album == null ? 'Galeri' : _name(_album!), maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleLarge)), const Icon(Icons.expand_more_rounded)]),
                        ),
                ),
              ),
              if (!_denied)
                ChoiceChip(
                  label: const Text('Çoklu seç'),
                  selected: _many,
                  onSelected: (v) => setState(() {
                    _many = v;
                    _picked.clear();
                  }),
                ),
            ]),
          ),
        ),
        if (_limited)
          SliverToBoxAdapter(
            child: ListTile(title: const Text('Yalnızca izin verdiğin fotoğraflar görünüyor.'), trailing: TextButton(onPressed: () => PhotoManager.presentLimited().then((_) => _choose(_album!)), child: const Text('Ekle'))),
          ),
        if (_denied)
          SliverFillRemaining(hasScrollBody: false, child: EmptyNote(title: 'Galerine izin ver', text: 'Fotoğraf ve videolarını burada görmek için izin gerekiyor.', action: 'İzin ver', onAction: PhotoManager.openSetting))
        else if (_items.isEmpty)
          SliverFillRemaining(hasScrollBody: false, child: _loading ? const Center(child: CircularProgressIndicator()) : const EmptyNote(text: 'Bu albüm boş.'))
        else
          SliverPadding(
            padding: const EdgeInsets.only(bottom: 90),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 2, crossAxisSpacing: 2, childAspectRatio: 9 / 14),
              itemCount: _items.length,
              itemBuilder: (_, i) {
                final a = _items[i], at = _picked.indexOf(a);
                return GestureDetector(
                  onTap: () => _tap(a),
                  onLongPress: () {
                    if (!_many) setState(() => _many = true);
                    _tap(a);
                  },
                  child: Stack(fit: StackFit.expand, children: [
                    _Thumb(key: ValueKey(a.id), asset: a),
                    if (a.type == AssetType.video)
                      Positioned(right: 6, bottom: 5, child: Text('${a.duration ~/ 60}:${(a.duration % 60).toString().padLeft(2, '0')}', style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700, shadows: [Shadow(blurRadius: 6)]))),
                    if (_many)
                      Positioned(
                        right: 6,
                        top: 6,
                        child: Container(
                          width: 27,
                          height: 27,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: at < 0 ? Colors.black38 : c.primary, border: Border.all(color: Colors.white, width: 2)),
                          child: at < 0 ? null : Text('${at + 1}', style: TextStyle(color: c.onPrimary, fontWeight: FontWeight.w700, fontSize: 14)),
                        ),
                      ),
                  ]),
                );
              },
            ),
          ),
      ]),
      if (_picked.isNotEmpty) Positioned(left: 16, right: 16, bottom: 16, child: FilledButton(onPressed: () => Navigator.pop(context, _picked), child: Text('${_picked.length} öğeyi ekle'))),
    ]);
  }
}

class _Thumb extends StatefulWidget {
  const _Thumb({super.key, required this.asset});
  final AssetEntity asset;
  @override
  State<_Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<_Thumb> {
  late final _data = widget.asset.thumbnailDataWithSize(const ThumbnailSize(300, 466));
  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _data,
        builder: (_, s) => s.data == null ? ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerLow) : Image.memory(s.data!, fit: BoxFit.cover, gaplessPlayback: true),
      );
}
