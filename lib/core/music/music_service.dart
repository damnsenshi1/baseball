import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../session/user_prefs.dart';

class MusicTrack {
  const MusicTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.audioUrl,
    this.coverUrl = '',
    this.provider = 'BASEBALL',
    this.licenseLabel = '',
    this.licenseUrl = '',
    this.sourceUrl = '',
    this.durationSeconds,
    this.start = 0,
  });

  /// Seçim ekranında "şarkıyı kaldır" cevabı.
  static const none = MusicTrack(id: 'kaldir', title: '', artist: '', audioUrl: '');

  final String id, title, artist, audioUrl, coverUrl, provider, licenseLabel, licenseUrl, sourceUrl;
  final int? durationSeconds;

  /// Paylaşımda çalmaya başlayacağı saniye.
  final int start;

  String get label => artist.trim().isEmpty ? title : '$title, $artist';

  MusicTrack from(int start) => MusicTrack(id: id, title: title, artist: artist, audioUrl: audioUrl, coverUrl: coverUrl, provider: provider, licenseLabel: licenseLabel, licenseUrl: licenseUrl, sourceUrl: sourceUrl, durationSeconds: durationSeconds, start: start);

  /// İçerikle saklanan ek bilgiler; lisans gereği sanatçı ve kaynak hep yanında durur.
  Map<String, dynamic> get meta => {
        'start': start, 'artist': artist, 'license': licenseLabel,
        if (licenseUrl.isNotEmpty) 'license_url': licenseUrl,
        if (sourceUrl.isNotEmpty) 'link': sourceUrl,
        if (coverUrl.isNotEmpty) 'cover': coverUrl,
        if (durationSeconds != null) 'seconds': durationSeconds, //
      };

  static MusicTrack? read(Object? url, Object? title, Object? meta, {Object? artist}) {
    final u = '${url ?? ''}'.trim();
    if (u.isEmpty) return null;
    final m = meta is Map ? meta : const {};
    String s(String k) => '${m[k] ?? ''}'.trim();
    return MusicTrack(id: u, title: '${title ?? ''}'.trim(), artist: s('artist').isNotEmpty ? s('artist') : '${artist ?? ''}'.trim(), audioUrl: u, coverUrl: s('cover'), licenseLabel: s('license'), licenseUrl: s('license_url'), sourceUrl: s('link'), durationSeconds: (m['seconds'] as num?)?.toInt(), start: (m['start'] as num?)?.toInt() ?? 0);
  }
}

class MusicService {
  MusicService._();
  static final MusicService instance = MusicService._();
  final SupabaseClient _client = Supabase.instance.client;

  /// Denemelerde değiştirilir.
  static Future<http.Response> Function(Uri, {Map<String, String>? headers}) fetch = http.get;

  static const builtIn = <MusicTrack>[
    MusicTrack(id: 'builtin_stadium_pulse', title: 'Stadyum Nabzı', artist: 'BASEBALL', audioUrl: 'asset://audio/stadium_pulse.wav', licenseLabel: 'Uygulamanın kendi sesi', durationSeconds: 8),
    MusicTrack(id: 'builtin_night_run', title: 'Gece Koşusu', artist: 'BASEBALL', audioUrl: 'asset://audio/night_run.wav', licenseLabel: 'Uygulamanın kendi sesi', durationSeconds: 8),
    MusicTrack(id: 'builtin_matchday_drive', title: 'Maç Günü', artist: 'BASEBALL', audioUrl: 'asset://audio/matchday_drive.wav', licenseLabel: 'Uygulamanın kendi sesi', durationSeconds: 8),
    MusicTrack(id: 'builtin_victory_loop', title: 'Zafer', artist: 'BASEBALL', audioUrl: 'asset://audio/victory_loop.wav', licenseLabel: 'Uygulamanın kendi sesi', durationSeconds: 8),
  ];

  /// Türe göre raflar; arşiv İngilizce etiketli olduğundan karşılığıyla aranır.
  static const moods = {'Rock': 'rock', 'Pop': 'pop', 'Hip hop': 'hip hop', 'Elektronik': 'electronic', 'Coşkulu': 'energetic', 'Akustik': 'acoustic', 'Sakin': 'chill', 'Epik': 'epic', 'Türk': 'turkish'};

  /// Yönetimin öne çıkardıkları.
  Future<List<MusicTrack>> featured() async {
    final rows = await _client.from('music_tracks').select('id,title,artist,audio_url,cover_url,provider,license_label,source_url,duration_seconds').eq('active', true).order('created_at', ascending: false).limit(40);
    return [
      for (final x in rows)
        if ('${x['audio_url'] ?? ''}'.isNotEmpty)
          MusicTrack(id: '${x['audio_url']}', title: '${x['title'] ?? 'Ses'}', artist: '${x['artist'] ?? ''}', audioUrl: '${x['audio_url']}', coverUrl: '${x['cover_url'] ?? ''}', provider: '${x['provider'] ?? ''}', licenseLabel: '${x['license_label'] ?? ''}', sourceUrl: '${x['source_url'] ?? ''}', durationSeconds: (x['duration_seconds'] as num?)?.toInt()),
    ];
  }

