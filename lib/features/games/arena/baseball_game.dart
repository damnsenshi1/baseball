import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/design/bb.dart';
import 'arena_game.dart';
import 'scene/people3d.dart';
import 'scene/scene3d.dart';
import 'scene/stadium3d.dart';

enum _B { ready, windup, pitch, hit, after }

/// Vurucu sensin: top kutuya vardığı anda dokun. 12 atış.
class BaseballGame extends ArenaGame {
  BaseballGame([super.seed, super.level = 2]);
  static const total = 12;
  final scene = Scene(), stadium = Stadium(back: -101, width: 190, side: 78, far: 26, rows: 11, low: 3.4, seat: 2.5);
  int pitches = 0;
  _B _phase = _B.ready;
  double _t = 0, clock = 0, _travel = 1, _swing = -1, _cheer = 0;
  V3 _from = V3.zero, _to = V3.zero, _bend = V3.zero, _speed = V3.zero;
  bool _strike = true, _missed = false;
  int _points = 0;
  String _kind = '';

  @override
  String get info => 'Atış ${min(pitches + (_phase == _B.ready || _phase == _B.windup ? 1 : 0), total).clamp(1, total)} / $total';

  static const _zone = (left: -.27, right: .27, low: .55, high: 1.2);
  double get _window => const [1.4, 1.0, .74][level - 1];

  @override
  void down(Offset p) => swing();

  void swing() {
    if (_phase != _B.pitch || _swing >= 0 || _missed) return;
    _swing = 0;
    final off = _t - _travel, a = off.abs() / _window; // eksi: erken
    if (!_strike || a > .135) {
      _missed = true;
      return;
    }
    final (points, text) = a < .034 ? (4, 'HOME RUN!') : a < .062 ? (3, 'Üç kale!') : a < .095 ? (2, 'İki kale!') : (1, 'Bir kale');
    _points = points;
    score += points * level;
    // Erken vuruş sola, geç vuruş sağa gider.
    final far = const [0, 38.0, 66.0, 90.0, 128.0][points], air = const [0, 1.5, 2.3, 3.0, 3.9][points].toDouble(), side = (off / _window / .135) * .62;
    _speed = V3(sin(side) * far / air, 9.81 * air / 2 - .8 / air, -cos(side) * far / air);
    _from = _to;
    _phase = _B.hit;
    _t = 0;
    _cheer = points >= 3 ? 1 : .4;
    say('$text +${points * level}', 1.4);
    onEvent?.call('sopa');
    if (points >= 3) onEvent?.call('tribun');
  }

  @visibleForTesting
  void testSwingAt(double off) {
    if (_phase == _B.pitch && _strike && _t >= _travel + off) swing();
  }

  void _throw() {
    pitches++;
    _swing = -1;
    _missed = false;
    _strike = rnd.nextDouble() < .76;
    const z = _zone;
    final late = min(1.0, pitches / total), type = rnd.nextInt(level == 1 ? 2 : 3), i = level == 1 ? const [0, 2][type] : type;
    _kind = const ['Hızlı top', 'Kavisli top', 'Yavaş top'][i];
    _travel = (const [.74, .95, 1.22][i] - late * .1) * const [1.18, 1.0, .84][level - 1];
    _from = const V3(-.34, 1.95, -16.9);
    _to = _strike
        ? V3(z.left + (z.right - z.left) * (.2 + rnd.nextDouble() * .6), z.low + (z.high - z.low) * (.2 + rnd.nextDouble() * .6), 0)
        : V3((rnd.nextBool() ? 1 : -1) * (.5 + rnd.nextDouble() * .16), z.low + (z.high - z.low) * rnd.nextDouble(), 0);
    _bend = i == 1 ? V3((rnd.nextBool() ? 1 : -1) * .75, .35, 0) : i == 2 ? const V3(0, .9, 0) : const V3(0, .18, 0);
    _phase = _B.pitch;
    _t = 0;
  }

