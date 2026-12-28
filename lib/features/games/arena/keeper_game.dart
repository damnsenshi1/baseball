import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/design/bb.dart';
import 'arena_game.dart';
import 'kick_game.dart' show KickPath;
import 'scene/people3d.dart';
import 'scene/scene3d.dart';
import 'scene/stadium3d.dart';

class _Shot {
  _Shot(this.who, this.path, this.gold);
  final int who;
  final KickPath path;
  final bool gold;

  /// Koşu bitince 0 olur.
  double t = -_run;
  bool judged = false, saved = false, kicked = false;
  V3 at = V3.zero, v = V3.zero;
  static const _run = .8;
}

/// Eldivenler sende: gelen şutları parmağınla karşıla. Üç gol yersen biter.
class KeeperGame extends ArenaGame {
  KeeperGame([super.seed, super.level = 2]);
  final scene = Scene(), stadium = Stadium(far: 21, width: 52, side: 18, rows: 14), goal = Goal(half: 1.06, height: 2.08, parts: 1);
  int saves = 0, conceded = 0, thrown = 0;
  double clock = 0, _wait = .5, _cheer = 0, _shake = 0, _punch = 0;
  V3 gloves = const V3(0, 1.1, 0);
  V3 _want = const V3(0, 1.1, 0);
  final _shots = <_Shot>[];
  static const _spots = [V3(-3.4, 0, 10.4), V3(0, 0, 11), V3(3.4, 0, 10.4)];

  @override
  String get info => '${3 - conceded} hak';

  double get _reach => const [.36, .3, .26][level - 1];
  Camera get _camera {
    final s = _shake * .05;
    return Camera(V3(gloves.x * .18 + sin(clock * 80) * s, 1.52 + cos(clock * 67) * s, -2.75), V3(gloves.x * .1, 1.18, 8), zoom: 1.12, middle: .47);
  }

  void _aim(Offset p) {
    scene.begin(_none, size, _camera);
    // Eldiven parmağın biraz üstünde durur, görünür kalsın.
    final o = scene.pick(p - Offset(0, size.height * .05), 0);
    _want = V3(o.x.clamp(-1.0, 1.0).toDouble(), o.y.clamp(.2, 2.0).toDouble(), 0);
  }

  static final _none = Canvas(ui.PictureRecorder());

  @override
  void down(Offset p) => _aim(p);
  @override
  void move(Offset p, double t) => _aim(p);

  @visibleForTesting
  void testReach(double error) {
    final s = _shots.where((x) => !x.judged && x.t > 0).firstOrNull;
    if (s != null) _want = gloves = s.path.to + V3(error, 0, 0);
  }

  void _send() {
    thrown++;
    final hard = min(1.0, saves / 22), who = rnd.nextInt(3), from = _spots[who] + const V3(0, .11, 0);
    final to = V3((rnd.nextDouble() * 2 - 1) * .84, .28 + rnd.nextDouble() * 1.5, 0);
    final time = const [1.05, .88, .72][level - 1] - hard * .2 + rnd.nextDouble() * .1;
    final curve = level == 1 && saves < 6 ? 0.0 : (rnd.nextDouble() * 2 - 1) * (.4 + .45 * level + hard);
    _shots.add(_Shot(who, KickPath(from: from, to: to, time: time, curve: -8 * curve / (time * time)), thrown % 6 == 0));
    // Zorda arada iki şut peş peşe gelir.
    final pair = level == 3 && saves > 5 && rnd.nextDouble() < .22;
    _wait = pair ? .75 : time + 1.05 - hard * .2;
  }