  /// Açık lisanslı şarkı arşivi. Yalnızca ticari kullanıma ve videoya eklemeye izin
  /// veren lisanslar istenir: CC BY, CC0 ve kamu malı.
  Future<({List<MusicTrack> tracks, bool more})> archive(String query, {int page = 1}) async {
    Uri at(bool category) => Uri.https('api.openverse.org', '/v1/audio/', {'q': query, 'license': 'by,cc0,pdm', if (category) 'category': 'music', 'page_size': '20', 'page': '$page'});
    const headers = {'User-Agent': 'BASEBALL/1.8 (https://senshilabs.com.tr)', 'Accept': 'application/json'};
    var r = await fetch(at(true), headers: headers).timeout(const Duration(seconds: 15));
    if (r.statusCode == 400) r = await fetch(at(false), headers: headers).timeout(const Duration(seconds: 15));
    if (r.statusCode == 404 && page > 1) return (tracks: const <MusicTrack>[], more: false);
    if (r.statusCode == 429) throw const MusicBusy();
    if (r.statusCode != 200) throw Exception('Şarkı arşivi ${r.statusCode}');
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map;
    final seen = <String>{}, out = <MusicTrack>[];
    for (final x in (j['results'] as List?) ?? const []) {
      final t = parse(x as Map);
      if (t != null && seen.add(t.label.toLowerCase())) out.add(t);
    }
    if (out.isNotEmpty) {
      try {
        final blocked = {for (final u in await _client.rpc('blocked_songs', params: {'p_urls': [for (final t in out) t.audioUrl]}) as List) '$u'};
        out.removeWhere((t) => blocked.contains(t.audioUrl));
      } catch (_) {
        // Kapalı şarkıyı paylaşırken sunucu yine geri çevirir.
      }
    }
    return (tracks: out, more: page < ((j['page_count'] as num?)?.toInt() ?? 1));
  }

  static MusicTrack? parse(Map x) {
    String s(String k) => '${x[k] ?? ''}'.trim();
    final url = s('url').replaceFirst(RegExp('^http://'), 'https://'), license = s('license'), ms = (x['duration'] as num?)?.toInt() ?? 0, type = s('filetype').toLowerCase();
    final label = switch (license) { 'by' => 'CC BY ${s('license_version')}'.trim(), 'cc0' => 'CC0', 'pdm' => 'Kamu malı', _ => '' };
    // Çok kısa sesler şarkı değildir; bu türler telefonda çalmaz ya da çok büyüktür.
    if (url.isEmpty || label.isEmpty || s('title').isEmpty || x['mature'] == true || (ms > 0 && ms < 20000) || const {'mid', 'midi', 'flac', 'wav', 'aiff', 'aif'}.contains(type)) return null;
    return MusicTrack(id: url, title: s('title').replaceAll(RegExp(r'\.(mp3|ogg|oga|wav)$', caseSensitive: false), ''), artist: s('creator').isEmpty ? 'Bilinmeyen sanatçı' : s('creator'), audioUrl: url, coverUrl: s('thumbnail'), provider: s('source'), licenseLabel: label, licenseUrl: s('license_url'), sourceUrl: s('foreign_landing_url'), durationSeconds: ms > 0 ? ms ~/ 1000 : null);
  }

  static const _key = 'son_sarkilar';
  Future<List<MusicTrack>> recent() async {
    try {
      return [for (final v in await UserPrefs.getStringList(_key) ?? const <String>[]) if (jsonDecode(v) case final Map m) ?MusicTrack.read(m['url'], m['title'], m)];
    } catch (_) {
      return const [];
    }
  }

  Future<void> remember(MusicTrack t) async {
    if (t.audioUrl.startsWith('asset://')) return;
    try {
      final old = await UserPrefs.getStringList(_key) ?? const <String>[];
      await UserPrefs.setStringList(_key, [jsonEncode({...t.from(0).meta, 'url': t.audioUrl, 'title': t.title}), for (final v in old) if ((jsonDecode(v) as Map)['url'] != t.audioUrl) v].take(12).toList());
    } catch (_) {
      // Son kullanılanlar yalnızca kolaylıktır.
    }
  }
}

/// Arşiv kısa süreliğine istek almıyor.
class MusicBusy implements Exception {
  const MusicBusy();
}
