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
      if (mounted) setState(() => _error = "Müzik kataloğu yüklenemedi. Bağlantı veya katalog erişimini Test Merkezi'nden kontrol et.");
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
  Widget build(BuildContext context) {
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .72,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Müzik', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              Text('Katalog yalnız lisanslı, royalty-free veya size ait sesleri kullanacak şekilde tasarlandı.', style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 12),
              TextField(
                controller: _query,
                onChanged: (v) {
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 350), () => _load(v));
                },
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Şarkı veya sanatçı ara…'),
              ),
            ]),
          ),
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.graphic_eq_rounded)),
            title: const Text('Orijinal ses', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: const Text('Videonun kendi sesini kullan.'),
            onTap: () => Navigator.pop(context, const MusicTrack(id: 'original', title: 'Orijinal ses', artist: '', audioUrl: '')),
          ),
          const Divider(height: 1),
          if (_error.isNotEmpty) Padding(padding: const EdgeInsets.all(14), child: Text(_error, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _tracks.isEmpty
                    ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Bu aramada parça bulunamadı.')))
                    : ListView.builder(
                        itemCount: _tracks.length,
                        itemBuilder: (_, i) {
                          final t = _tracks[i];
                          return ListTile(
                            leading: CircleAvatar(
                              backgroundImage: t.coverUrl.isEmpty ? null : NetworkImage(t.coverUrl),
                              child: t.coverUrl.isEmpty ? const Icon(Icons.music_note_rounded) : null,
                            ),
                            title: Text(t.title, style: const TextStyle(fontWeight: FontWeight.w800)),
                            subtitle: Text('${t.artist}${t.licenseLabel.isEmpty ? '' : ' • ${t.licenseLabel}'}', maxLines: 1, overflow: TextOverflow.ellipsis),
                            trailing: IconButton(
                              tooltip: _playing == t.id ? 'Durdur' : 'Önizle',
                              onPressed: () => _preview(t),
                              icon: Icon(_playing == t.id ? Icons.stop_circle_outlined : Icons.play_circle_outline_rounded),
                            ),
                            onTap: () async { await _player.stop(); if (context.mounted) Navigator.pop(context, t); },
                          );
                        },
                      ),
          ),
        ]),
      ),
    );
  }
}
