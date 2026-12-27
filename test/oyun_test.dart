import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sport_hub/features/games/arena/arena_game.dart';
import 'package:sport_hub/features/games/arena/baseball_game.dart';
import 'package:sport_hub/features/games/arena/basket_game.dart';
import 'package:sport_hub/features/games/arena/penalty_game.dart';

/// Oyunu telefon karesi hızında yürütür, her adımda çizer. Dönen: geçen süre.
double oyna(ArenaGame g, void Function(int kare) hamle, {double sinir = 400}) {
  g.size = const Size(360, 760);
  var t = 0.0;
  for (var i = 0; !g.over && t < sinir; i++) {
    hamle(i);
    g.tick(1 / 60);
    if (i % 6 == 0) {
      final r = ui.PictureRecorder();
      g.draw(Canvas(r), const Size(360, 760));
      r.endRecording().dispose();
    }
    t += 1 / 60;
  }
  return t;
}

void main() {
  test('penaltı: köşeye iyi vuran kazanır, orta vuran kurtarılır, üç kaçırışta biter', () {
    int tur(Offset Function(Random) hiz, int tohum) {
      final g = PenaltyGame(tohum), r = Random(tohum);
      final sure = oyna(g, (i) {
        if (i % 130 == 30) g.shoot(hiz(r), 0);
      });
      expect(g.over, isTrue);
      expect(g.misses, 3);
      // Sunucu, gol başına en az 1,2 saniye ister.
      expect(sure, greaterThanOrEqualTo(g.score * 1.2));
      return g.score;
    }

    final iyi = [for (var i = 0; i < 40; i++) tur((r) => Offset((r.nextBool() ? 1 : -1) * 560.0, -1500), i)];
    final orta = [for (var i = 0; i < 40; i++) tur((r) => const Offset(0, -900), i)];
    final sert = tur((_) => const Offset(0, -4000), 1);
    double ort(List<int> x) => x.reduce((a, b) => a + b) / x.length;
    debugPrint('penaltı köşe ${ort(iyi)}, orta ${ort(orta)}');
    expect(ort(iyi), inInclusiveRange(4, 40));
    expect(ort(iyi), greaterThan(ort(orta)));
    expect(sert, 0);
  });

  test('beyzbol: zamanlama puanı belirler, 12 atışta biter', () {
    int tur(double sapma, int tohum) {
      final g = BaseballGame(tohum);
      final sure = oyna(g, (_) => g.testSwingAt(sapma));
      expect(g.over, isTrue);
      expect(g.pitches, 12);
      expect(sure, greaterThanOrEqualTo(g.score * .4));
      return g.score;
    }

    final tam = tur(0, 1), idare = tur(.08, 1);
    debugPrint('beyzbol tam $tam, idare $idare');
    expect(tam, inInclusiveRange(20, 48));
    expect(idare, inInclusiveRange(8, 24));
    expect(tur(.3, 1), 0);
  });

  test('basket: düzgün atış girer, 45 saniyede biter', () {
    final g = BasketGame(2);
    final sure = oyna(g, (i) {
      if (i % 40 == 35) g.shoot(g.testAim());
    });
    debugPrint('basket ${g.score}');
    expect(sure, inInclusiveRange(45, 48));
    expect(g.score, inInclusiveRange(20, 150));
    final kotu = BasketGame(2);
    oyna(kotu, (i) {
      if (i % 40 == 35) kotu.shoot(const Offset(900, -900));
    });
    expect(kotu.score, 0);
  });
}
