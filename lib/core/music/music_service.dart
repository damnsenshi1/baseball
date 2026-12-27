import 'package:supabase_flutter/supabase_flutter.dart';

class MusicTrack {
  const MusicTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.audioUrl,
    this.coverUrl = '',
    this.provider = 'BASEBALL',
    this.licenseLabel = '',
    this.durationSeconds,
  });

  final String id;
  final String title;
  final String artist;
  final String audioUrl;
  final String coverUrl;
  final String provider;
  final String licenseLabel;
  final int? durationSeconds;

  String get label => artist.trim().isEmpty ? title : '$title • $artist';
}

class MusicService {
  MusicService._();
  static final MusicService instance = MusicService._();
  final SupabaseClient _client = Supabase.instance.client;

  static const builtIn = <MusicTrack>[
    MusicTrack(id:'builtin_stadium_pulse',title:'Stadium Pulse',artist:'BASEBALL Beats',audioUrl:'asset://audio/stadium_pulse.wav',provider:'BASEBALL',licenseLabel:'Uygulama içi orijinal',durationSeconds:8),
    MusicTrack(id:'builtin_night_run',title:'Night Run',artist:'BASEBALL Beats',audioUrl:'asset://audio/night_run.wav',provider:'BASEBALL',licenseLabel:'Uygulama içi orijinal',durationSeconds:8),
    MusicTrack(id:'builtin_matchday_drive',title:'Matchday Drive',artist:'BASEBALL Beats',audioUrl:'asset://audio/matchday_drive.wav',provider:'BASEBALL',licenseLabel:'Uygulama içi orijinal',durationSeconds:8),
    MusicTrack(id:'builtin_victory_loop',title:'Victory Loop',artist:'BASEBALL Beats',audioUrl:'asset://audio/victory_loop.wav',provider:'BASEBALL',licenseLabel:'Uygulama içi orijinal',durationSeconds:8),
  ];

  Future<List<MusicTrack>> search(String query) async {
    final q = query.trim().toLowerCase();
    final local = builtIn.where((t)=>q.isEmpty || '${t.title} ${t.artist}'.toLowerCase().contains(q)).toList();
    try {
      dynamic builder = _client
          .from('music_tracks')
          .select('id,title,artist,audio_url,cover_url,provider,license_label,duration_seconds')
          .eq('active', true);
      if (q.isNotEmpty) builder = builder.or('title.ilike.%$q%,artist.ilike.%$q%');
      final rows = await builder.order('created_at', ascending: false).limit(40);
      final remote = List<Map<String, dynamic>>.from(rows as List).map((x) => MusicTrack(
        id: x['id'].toString(),
        title: (x['title'] ?? 'Ses').toString(),
        artist: (x['artist'] ?? '').toString(),
        audioUrl: (x['audio_url'] ?? '').toString(),
        coverUrl: (x['cover_url'] ?? '').toString(),
        provider: (x['provider'] ?? 'BASEBALL').toString(),
        licenseLabel: (x['license_label'] ?? '').toString(),
        durationSeconds: (x['duration_seconds'] as num?)?.toInt(),
      )).where((x) => x.audioUrl.isNotEmpty).toList();
      return [...local, ...remote];
    } catch (_) {
      return local;
    }
  }
}