  @override
  void step(double dt) {
    _t += dt;
    clock += dt;
    stadium.step(dt);
    if (_swing >= 0) _swing += dt;
    _cheer = max(0, _cheer - dt * .35);
    switch (_phase) {
      case _B.ready:
        if (_t > .6) {
          _phase = _B.windup;
          _t = 0;
        }
      case _B.windup:
        if (_t > .85) _throw();
      case _B.pitch:
        if (_t > _travel + .16) {
          _phase = _B.after;
          _t = 0;
          if (_missed) {
            say(_strike ? 'Iska' : 'Kötü topa vurdun');
            onEvent?.call('kac');
          } else {
            say(_strike ? 'Beklemede kaldın' : 'İyi gördün, dışarıdaydı');
          }
        }
      case _B.hit:
        if (_points == 4 && _t - dt < 2.6 && _t >= 2.6) {
          stadium.party(_ball() + const V3(0, 6, 8), count: 160, power: 2.6);
        }
        if (_t > const [0, 1.9, 2.3, 2.9, 3.6][_points]) _end();
      case _B.after:
        if (_t > 1) _end();
    }
  }

  void _end() {
    if (pitches >= total) {
      over = true;
      return;
    }
    _phase = _B.ready;
    _t = 0;
    _swing = -1;
  }

  V3 _ball() {
    if (_phase == _B.hit) {
      var at = _from, v = _speed;
      const h = 1 / 60;
      for (var s = 0.0; s < _t; s += h) {
        v = V3(v.x, v.y - 9.81 * h, v.z);
        at = at + v * h;
        if (at.y < .06) {
          at = at.withY(.06);
          v = V3(v.x * .62, v.y.abs() * .38, v.z * .62);
        }
      }
      return at;
    }
    final k = _t / _travel;
    return V3.lerp(_from, _to, k) + _bend * sin(min(k, 1) * pi);
  }

  Camera get _camera {
    const home = Camera(V3(-.05, 1.75, 4.3), V3(-.05, 1.32, -17), zoom: 1.6, middle: .43);
    if (_phase != _B.hit) return home;
    final b = _ball(), k = Curves.easeInOut.transform((_t / .7).clamp(0.0, 1.0));
    return Camera.lerp(home, Camera(V3(b.x * .25, 2.6 + _t * 1.5, 3.9 + b.z * .32), V3(b.x, max(1.2, b.y * .8), b.z), zoom: 1.7, middle: .42), k);
  }

  // -------------------------------------------------------------------- Çizim

  static const _batterKit = Kit(shirt: 0xFFFDECCD, shorts: 0xFFF7F3EA, sock: 0xFF00264C, shoe: 0xFF14181F, cap: 0xFF00264C, trousers: true, glove: 0xFF00264C);
  static const _pitcherKit = Kit(shirt: 0xFFB3261E, shorts: 0xFFE9EEF3, sock: 0xFFB3261E, shoe: 0xFF14181F, cap: 0xFFB3261E, trousers: true, long: true);

  (Pose, V3, V3) _batter() {
    const at = V3(-.8, 0, .12);
    final k = _swing < 0 ? 0.0 : Curves.easeOut.transform((_swing / .2).clamp(0.0, 1.0));
    final wait = sin(clock * 3) * .03 * (1 - k);
    // Sopa arkadan başlar, kutunun üstünden geçer, öne savrulur.
    final a = 1.75 - k * 3.7, b = .35 - k * 1.25, front = V3(cos(b), 0, sin(b));
    final pel = at + V3(.05 * k, .84, .1 - .22 * k);
    final dir = V3(cos(a), (1 - k) * 1.5 + .06 + max(0, k - .7) * 2, sin(a)).unit;
    final low = 1.32 - .34 * sin(min(1, k * 1.4) * pi / 2) + max(0, k - .7) * .9;
    final hands = V3(at.x + .2 + cos(a) * .3, low + wait, at.z + sin(a) * .34);
    return (Pose(pelvis: pel, up: V3(.16, 1, .05 - .1 * k).unit, front: front, leftHand: hands, rightHand: hands + dir * .1, leftFoot: at + V3(.02, .07, -.34 - .12 * k), rightFoot: at + const V3(0, .07, .36)), hands, dir);
  }