  @override
  void step(double dt) {
    clock += dt;
    _cheer = max(0, _cheer - dt * .6);
    _shake = max(0, _shake - dt * 3);
    _punch = max(0, _punch - dt * 4);
    stadium.step(dt);
    goal.step(dt);
    gloves = V3.lerp(gloves, _want, min(1, dt * 26));
    if (conceded < 3) {
      _wait -= dt;
      if (_wait <= 0) _send();
    }
    for (final s in _shots) {
      s.t += dt;
      if (!s.kicked && s.t >= 0) {
        s.kicked = true;
        onEvent?.call('vurus');
      }
      if (s.judged) {
        s.v = V3(s.v.x, s.v.y - 9.81 * dt, s.v.z);
        s.at = s.at + s.v * dt;
        if (s.at.y < .15 && s.v.y < 0) {
          s.at = s.at.withY(.15);
          s.v = V3(s.v.x * .8, -s.v.y * .5, s.v.z * .8);
        }
      } else if (s.t >= s.path.time) {
        _judge(s);
      }
    }
    _shots.removeWhere((s) => s.t > s.path.time + 1.3);
    if (conceded >= 3 && _shots.every((s) => s.judged && s.t > s.path.time + .7)) over = true;
  }

  void _judge(_Shot s) {
    s.judged = true;
    s.at = s.path.to;
    final d = s.path.to - gloves, far = V3(d.x, d.y, 0).length, v = s.path.velocity(s.path.time);
    if (far < _reach) {
      s.saved = true;
      saves++;
      final n = (s.gold ? 2 : 1) * level;
      score += n;
      _punch = 1;
      _shake = .5;
      s.v = V3(d.x * 9 + v.x * .1, 2.4 + d.y * 5, -v.z * .42);
      _cheer = far < .12 || s.gold ? 1 : .4;
      say(s.gold ? 'Altın top! +$n' : far < .12 ? 'Tam ortasından! +$n' : saves % 5 == 0 ? '$saves kurtarış!' : '+$n', .7);
      onEvent?.call('vurus');
      if (_cheer == 1) onEvent?.call('tribun');
    } else {
      if (conceded < 3) conceded++;
      _shake = 1;
      s.v = V3(v.x * .3, v.y * .3, v.z * .3);
      say('Gol yedin');
      onEvent?.call('file');
    }
  }

  static const _kits = [Kit(shirt: 0xFFB3261E, shorts: 0xFFFFFFFF, sock: 0xFFB3261E), Kit(shirt: 0xFFB3261E, shorts: 0xFFFFFFFF, sock: 0xFFB3261E, skin: 0xFFB97F54, hair: 0xFF14100C), Kit(shirt: 0xFFB3261E, shorts: 0xFFFFFFFF, sock: 0xFFB3261E, skin: 0xFFE8BE95, hair: 0xFF6B4423)];

  Pose _player(int i) {
    final spot = _spots[i], d = (V3.zero - spot).withY(0).unit, r = d.cross(V3.up).unit;
    final wait = spot - d * 2.2 - r * 1.1, s = _shots.where((x) => x.who == i).firstOrNull;
    if (s == null) return standing(wait, d, clock + i);
    final plant = spot - d * .12 - r * .3;
    if (s.t < -.12) {
      final k = ((s.t + _Shot._run) / (_Shot._run - .12)).clamp(0.0, 1.0);
      return running(V3.lerp(wait, plant, k), (plant - wait).withY(0).unit, k * 10);
    }
    if (s.t < .4) {
      final k = ((s.t + .12) / .52).clamp(0.0, 1.0), a = -1.15 + 2.5 * Curves.easeOut.transform(k), pel = plant + V3(0, .87, 0);
      return Pose(pelvis: pel, up: (V3.up - d * (.2 - .34 * k)).unit, front: d, leftHand: pel + V3.up * .5 - r * .5, rightHand: pel + V3.up * .3 + r * .4 - d * .2, leftFoot: plant + V3.up * .07, rightFoot: pel + r * .16 + d * (sin(a) * .84) - V3.up * (cos(a) * .8));
    }
    return s.judged && !s.saved ? cheering(plant, d, clock) : s.judged ? sulking(plant, d, clock) : standing(plant, d, clock);
  }

