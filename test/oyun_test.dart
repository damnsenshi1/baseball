import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sport_hub/features/games/arena/arena_game.dart';
import 'package:sport_hub/features/games/arena/baseball_game.dart';
import 'package:sport_hub/features/games/arena/basket_game.dart';
import 'package:sport_hub/features/games/arena/freekick_game.dart';
import 'package:sport_hub/features/games/arena/keeper_game.dart';
import 'package:sport_hub/features/games/arena/kick_game.dart';
import 'package:sport_hub/features/games/arena/penalty_game.dart';
import 'package:sport_hub/features/games/arena/scene/scene3d.dart';

/// Oyunu telefon karesi hızında yürütür. Dönen: geçen süre. [ciz] ise ara ara çizer.
double oyna(ArenaGame g, void Function(int kare) hamle, {double sinir = 400, bool ciz = false}) {
  g.size = const Size(360, 760);
  var t = 0.0;
  for (var i = 0; !g.over && t < sinir; i++) {
    hamle(i);
    g.tick(1 / 60);
    if (ciz && i % 7 == 0) {
      final r = ui.PictureRecorder();
      g.draw(Canvas(r), const Size(360, 760));
      r.endRecording().dispose();
    }
    t += 1 / 60;
  }
  return t;
}

double gauss(Random r) => sqrt(-2 * log(1 - r.nextDouble())) * cos(2 * pi * r.nextDouble());
double ort(List<int> x) => x.reduce((a, b) => a + b) / x.length;

/// Köşeye nişan alan ama elinin ayarı [pay] kadar şaşan oyuncu.
final sonuc = <String, int>{};

int kaleyeVur(KickGame Function() yeni, double pay, int tohum, {bool falso = false, bool ciz = false}) {
  final g = yeni(), r = Random(tohum);
  var bekle = 0;
  final sure = oyna(g, ciz: ciz, (_) {
    bekle = g.phase == KickPhase.aim ? bekle + 1 : 0;
    if (bekle < 25) return;
    final hedef = g.target ?? V3((g.keeperX.abs() > .1 ? -g.keeperX.sign : (r.nextBool() ? 1 : -1)) * (pay < .6 ? 3.2 : 2.75), pay < .6 ? 1.75 : 1.5, 0);
    final to = V3(hedef.x + gauss(r) * .62 * pay, max(.11, hedef.y + gauss(r) * .48 * pay), 0);
    g.shootAt(to, ((to.y - .11) / 2.7).clamp(0, 1.2).toDouble(), falso ? hedef.x.sign * .6 : 0);
    sonuc.update('${g.runtimeType}${g.level} ${g.path!.end.name}', (v) => v + 1, ifAbsent: () => 1);
  });
  expect(g.over, isTrue);
  // Sunucu, zorluk katsayısı düşülünce gol başına en az 1,2 saniye ister.
  expect(sure, greaterThanOrEqualTo(g.score / g.level * 1.2));
  return g.score;
}

