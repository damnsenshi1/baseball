import 'dart:async';

import 'package:audioplayers_platform_interface/audioplayers_platform_interface.dart';

/// Denemelerde gerçek ses oynatıcının yerine geçer; çalınan adresi ve konumu kaydeder.
class SahteSes implements AudioplayersPlatformInterface {
  static String adres = '';
  static Duration konum = Duration.zero;
  static final _calan = <String>{};

  /// Herhangi bir oynatıcı çalıyor mu (seçim ekranı ve hikâye ayrı oynatıcı kullanır).
  static bool get caliyor => _calan.isNotEmpty;
  final _olay = <String, StreamController<AudioEvent>>{};
  StreamController<AudioEvent> _k(String id) => _olay[id] ??= StreamController.broadcast();

  @override
  Stream<AudioEvent> getEventStream(String playerId) => _k(playerId).stream;
  @override
  Future<void> setSourceUrl(String playerId, String url, {bool? isLocal, String? mimeType}) async {
    adres = url;
    konum = Duration.zero;
    Timer.run(() => _k(playerId).add(const AudioEvent(eventType: AudioEventType.prepared, isPrepared: true)));
  }

  @override
  Future<void> seek(String playerId, Duration position) async {
    konum = position;
    Timer.run(() => _k(playerId).add(const AudioEvent(eventType: AudioEventType.seekComplete)));
  }

  @override
  Future<void> resume(String playerId) async => _calan.add(playerId);
  @override
  Future<void> pause(String playerId) async => _calan.remove(playerId);
  @override
  Future<void> stop(String playerId) async => _calan.remove(playerId);
  @override
  Future<void> dispose(String playerId) async => _calan.remove(playerId);
  @override
  Future<void> release(String playerId) async => _calan.remove(playerId);
  @override
  Future<int?> getDuration(String playerId) async => 180000;
  @override
  Future<int?> getCurrentPosition(String playerId) async => konum.inMilliseconds;
  @override
  dynamic noSuchMethod(Invocation i) => Future<void>.value();
}

class SahteGenelSes implements GlobalAudioplayersPlatformInterface {
  @override
  Stream<GlobalAudioEvent> getGlobalEventStream() => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation i) => Future<void>.value();
}
