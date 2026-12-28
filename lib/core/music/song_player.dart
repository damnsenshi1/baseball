import 'dart:async';

import 'package:audioplayers/audioplayers.dart';

/// Şarkıyı seçilen saniyeden çalar, bitince aynı yerden sürdürür.
class SongPlayer {
  AudioPlayer? _p;
  StreamSubscription<void>? _end;
  int _gen = 0;
  double _volume = 1;
  bool get ready => _p != null;

  /// Açılamazsa false döner.
  Future<bool> play(String url, {int start = 0}) async {
    final gen = ++_gen;
    try {
      final p = _p ??= AudioPlayer();
      final from = Duration(seconds: start);
      _end ??= p.onPlayerComplete.listen((_) {
        final f = _from;
        p.seek(f).then((_) => p.resume()).catchError((_) {});
      });
      _from = from;
      await p.setReleaseMode(ReleaseMode.stop);
      await p.setVolume(_volume);
      if (gen != _gen) return true;
      await p.play(url.startsWith('asset://') ? AssetSource(url.substring(8)) : UrlSource(url), position: start == 0 ? null : from).timeout(const Duration(seconds: 20));
      // Yüklenirken durdurulduysa geç gelen ses kesilir.
      if (gen != _gen) await p.stop();
      return true;
    } catch (_) {
      return false;
    }
  }

  Duration _from = Duration.zero;
  Stream<Duration>? get position => _p?.onPositionChanged;
  void volume(double v) {
    _volume = v;
    _p?.setVolume(v).catchError((_) {});
  }

  void pause() => _p?.pause().catchError((_) {});
  void resume() => _p?.resume().catchError((_) {});
  void stop() {
    _gen++;
    _p?.stop().catchError((_) {});
  }

  void dispose() {
    _gen++;
    _end?.cancel();
    _p?.dispose().catchError((_) {});
    _p = null;
  }
}
