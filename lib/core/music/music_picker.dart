import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../design/bb.dart';
import 'music_service.dart';
import 'song_player.dart';

String songClock(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

/// [current] verilirse o şarkının ayarı açılır; değiştirilebilir ya da kaldırılabilir
/// (kaldırınca [MusicTrack.none] döner).
Future<MusicTrack?> showMusicPicker(BuildContext context, {MusicTrack? current}) => showModalBottomSheet<MusicTrack>(context: context, isScrollControlled: true, useSafeArea: true, showDragHandle: true, builder: (_) => _Picker(current: current));

/// Şarkının sanatçısı, lisansı ve kaynağı.
Future<void> showSong(BuildContext context, MusicTrack t) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (s) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              _Cover(t.coverUrl, 64),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(s).textTheme.titleLarge), if (t.artist.isNotEmpty) Text(t.artist, style: Theme.of(s).textTheme.bodyLarge)])),
            ]),
            if (t.licenseLabel.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 14), child: Text('Lisans: ${t.licenseLabel}', style: Theme.of(s).textTheme.bodyMedium)),
            if (t.sourceUrl.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 14), child: OutlinedButton(onPressed: () => launchUrl(Uri.parse(t.sourceUrl), mode: LaunchMode.externalApplication), child: const Text('Şarkının sayfasını aç'))),
            if (t.licenseUrl.isNotEmpty) TextButton(onPressed: () => launchUrl(Uri.parse(t.licenseUrl), mode: LaunchMode.externalApplication), child: const Text('Lisansı oku')),
          ]),
        ),
      ),
    );

class _Cover extends StatelessWidget {
  const _Cover(this.url, this.size);
  final String url;
  final double size;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final blank = ColoredBox(color: c.primaryContainer, child: Icon(Icons.music_note_rounded, color: c.primary, size: size * .5));
    return ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox(width: size, height: size, child: url.isEmpty ? blank : CachedNetworkImage(imageUrl: url, fit: BoxFit.cover, memCacheWidth: 200, placeholder: (_, __) => blank, errorWidget: (_, __, ___) => blank)));
  }
}

class _Picker extends StatefulWidget {
  const _Picker({this.current});
  final MusicTrack? current;
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  final _query = TextEditingController(), _player = SongPlayer();
  Timer? _wait;
  List<MusicTrack> _own = MusicService.builtIn, _recent = const [], _found = const [];
  bool _loading = false, _more = false;
  int _page = 1, _gen = 0;
  String _playing = '', _error = '', _mood = '';
  MusicTrack? _cut;
  int _start = 0;

  String get _term => _query.text.trim().isNotEmpty ? _query.text.trim() : MusicService.moods[_mood] ?? '';

  @override
  void initState() {
    super.initState();
    _home();
    final now = widget.current;
    if (now != null) {
      _cut = now;
      _start = now.start;
      _playing = now.id;
      _player.play(now.audioUrl, start: now.start);
    }
  }

