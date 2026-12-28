import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sport_hub/features/games/arena/arena_game.dart';
import 'package:sport_hub/features/games/arena/arena_screen.dart';

/// Oyunları telefonun çizim motoruyla (Impeller) çizer. `--enable-impeller` ile
/// çalıştırılır; çıktıda "ImpellerValidation" geçerse sahne telefonu çökertir.
void main() {
  testWidgets('oyunlar telefon motorunda çizilir', timeout: const Timeout(Duration(minutes: 5)), (t) async => t.runAsync(() async {
        for (final a in Arena.values) {
          final g = createGame(a, 3)..size = const Size(393, 830);
          final w = Stopwatch()..start();
          for (var i = 0; i < 24; i++) {
            for (var k = 0; k < 9; k++) {
              g.tick(1 / 60);
            }
            if (i == 4) {
              g.down(const Offset(190, 600));
              g.move(const Offset(196, 520), .03);
              g.up(const Offset(205, 420), .07);
            }
            final r = ui.PictureRecorder();
            g.draw(Canvas(r)..scale(2.75), g.size);
            final p = r.endRecording(), im = await p.toImage(1080, 2280);
            await im.toByteData();
            im.dispose();
            p.dispose();
          }
          final ms = w.elapsedMilliseconds / 24;
          debugPrint('motor ${a.name}: ${ms.round()} ms');
          g.dispose();
        }
      }));
}