void main() {
  test('penaltı: zorluk arttıkça gol azalır, iyi vuran kazanır', () {
    final gol = [for (var l = 1; l <= 3; l++) ort([for (var i = 0; i < 150; i++) kaleyeVur(() => PenaltyGame(i, l), 1, i)]) / l];
    final usta = [for (var l = 1; l <= 3; l++) ort([for (var i = 0; i < 100; i++) kaleyeVur(() => PenaltyGame(i, l), .45, i)]) / l];
    debugPrint('oran penaltı acemi $gol usta $usta');
    debugPrint('oran $sonuc');
    expect(gol[0], inInclusiveRange(5, 16));
    expect(gol[1], inInclusiveRange(2.4, 7));
    expect(gol[2], inInclusiveRange(1, 4));
    expect(usta[2], greaterThan(gol[2] * 1.3));
    // Ortaya vuran zorda neredeyse hiç atamaz.
    final orta = ort([for (var i = 0; i < 60; i++) () {
      final g = PenaltyGame(i, 3);
      oyna(g, (_) => g.phase == KickPhase.aim ? g.shootAt(const V3(0, .9, 0), .35, 0) : null);
      return g.score;
    }()]);
    debugPrint('oran orta zor $orta');
    expect(orta / 3, lessThan(1));
  });

  test('penaltı: parmağın gösterdiği yere gider', () {
    final g = PenaltyGame(1, 1)..size = const Size(360, 760);
    g.shoot(const Offset(1000, -1400), 0);
    expect(g.path!.to.x, greaterThan(1));
    g.path = null;
    g.phase = KickPhase.aim;
    g.shoot(const Offset(-1000, -1400), 0);
    expect(g.path!.to.x, lessThan(-1));
    g.path = null;
    g.phase = KickPhase.aim;
    g.shoot(const Offset(0, -4000), 0);
    expect(g.path!.end, KickEnd.wide);
  });

  test('frikik: sekiz vuruş, baraj düz ve alçak topu keser, falso işe yarar', () {
    final gol = [for (var l = 1; l <= 3; l++) ort([for (var i = 0; i < 150; i++) kaleyeVur(() => FreekickGame(i, l), 1, i, falso: true)]) / l];
    final usta = [for (var l = 1; l <= 3; l++) ort([for (var i = 0; i < 100; i++) kaleyeVur(() => FreekickGame(i, l), .45, i, falso: true)]) / l];
    debugPrint('oran frikik acemi $gol usta $usta');
    debugPrint('oran $sonuc');
    expect(gol[0], inInclusiveRange(2.5, 8));
    expect(gol[2], inInclusiveRange(.5, 4));
    expect(gol[0], greaterThan(gol[2]));
    var baraj = 0;
    for (var i = 0; i < 40; i++) {
      final g = FreekickGame(i, 2)..size = const Size(360, 760);
      final kenar = -g.keeperX.sign;
      g.shootAt(V3(kenar * 1.75, .3, 0), .9, 0);
      if (g.path!.end == KickEnd.wall) baraj++;
    }
    debugPrint('oran baraj $baraj/40');
    expect(baraj, greaterThan(34));
  });

  test('parmak sağa kavis çizerse top sağdan dolanır', () {
    final f = Flick()..begin(const Offset(100, 600));
    for (final (i, o) in const [Offset(140, 520), Offset(160, 440), Offset(140, 360), Offset(100, 280)].indexed) {
      f.add(o, i * .03 + .03);
    }
    expect(f.bend(), greaterThan(.3));
    final g = FreekickGame(1, 1)..size = const Size(360, 760);
    g.shootAt(V3.zero.withY(1.5), .4, f.bend());
    final orta = g.path!.flight(g.path!.time / 2), duz = V3.lerp(g.path!.from, g.path!.to, .5);
    expect(orta.x, greaterThan(duz.x + .5));
  });

  test('kaleci: yetişen kurtarır, üç golde biter, hızlanır', () {
    int tur(int l, double hata, int tohum) {
      final g = KeeperGame(tohum, l), r = Random(tohum);
      var yon = 1.0;
      final sure = oyna(g, sinir: 90, (i) {
        if (i % 40 == 0) yon = gauss(r);
        g.testReach(yon * hata);
      });
      if (g.over) {
        expect(g.conceded, 3);
      }
      expect(sure, greaterThanOrEqualTo(g.score / l * 1.2));
      return g.score;
    }

    final x = [for (var l = 1; l <= 3; l++) ort([for (var i = 0; i < 30; i++) tur(l, .22, i)]) / l];
    debugPrint('oran kaleci $x');
    expect(x[0], greaterThan(x[2]));
    expect(tur(2, 9, 1), 0);
  });

  test('beyzbol: zamanlama puanı belirler, 12 atışta biter', () {
    int tur(double sapma, int l, int tohum) {
      final g = BaseballGame(tohum, l);
      final sure = oyna(g, (_) => g.testSwingAt(sapma));
      expect(g.over, isTrue);
      expect(g.pitches, 12);
      expect(sure, greaterThanOrEqualTo(g.score / l * .4));
      expect(g.score, lessThanOrEqualTo(48 * l));
      return g.score;
    }

    debugPrint('oran beyzbol tam ${tur(0, 2, 1)} idare ${[for (var l = 1; l <= 3; l++) tur(.07, l, 1)]}');
    expect(tur(0, 1, 1), inInclusiveRange(20, 48));
    expect(tur(.07, 1, 1), greaterThan(tur(.07, 3, 1) ~/ 3));
    expect(tur(.3, 2, 1), 0);
  });

  test('basket: düzgün atış girer, sapan girmez, 45 saneyede biter', () {
    int tur(int l, double pay, int tohum) {
      final g = BasketGame(tohum, l), r = Random(tohum);
      final sure = oyna(g, (i) {
        if (i % 45 == 30) g.testShoot(V3(gauss(r) * pay, 0, gauss(r) * pay));
      });
      expect(sure, inInclusiveRange(44, 50));
      expect(g.score, lessThanOrEqualTo(220 * l));
      return g.score;
    }

    debugPrint('oran basket tam ${tur(2, 0, 1)} acemi ${ort([for (var i = 0; i < 20; i++) tur(2, .14, i)])} kötü ${ort([for (var i = 0; i < 20; i++) tur(2, .5, i)])}');
    expect(tur(1, 0, 1), greaterThan(60));
    expect(tur(1, 3, 1), 0);
    // Parmakla düz atış potaya gider.
    final g = BasketGame(1, 1);
    var atis = 0;
    oyna(g, (i) {
      if (i % 60 == 40 && i < 300) {
        atis++;
        g.scene.begin(Canvas(ui.PictureRecorder()), g.size, g.camera);
        final a = g.scene.project(g.spot)!, b = g.scene.project(g.hoop)!;
        g.shoot((b - a) / (b - a).distance * g.size.height * 2.1);
      }
    });
    debugPrint('oran basket parmak ${g.made}/$atis');
    expect(g.made, greaterThanOrEqualTo(4));
  });

  test('bütün oyunlar her zorlukta baştan sona hatasız çizilir', () {
    for (var l = 1; l <= 3; l++) {
      kaleyeVur(() => PenaltyGame(7, l), .8, 3, ciz: true);
      kaleyeVur(() => FreekickGame(7, l), .8, 3, falso: true, ciz: true);
      final k = KeeperGame(2, l);
      oyna(k, sinir: 20, ciz: true, (i) => i % 200 < 150 ? k.testReach(.05) : null);
      final z = BaseballGame(2, l);
      oyna(z, ciz: true, (_) => z.testSwingAt(.03));
      final b = BasketGame(2, l);
      oyna(b, ciz: true, (i) => i % 45 == 30 ? b.testShoot(const V3(.1, 0, .1)) : null);
    }
  });
}