  @override
  void draw(Canvas canvas, Size s) {
    size = s;
    scene.begin(canvas, s, _camera);
    stadium.draw(scene, clock, _cheer);
    drawPitch(scene, box: false);
    final white = fill(const Color(0xE6FFFFFF));
    scene
      ..stripe(const V3(-14, 0, .02), const V3(14, 0, .02), .1, white)
      ..groundArc(V3.zero, 7, 0, pi, .1, white)
      ..stripe(const V3(-14, 0, 17), const V3(14, 0, 17), .1, white);
    drawBoards(scene, 18.6, -26, 26, facing: -1);
    final people = [for (var i = 0; i < 3; i++) _player(i)];
    V3 at(_Shot x) => x.judged ? x.at : x.path.flight(max(0, x.t));
    scene.openShadows();
    people.forEach(_shadow);
    for (final x in _shots) {
      scene.ballShadow(at(x), .16);
    }
    scene.closeShadows();
    for (final x in _shots) {
      if (x.t > 0 && !x.judged) {
        // Topun geleceği yer yaklaştıkça belirginleşir; zorda ipucu yoktur.
        final k = x.t / x.path.time, c = scene.project(x.path.to);
        if (level < 3 && c != null) canvas.drawCircle(c, scene.scaleAt(x.path.to) * (.16 + .5 * (1 - k)), line(Palet.cream.withValues(alpha: (level == 1 ? .75 : .4) * k), 3));
        drawTrail(scene, [for (var i = 8; i >= 0; i--) if (x.t - i * .016 > 0) x.path.flight(x.t - i * .016)], .14, x.gold ? const Color(0xFFF2B705) : Palet.cream);
      }
    }
    for (var i = 0; i < 3; i++) {
      drawPerson(scene, people[i], _kits[i]);
    }
    for (final x in _shots) {
      final turn = Turn.about(V3(1, x.path.curve * .1, 0), max(0, x.t) * 13);
      if (x.gold) {
        scene.ball(at(x), .155, 0xFFF2B705, shine: .8);
      } else {
        scene.mesh(footballMesh, at(x), turn: turn, scale: .155, shine: .4);
      }
    }
    scene.flush();
    _gloves();
    goal.drawPosts(scene);
    scene.flush();
    for (final x in _shots) {
      if (at(x).z >= -.05) continue;
      scene.mesh(footballMesh, at(x), scale: .155, shine: .4);
    }
    scene.flush();
    stadium.drawConfetti(scene);
    drawVignette(canvas, s);
    if (_shake > .55 && conceded > 0) canvas.drawRect(Offset.zero & s, fill(Palet.red.withValues(alpha: (_shake - .55) * .5)));
    if (thrown == 0 && !cover) drawText(canvas, 'Parmağını sürükle, eldivenler gelsin', Offset(s.width / 2, s.height * .84), 22, Colors.white, maxWidth: s.width * .9);
  }

  void _shadow(Pose p) => shadowPerson(scene, p);

  void _gloves() {
    final g = gloves, open = .15 - _punch * .02, z = .02 + _punch * .12;
    for (final k in [-1.0, 1.0]) {
      final lean = V3(k * (.16 + g.x * .1), 1, .12).unit, palm = V3(g.x + k * open, g.y - .03, z), side = const V3(1, 0, 0) - lean * lean.x;
      final wrist = palm - lean * .14;
      scene.limb(wrist - lean * .17 - const V3(0, .02, .03), wrist, .072, .06, 0xFFF2B705);
      scene.limb(wrist - lean * .01, wrist + lean * .05, .066, .07, 0xFF00264C, side: side.unit, ta: .05, tb: .05);
      scene.limb(palm - lean * .05, palm + lean * .05, .105, .115, 0xFFF7F3EA, side: side.unit, ta: .05, tb: .05);
      for (var i = 0; i < 4; i++) {
        final u = (i - 1.5) * .057, base = palm + side.unit * u + lean * .085, tip = base + (lean + side.unit * (u * 1.6)).unit * (.12 - (i - 1.5).abs() * .014);
        scene.limb(base, tip, .032, .027, i.isEven ? 0xFFF7F3EA : 0xFFE9E2D2);
      }
      scene.limb(palm - side.unit * (k * .09), palm - side.unit * (k * .155) + lean * .085, .035, .028, 0xFFB3261E);
    }
    scene.flush();
  }
}