  Pose _pitcher() {
    const at = V3(0, .18, -17.6), d = V3(0, 0, 1);
    if (_phase == _B.windup) {
      final k = (_t / .85).clamp(0.0, 1.0), up = sin(min(1, k * 1.25) * pi), pel = at + V3(0, .88, .5 * max(0, k - .7));
      return Pose(pelvis: pel, up: V3(0, 1, -.12 * up).unit, front: V3(-.75 + .6 * k, 0, .7).unit, leftHand: pel + V3(.15, .42 + .2 * up, .28), rightHand: pel + V3(-.1 - .4 * max(0, k - .5), .44 + .25 * up, .2 - .9 * max(0, k - .55)), leftFoot: at + V3(.12, .07 + .62 * up, .2 + .85 * max(0, k - .6)), rightFoot: at + const V3(-.12, .07, -.1));
    }
    if (_phase == _B.pitch && _t < .5) {
      final k = Curves.easeOut.transform((_t / .3).clamp(0.0, 1.0)), pel = at + V3(0, .78, .3 + .25 * k);
      return Pose(pelvis: pel, up: V3(0, 1, .2 + .5 * k).unit, front: d, leftHand: pel + const V3(.38, .2, .1), rightHand: pel + V3(-.3 + .3 * k, .95 - 1.0 * k, .25 + .45 * k), leftFoot: at + const V3(.12, .07, .95), rightFoot: at + V3(-.14, .07 + .35 * k, -.25));
    }
    return standing(at, d, clock);
  }

  @override
  void draw(Canvas canvas, Size s) {
    size = s;
    scene.begin(canvas, s, _camera);
    stadium.draw(scene, clock, _cheer);
    _field();
    final (batter, hands, dir) = _batter();
    final pitcher = _pitcher();
    final out = [for (final (x, z) in const [(-26.0, -34.0), (22.0, -38.0), (-34.0, -74.0), (2.0, -84.0), (36.0, -72.0)]) standing(V3(x, 0, z), const V3(0, 0, 1), clock + x, spread: .25)];
    final flying = _phase == _B.pitch || _phase == _B.hit, ball = flying ? _ball() : V3.zero;
    scene.openShadows(const Color(0xFF875A36));
    shadowPerson(scene, pitcher);
    shadowPerson(scene, batter);
    scene.shadow(hands, hands + dir * .85, .06);
    scene.closeShadows();
    scene.openShadows();
    out.forEach(_shadow);
    scene.closeShadows();
    if (flying) {
      scene.openShadows(const Color(0x57000000));
      scene.ballShadow(ball, max(.06, 1.6 / scene.scaleAt(ball)));
      scene.closeShadows();
    }

    // Vuruş kutusu
    if (_phase != _B.hit) {
      const z = _zone;
      final p = scene.polygon([V3(z.left, z.low, 0), V3(z.right, z.low, 0), V3(z.right, z.high, 0), V3(z.left, z.high, 0)]);
      if (p != null) {
        canvas.drawPath(p, fill(Colors.white.withValues(alpha: .07)));
        canvas.drawPath(p, line(Colors.white.withValues(alpha: _phase == _B.pitch ? .8 : .35), 2.5));
      }
    }
    if (_phase == _B.pitch && _strike && _t < _travel) {
      // Varış anını gösteren daralan halka; zorda yoktur.
      final k = _t / _travel, c = scene.project(_to);
      if (c != null && level < 3) canvas.drawCircle(c, scene.scaleAt(_to) * (.045 + (1 - k) * .42), line(Palet.cream.withValues(alpha: .25 + .6 * k), 3));
    }
    if (flying && (_phase == _B.hit || _t < _travel + .1)) {
      final step = _phase == _B.hit ? .03 : .014;
      final keep = _t;
      final trail = <V3>[];
      for (var i = 9; i >= 0; i--) {
        if (keep - i * step <= 0) continue;
        _t = keep - i * step;
        trail.add(_ball());
      }
      _t = keep;
      drawTrail(scene, trail, max(.04, 1.6 / scene.scaleAt(ball)), Colors.white);
      scene.mesh(baseballMesh, ball, turn: Turn.about(const V3(1, .3, .2), clock * 22), scale: max(.05, 4.5 / scene.scaleAt(ball)), shine: .3);
    }
    drawPerson(scene, pitcher, _pitcherKit);
    if (_phase == _B.windup) scene.ball(pitcher.hand[1] + const V3(0, .05, .05), .045, 0xFFFFFFFF);
    for (final p in out) {
      drawPerson(scene, p, _pitcherKit);
    }
    drawPerson(scene, batter, _batterKit);
    scene
      ..limb(hands - dir * .06, hands + dir * .34, .019, .021, 0xFF14181F, bias: .02)
      ..limb(hands + dir * .34, hands + dir * .58, .022, .034, 0xFFC98A4B, shine: .3, bias: .02)
      ..limb(hands + dir * .58, hands + dir * .88, .034, .038, 0xFFD9A066, shine: .3, bias: .02)
      ..flush();
    stadium.drawConfetti(scene);
    drawVignette(scene);
    if (_phase == _B.pitch || _phase == _B.windup) drawText(canvas, _phase == _B.windup ? 'Hazırlan' : _kind, Offset(s.width / 2, s.height * .9), 24, Colors.white, alpha: .95);
    if (_phase == _B.hit && _t > .8) drawText(canvas, '${V3(_ball().x, 0, _ball().z).length.round()} metre', Offset(s.width / 2, s.height * .8), 34, Palet.cream);
  }

