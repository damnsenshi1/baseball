import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sport_hub/features/games/arena/arena_game.dart';
import 'package:sport_hub/features/games/arena/arena_screen.dart';

/// Oyun kapaklarını üretir: KAPAK=klasör flutter test test/kapak_uret_test.dart
void main() {
  final klasor = Platform.environment['KAPAK'] ?? '';
  testWidgets('kapaklar', skip: klasor.isEmpty, (t) async => t.runAsync(() async {
        await (FontLoader('BarlowCondensed')..addFont(rootBundle.load('assets/fonts/BarlowCondensed-Bold.ttf'))).load();
        for (final a in Arena.values) {
          final wide = a == Arena.frikik, size = wide ? const Size(1080, 630) : const Size(540, 740);
          const full = Size(360, 700);
          final r = ui.PictureRecorder(), c = Canvas(r), k = size.width / full.width * (wide ? 1.25 : 1.3);
          final top = switch (a) { Arena.basket => .2, Arena.beyzbol => .28, Arena.kaleci => .26, _ => wide ? .27 : .22 };
          c.scale(k);
          c.translate(-(full.width - size.width / k) * (a == Arena.beyzbol ? .3 : .5), -full.height * top);
          (createGame(a, 5)
                ..size = full
                ..cover = true)
              .draw(c, full);
          final im = await r.endRecording().toImage(size.width.toInt(), size.height.toInt());
          File('$klasor/${a.name}.png').writeAsBytesSync((await im.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
        }
      }));
}