  @override
  void dispose() {
    _wait?.cancel();
    _query.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<void> _home() async {
    final (featured, recent) = await (MusicService.instance.featured().catchError((_) => const <MusicTrack>[]), MusicService.instance.recent()).wait;
    if (mounted) {
      setState(() {
        _own = [...featured, ...MusicService.builtIn];
        _recent = recent;
      });
    }
  }

  Future<void> _search({bool more = false}) async {
    final term = _term, gen = ++_gen;
    if (term.isEmpty) return setState(() => (_found = const [], _loading = false, _error = '', _more = false));
    setState(() {
      _loading = true;
      _error = '';
      if (!more) _found = const [];
    });
    try {
      final r = await MusicService.instance.archive(term, page: more ? _page + 1 : 1);
      if (!mounted || gen != _gen) return;
      setState(() {
        _page = more ? _page + 1 : 1;
        _found = more ? [..._found, ...r.tracks] : r.tracks;
        _more = r.more;
      });
    } catch (e) {
      if (mounted && gen == _gen) setState(() => _error = e is MusicBusy ? 'Şarkı arşivi şu an yoğun. Birazdan tekrar dene.' : 'Şarkılar yüklenemedi. Bağlantını kontrol et.');
    } finally {
      if (mounted && gen == _gen) setState(() => _loading = false);
    }
  }

  Future<void> _preview(MusicTrack t) async {
    if (_playing == t.id) {
      _player.stop();
      return setState(() => _playing = '');
    }
    _player.stop();
    setState(() => _playing = t.id);
    if (!await _player.play(t.audioUrl) && mounted && _playing == t.id) {
      setState(() => _playing = '');
      showMessage(context, 'Bu şarkı açılamadı. Başka birini dene.');
    }
  }

  void _choose(MusicTrack t) {
    FocusScope.of(context).unfocus();
    if ((t.durationSeconds ?? 0) <= 20) return _done(t);
    setState(() {
      _cut = t;
      _start = 0;
      _playing = t.id;
    });
    _player.stop();
    _player.play(t.audioUrl);
  }

  void _toList() {
    _player.stop();
    setState(() {
      _cut = null;
      _playing = '';
    });
  }

  void _done(MusicTrack t) {
    _player.stop();
    MusicService.instance.remember(t);
    Navigator.pop(context, t);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SizedBox(height: MediaQuery.sizeOf(context).height * .86, child: _cut == null ? _list() : _trim(_cut!)),
      );

  Widget _list() {
    final c = Theme.of(context).colorScheme, home = _term.isEmpty;
    return Column(children: [
      Text('Şarkı ekle', style: Theme.of(context).textTheme.titleLarge),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: TextField(
          controller: _query,
          textInputAction: TextInputAction.search,
          onChanged: (_) {
            _wait?.cancel();
            _wait = Timer(const Duration(milliseconds: 600), _search);
            setState(() {});
          },
          onSubmitted: (_) {
            _wait?.cancel();
            _search();
          },
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search_rounded),
            hintText: 'Şarkı ya da sanatçı',
            suffixIcon: _query.text.isEmpty ? null : IconButton(tooltip: 'Temizle', onPressed: () => setState(() { _query.clear(); _search(); }), icon: const Icon(Icons.close_rounded)),
          ),
        ),
      ),
      SizedBox(
        height: 52,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
          for (final m in MusicService.moods.keys)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: ChoiceChip(
                label: Text(m),
                selected: _mood == m && _query.text.isEmpty,
                labelStyle: TextStyle(color: _mood == m && _query.text.isEmpty ? c.onPrimary : null),
                onSelected: (_) {
                  _query.clear();
                  _mood = _mood == m ? '' : m;
                  _search();
                },
              ),
            ),
        ]),
      ),
      if (_loading) const LinearProgressIndicator(minHeight: 2),
      Expanded(
        child: ListView(padding: const EdgeInsets.only(bottom: 20), children: [
          if (home && _recent.isNotEmpty) ...[const SectionTitle('Son kullandıkların'), for (final t in _recent) _tile(t)],
          if (home) ...[const SectionTitle('Öne çıkanlar'), for (final t in _own) _tile(t)],
          if (home) const Padding(padding: EdgeInsets.fromLTRB(16, 14, 16, 0), child: Text('Arşivdeki şarkılar açık lisanslıdır, sanatçının adı paylaşımda görünür. Radyoda duyduğun bilinen şarkılar telif nedeniyle bulunmaz.')),
          if (!home) for (final t in _found) _tile(t),
          if (_error.isNotEmpty) EmptyNote(text: _error, action: 'Tekrar dene', onAction: _search),
          if (!home && !_loading && _error.isEmpty && _found.isEmpty) const EmptyNote(text: 'Bu adda bir şarkı bulunamadı. Bir tür seç ya da farklı yaz.'),
          if (!home && _more && !_loading && _error.isEmpty) Padding(padding: const EdgeInsets.all(16), child: OutlinedButton(onPressed: () => _search(more: true), child: const Text('Daha fazla'))),
        ]),
      ),
    ]);
  }

  Widget _tile(MusicTrack t) => ListTile(
        leading: _Cover(t.coverUrl, 50),
        title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text([t.artist, if (t.durationSeconds != null) songClock(t.durationSeconds!)].join(', '), maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: IconButton(tooltip: _playing == t.id ? 'Durdur' : 'Dinle', onPressed: () => _preview(t), icon: Icon(_playing == t.id ? Icons.stop_circle_outlined : Icons.play_circle_outline_rounded, size: 32)),
        onTap: () => _choose(t),
      );

  /// Şarkının neresinden başlayacağı.
  Widget _trim(MusicTrack t) {
    final th = Theme.of(context).textTheme, total = t.durationSeconds ?? 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(children: [
        Row(children: [
          IconButton(
            tooltip: 'Listeye dön',
            onPressed: _toList,
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 21),
          ),
          Expanded(child: Text('Başlangıcı seç', textAlign: TextAlign.center, style: th.titleLarge)),
          const SizedBox(width: 48),
        ]),
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              child: Column(children: [
                _Cover(t.coverUrl, 190),
                const SizedBox(height: 18),
                Text(t.title, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: th.headlineSmall),
                Text(t.artist, textAlign: TextAlign.center, style: th.bodyLarge),
                if (t.licenseLabel.isNotEmpty) Text(t.licenseLabel, style: th.bodySmall),
                const SizedBox(height: 20),
                if (total > 20) ...[
                Text('Başlangıç ${songClock(_start)}', style: th.titleMedium),
                Slider(
                  value: _start.toDouble().clamp(0, total - 15),
                  max: (total - 15).toDouble(),
                  label: songClock(_start),
                  semanticFormatterCallback: (v) => songClock(v.round()),
                  onChanged: (v) => setState(() => _start = v.round()),
                  onChangeEnd: (v) => _player.play(t.audioUrl, start: v.round()),
                ),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 22), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('0:00', style: th.bodySmall), Text(songClock(total), style: th.bodySmall)])),
                ],
              ]),
            ),
          ),
        ),
        SizedBox(width: double.infinity, child: FilledButton(onPressed: () => _done(t.from(_start)), child: Text(widget.current == null ? 'Bu şarkıyı ekle' : 'Kaydet'))),
        if (widget.current != null) ...[
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: _toList, child: const FittedBox(child: Text('Şarkıyı değiştir')))),
            const SizedBox(width: 10),
            Expanded(child: OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error), onPressed: () => Navigator.pop(context, MusicTrack.none), child: const FittedBox(child: Text('Kaldır')))),
          ]),
        ],
      ]),
    );
  }
}
