import 'dart:math';

import 'kick_game.dart';
import 'scene/people3d.dart';
import 'scene/scene3d.dart';

/// Frikik: her vuruş başka bir yerden, önünde zıplayan baraj var. Sekiz vuruş.
class FreekickGame extends KickGame {
  FreekickGame([super.seed, super.level = 2]) {
    next();
  }
  static const total = 8;
  final wall = <V3>[];
  double _wallAt = 9.15;

  static const _skills = [
    KeeperSkill(read: .62, react: .4, speed: 5, reach: 2.5, error: .5),
    KeeperSkill(read: .78, react: .34, speed: 5.8, reach: 2.95, error: .42),
    KeeperSkill(read: .9, react: .29, speed: 6.6, reach: 3.25, error: .34),
  ];
  static const _men = [3, 4, 5], _jump = [.08, .22, .36];

  @override
  KeeperSkill get skill => _skills[level - 1];

  @override
  String get info => 'Frikik ${min(shots + (phase == KickPhase.aim ? 1 : 0), total).clamp(1, total)} / $total, ${spot.length.round()} metre';

  @override
  bool get finished => shots >= total;

  @override
  double get zoom => 2.45;
  @override
  double get back => 6.4;

  /// Sert vuruş çabuk gider ama barajı aşması zordur.
  @override
  double timeFor(double power) => spot.length / (17.5 + 8 * power.clamp(0, 1.1));

  @override
  double heightFor(double power) => KickGame.ballR + max(0, power) * 2.75;

  @override
  void judged(bool good) {}

  @override
  void next() {
    final x = (rnd.nextDouble() * 2 - 1) * (4 + 2.0 * level), z = 17.5 + rnd.nextDouble() * (3 + 1.6 * level);
    spot = V3(x, 0, z);
    final side = x.abs() < 1.5 ? (rnd.nextBool() ? 1.0 : -1.0) : x.sign;
    // Baraj yakın direği kapatır, kaleci öbür yanda bekler.
    final to = (V3(side * 1.75, 0, 0) - spot).unit, across = to.cross(V3.up).unit, n = _men[level - 1];
    _wallAt = 9.15;
    wall
      ..clear()
      ..addAll([for (var i = 0; i < n; i++) spot + to * _wallAt + across * ((i - (n - 1) / 2) * .54)]);
    keeperX = -side * .5;
    target = rnd.nextDouble() < .5 ? V3((rnd.nextDouble() < .6 ? side : -side) * (2.35 + rnd.nextDouble() * .7), 1.2 + rnd.nextDouble() * .75, 0) : null;
  }

  double _lift(double s) => s < .08 ? 0 : max(0, _jump[level - 1] * (1 - pow((s - .08 - .3) / .3, 2)));

  @override
  void settle(KickPath p) {
    for (var s = .12; s < p.time; s += 1 / 240) {
      final b = p.flight(s);
      final hit = wall.any((m) => V3(b.x - m.x, 0, b.z - m.z).length < .25 + KickGame.ballR * .5 && b.y > _lift(s) - .1 && b.y < 1.82 + _lift(s) + KickGame.ballR * .4);
      if (!hit) continue;
      final v = p.velocity(s);
      p
        ..stop = s
        ..end = KickEnd.wall
        ..after = V3(-v.x * .2 + rnd.nextDouble() * 3 - 1.5, 2.6, -v.z * .22);
      return;
    }
    super.settle(p);
  }

  @override
  List<(Pose, Kit)> extras() {
    const kit = Kit(shirt: 0xFFB3261E, shorts: 0xFFFFFFFF, sock: 0xFFB3261E, shoe: 0xFF14181F);
    const skins = [0xFFD9A074, 0xFFB97F54, 0xFFE8BE95, 0xFF8A5A3A, 0xFFD9A074];
    final front = toGoal * -1, r = front.cross(V3.up).unit, up = _lift(now);
    return [
      for (final (i, m) in wall.indexed)
        (
          () {
            final pel = m + V3(0, .9 + up + sin(clock * 2 + i) * .008, 0);
            return Pose(pelvis: pel, front: front, leftHand: pel + front * .2 - r * .05 - V3.up * .06, rightHand: pel + front * .2 + r * .05 - V3.up * .06, leftFoot: m - r * .1 + V3.up * (.07 + up), rightFoot: m + r * .1 + V3.up * (.07 + up * .9), nod: up > .05 ? -.15 : 0);
          }(),
          Kit(shirt: kit.shirt, shorts: kit.shorts, sock: kit.sock, shoe: kit.shoe, skin: skins[i], hair: i.isOdd ? 0xFF15100C : 0xFF3A2414),
        ),
    ];
  }
}
