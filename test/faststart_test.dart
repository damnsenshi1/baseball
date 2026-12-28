import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sport_hub/core/media/faststart.dart';

String _md5(String p) => (Process.runSync('ffmpeg', ['-v', 'error', '-i', p, '-f', 'md5', '-']).stdout as String).trim();
int _at(File f, String s) => String.fromCharCodes(f.readAsBytesSync()).indexOf(s);

void main() {
  final yok = Process.runSync('which', ['ffmpeg']).exitCode != 0;
  test('video dizini başa taşınır, görüntü ve ses değişmez', () async {
    final d = Directory.systemTemp.createTempSync('hizli');
    final g = '${d.path}/g.mp4';
    Process.runSync('ffmpeg', ['-v', 'error', '-f', 'lavfi', '-i', 'testsrc=s=180x320:d=4', '-f', 'lavfi', '-i', 'sine=d=4', '-shortest', '-pix_fmt', 'yuv420p', '-movflags', '-faststart', g]);
    final a = File(g);
    expect(_at(a, 'moov') > _at(a, 'mdat'), isTrue);
    final b = await faststart(a, '${d.path}/c.mp4');
    expect(b.path, isNot(a.path));
    expect(_at(b, 'moov') < _at(b, 'mdat'), isTrue);
    expect(b.lengthSync(), a.lengthSync());
    expect(_md5(b.path), _md5(a.path));
    // Zaten baştaysa ve bozuk dosyada dokunulmaz.
    expect((await faststart(b, '${d.path}/e.mp4')).path, b.path);
    final bozuk = File('${d.path}/x.mp4')..writeAsStringSync('video değil');
    expect((await faststart(bozuk, '${d.path}/y.mp4')).path, bozuk.path);
    d.deleteSync(recursive: true);
  }, skip: yok ? 'ffmpeg yok' : false);
}
