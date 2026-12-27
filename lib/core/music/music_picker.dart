import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import 'music_service.dart';

Future<MusicTrack?> showMusicPicker(BuildContext context) {
  return showModalBottomSheet<MusicTrack>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _MusicPickerSheet(),
  );
}

class _MusicPickerSheet extends StatefulWidget {
  const _MusicPickerSheet();
  @override
  State<_MusicPickerSheet> createState() => _MusicPickerSheetState();
}

class _MusicPickerSheetState extends State<_MusicPickerSheet> {
  final _query = TextEditingController();
  final _player = AudioPlayer();
  Timer? _debounce;
  List<MusicTrack> _tracks = const [];
  bool _loading = true;
  String _playing = '';
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<void> _load(String q) async {
    setState(() { _loading = true; _error = ''; });
    try {
      final tracks = await MusicService.instance.search(q);
      if (mounted) setState(() => _tracks = tracks);
    } catch (_) {
      if (mounted) setState(() => _error = 'Müzikler yüklenemedi. Bağlantını kontrol et.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _preview(MusicTrack t) async {
    if (_playing == t.id) {
      await _player.stop();
      if (mounted) setState(() => _playing = '');
      return;
    }
    await _player.stop();
    final source = t.audioUrl.startsWith('asset://') ? AssetSource(t.audioUrl.substring('asset://'.length)) : UrlSource(t.audioUrl);
    await _player.play(source);
    if (mounted) setState(() => _playing = t.id);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .6,
            child: Column(children: [
              Text('Müzik ekle', style: Theme.of(context).textTheme.titleLarge),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: TextField(
                  controller: _query,
                  onChanged: (v) {
                    _debounce?.cancel();
                    _debounce = Timer(const Duration(milliseconds: 350), () => _load(v));
                  },
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Parça ya da sanatçı'),
                ),
              ),
              if (_loading) const LinearProgressIndicator(),
              Expanded(
                child: ListView(children: [
                  ListTile(leading: const Icon(Icons.graphic_eq_rounded), title: const Text('Kendi sesi'), subtitle: const Text('Müzik eklenmez.'), onTap: () => Navigator.pop(context, const MusicTrack(id: 'original', title: 'Orijinal ses', artist: '', audioUrl: ''))),
                  if (_error.isNotEmpty) Padding(padding: const EdgeInsets.all(20), child: Text(_error, textAlign: TextAlign.center)),
                  if (!_loading && _error.isEmpty && _tracks.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('Bu adda bir parça yok.', textAlign: TextAlign.center)),
                  for (final t in _tracks)
                    ListTile(
                      leading: IconButton(tooltip: _playing == t.id ? 'Durdur' : 'Dinle', onPressed: () => _preview(t), icon: Icon(_playing == t.id ? Icons.stop_circle_outlined : Icons.play_circle_outline_rounded, size: 30)),
                      title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(t.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                      onTap: () async {
                        await _player.stop();
                        if (context.mounted) Navigator.pop(context, t);
                      },
                    ),
                ]),
              ),
            ]),
          ),
        ),
      );
}