  void _shadow(Pose p) => shadowPerson(scene, p);

  void _field() {
    scene.ground(-90, -100, 90, 30, fill(const Color(0xFF1F7C3E)));
    for (var i = -9; i < 9; i++) {
      if (i.isEven) scene.ground(i * 10, -100, (i + 1) * 10, 30, fill(const Color(0xFF268A47)));
    }
    final dirt = fill(const Color(0xFFB87B4B)), white = fill(const Color(0xF2FFFFFF));
    // İç saha toprağı, ortasındaki çim, tümsek.
    scene
      ..face([const V3(0, 0, 3), for (var i = 0; i <= 16; i++) V3(sin(-.8 + i * .1) * 33, 0, -cos(-.8 + i * .1) * 33)], dirt)
      ..face(const [V3(0, 0, -4.5), V3(-15, 0, -19.4), V3(0, 0, -34.2), V3(15, 0, -19.4)], fill(const Color(0xFF268A47)))
      ..face([for (var i = 0; i < 24; i++) V3(cos(i * pi / 12) * 4, 0, sin(i * pi / 12) * 4)], dirt)
      ..face([for (var i = 0; i < 24; i++) V3(cos(i * pi / 12) * 2.7, 0, -17.6 + sin(i * pi / 12) * 2.7)], dirt)
      ..stripe(const V3(-.4, 0, -.4), const V3(-71, 0, -71), .16, white)
      ..stripe(const V3(.4, 0, -.4), const V3(71, 0, -71), .16, white)
      ..face(const [V3(-.22, 0, -.22), V3(.22, 0, -.22), V3(.22, 0, .02), V3(0, 0, .24), V3(-.22, 0, .02)], white);
    for (final k in [-1.0, 1.0]) {
      scene
        ..stripe(V3(k * .38, 0, -.95), V3(k * .38, 0, .95), .05, white)
        ..stripe(V3(k * 1.55, 0, -.95), V3(k * 1.55, 0, .95), .05, white)
        ..stripe(V3(k * .38, 0, -.95), V3(k * 1.55, 0, -.95), .05, white)
        ..stripe(V3(k * .38, 0, .95), V3(k * 1.55, 0, .95), .05, white);
    }
    for (final b in const [V3(-19.4, 0, -19.4), V3(0, 0, -38.8), V3(19.4, 0, -19.4)]) {
      scene.ground(b.x - .4, b.z - .4, b.x + .4, b.z + .4, white);
    }
    drawBoards(scene, -99.5, -93.6, 93.6, h: 3, w: 15.6);
  }
}
