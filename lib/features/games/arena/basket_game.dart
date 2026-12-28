import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/design/bb.dart';
import 'arena_game.dart';
import 'scene/scene3d.dart';
import 'scene/stadium3d.dart';

class _Ball {
  _Ball(this.at, this.v);
  V3 at, v;
  double t = 0, turn = 0, dead = 0;
  bool rim = false, done = false, good = false;
  final trail = <V3>[];
}

/// Çembere, panoya ve yere gerçekten çarpan topla 45 saniye.
class BasketGame extends ArenaGame {
  BasketGame([super.seed, super.level = 2]);
  static const seconds = 45.0, ringY = 3.05, ringR = .27, ballR = .12, _flight = .98;
  final scene = Scene(), stadium = Stadium(back: -7.5, width: 40, side: 13, far: 24, rows: 13, low: .9);
  double _left = seconds, clock = 0, _cheer = 0, _net = 0, _hoopX = 0, _wait = 0, _x = 0, _z = 4.3;
  int streak = 0, made = 0;
  final _flick = Flick();
  final _balls = <_Ball>[];

  @override
  String get info => '${_left.ceil()} sn';

  V3 get hoop => V3(_hoopX, ringY, 0);
  V3 get spot => V3(_x, 1.32, _z);
  Camera get camera => Camera(V3(_x * 1.12, 1.95, _z + 2.5), V3(_x * .25, 2.62, 0), zoom: 1.75, middle: .4);

  /// 8 basketten sonra pota yürür, 20'den sonra hızlanır.
  double _hoopAt(double c) => made < 8 ? 0 : sin(c * (made >= 20 ? 1.7 : 1.05)) * .75;

  @override
  void down(Offset p) {
    if (_wait <= 0 && _left > 0 && p.dy > size.height * .45) _flick.begin(p);
  }

  @override
  void move(Offset p, double t) => _flick.add(p, t);

  @override
  void up(Offset p, double t) {
    if (_flick.start == null) return;
    _flick.add(p, t);
    final v = _flick.throwing();
    _flick.clear();
    if (_wait > 0 || _left <= 0 || v.dy > -300) return;
    shoot(v);
  }

  static final _none = Canvas(ui.PictureRecorder());

  void shoot(Offset v) {
    if (_left <= 0) return;
    scene.begin(_none, size, camera);
    final from = scene.project(spot)!, ring = scene.project(hoop)!;
    final far = from.dy - ring.dy, metre = scene.scaleAt(hoop);
    // Savurma çizgisi çemberin yanından ne kadar geçiyorsa top da o kadar kaçar.
    final help = const [.35, .62, .9][level - 1];
    final side = (from.dx + v.dx / -v.dy * far - ring.dx) / metre * help;
    final speed = -v.dy / size.height, ideal = 2.1, off = speed - ideal, free = const [1.15, .85, .6][level - 1];
    final depth = off.abs() < free ? off * .05 : (off - off.sign * free) * -.55 - off.sign * .03;
    _throw(V3(side, 0, -depth.clamp(-1.6, 1.6) * -1));
  }

  void _throw(V3 miss) {
    final to = hoop + miss + const V3(0, .02, 0), d = to - spot;
    _balls.add(_Ball(spot, V3(d.x / _flight, d.y / _flight + 9.81 * _flight / 2, d.z / _flight)));
    _wait = .5;
    onEvent?.call('kac');
  }

  /// Çemberin topun varacağı andaki yerine atış.
  @visibleForTesting
  void testShoot(V3 miss) {
    if (_wait > 0 || _left <= 0) return;
    _throw(V3(_hoopAt(clock + _flight) - _hoopX, 0, 0) + miss);
  }

  @override
  void step(double dt) {
    clock += dt;
    _cheer = max(0, _cheer - dt * .8);
    _net = max(0, _net - dt * 1.6);
    stadium.step(dt);
    if (clock > .6 && _left > 0) _left = max(0, _left - dt);
    if (_left > 0) _hoopX = _hoopAt(clock);
    if (_wait > 0) {
      _wait -= dt;
      if (_wait <= 0) {
        _x = (rnd.nextDouble() * 2 - 1) * (.8 + .45 * level);
        _z = 4.1 + rnd.nextDouble() * .4 * level;
      }
    }
    for (final b in _balls) {
      for (var i = 0; i < 6; i++) {
        _move(b, dt / 6);
      }
      b.trail.add(b.at);
      if (b.trail.length > 12) b.trail.removeAt(0);
      b.t += dt;
      if (b.done) b.dead += dt;
      if (!b.done && (b.at.y < 1.6 && b.v.y < 0 && b.t > .7)) _miss(b);
    }
    _balls.removeWhere((b) => b.dead > 1.6);
    if (_left <= 0 && _balls.every((b) => b.done)) over = _balls.every((b) => b.dead > .7);
  }

  void _move(_Ball b, double h) {
    final before = b.at;
    b.v = V3(b.v.x, b.v.y - 9.81 * h, b.v.z);
    b.at = b.at + b.v * h;
    b.turn += h * 8;
    // Pano: arkada düz levha.
    const wall = -.34;
    if (before.z - ballR >= wall && b.at.z - ballR < wall && (b.at.x - _hoopX).abs() < .92 && b.at.y > 2.86 && b.at.y < 4.05) {
      b
        ..at = V3(b.at.x, b.at.y, wall + ballR)
        ..v = V3(b.v.x * .8, b.v.y * .85, b.v.z.abs() * .55);
      if (!b.rim) onEvent?.call('direk');
      b.rim = true;
    }
    // Çember: en yakın noktasına göre sekme.
    final flat = V3(b.at.x - _hoopX, 0, b.at.z), l = flat.length;
    if (l > .01 && !b.good) {
      final near = V3(_hoopX, ringY, 0) + flat * (ringR / l), d = b.at - near;
      if (d.length < ballR) {
        final n = d.unit, k = b.v.dot(n);
        if (k < 0) {
          b.v = (b.v - n * (k * 1.5)) * .92;
          if (!b.rim) onEvent?.call('direk');
          b.rim = true;
        }
        b.at = near + n * ballR;
      }
    }
    if (!b.done && before.y >= ringY && b.at.y < ringY && l < ringR) _basket(b);
    if (b.good && b.at.y < ringY && b.at.y > ringY - .45) b.v = V3(b.v.x * .9, b.v.y, b.v.z * .9);
    if (b.at.y < ballR && b.v.y < 0) {
      b
        ..at = b.at.withY(ballR)
        ..v = V3(b.v.x * .85, -b.v.y * .62, b.v.z * .85);
    }
  }

  void _basket(_Ball b) {
    b
      ..done = true
      ..good = true
      ..v = V3(b.v.x * .25, b.v.y * .55, b.v.z * .25);
    streak++;
    made++;
    final n = (b.rim ? 2 : 3) * level;
    score += n;
    _net = 1;
    _cheer = streak >= 3 ? 1 : .45;
    if (streak % 5 == 0) stadium.party(hoop, count: 80, power: .7);
    say(streak >= 3 ? '$streak üst üste! +$n' : b.rim ? '+$n' : 'Tertemiz! +$n', .8);
    onEvent?.call('file');
    if (streak >= 3) onEvent?.call('tribun');
  }

  void _miss(_Ball b) {
    b.done = true;
    streak = 0;
    say(b.rim ? 'Çemberden döndü' : 'Olmadı', .7);
  }

  @override
  void draw(Canvas canvas, Size s) {
    size = s;
    scene.begin(canvas, s, camera);
    stadium.draw(scene, clock, _cheer);
    _court();
    drawBoards(scene, -5.6, -20.8, 20.8, h: .8);
    final h = hoop;
    scene.face([for (final (x, y) in const [(-.9, -.17), (.9, -.17), (.9, .92), (-.9, .92)]) scene.fall(h + V3(x, y, -.36))], fill(const Color(0x42000000)));
    scene.openShadows(const Color(0x42000000));
    for (final b in _balls) {
      scene.ballShadow(b.at, ballR);
    }
    if (_wait <= 0 && _left > 0) scene.ballShadow(spot, ballR);
    scene
      ..closeShadows();
    // Taşıyıcı ve pano.
    scene
      ..limb(V3(h.x, 0, -1.75), V3(h.x, 2.9, -1.6), .1, .09, 0xFF1D3B5C)
      ..limb(V3(h.x, 2.9, -1.6), V3(h.x, 3.35, -.46), .07, .06, 0xFF1D3B5C)
      ..limb(V3(h.x, 2.4, -1.62), V3(h.x, 3.05, -.46), .05, .04, 0xFF1D3B5C)
      ..box(V3(h.x, .3, -1.8), const V3(.35, 0, 0), const V3(0, .3, 0), const V3(0, 0, .3), 0xFF00264C);
    scene.flush();
    void behind(bool back) {
      for (final b in _balls) {
        if ((b.at.z < -.36 || b.at.y > 4.4 && b.at.z < -.2) == back) _drawBall(b);
      }
    }

    behind(true);
    scene.flush();
    const z = -.36;
    final board = [h + const V3(-.9, -.17, z), h + const V3(.9, -.17, z), h + const V3(.9, .92, z), h + const V3(-.9, .92, z)];
    scene.face(board, fill(const Color(0xE6F5F9FC)));
    canvas.drawPath(scene.polygon(board)!, line(Palet.navy, 4));
    canvas.drawPath(scene.polygon([h + const V3(-.3, .12, z), h + const V3(.3, .12, z), h + const V3(.3, .57, z), h + const V3(-.3, .57, z)])!, line(Palet.red, 3.5));
    // Uzaktan yakına: çemberin arkası, file, top, önü.
    void rim(bool back) {
      const n = 28;
      for (var i = 0; i < n; i++) {
        final a = i * 2 * pi / n, b = (i + 1) * 2 * pi / n;
        if ((sin((a + b) / 2) < 0) != back) continue;
        scene.limb(h + V3(cos(a) * ringR, 0, sin(a) * ringR), h + V3(cos(b) * ringR, 0, sin(b) * ringR), .017, .017, 0xFFEE5A24, seg: 6, shine: .4);
      }
      if (back) scene.limb(h + const V3(0, 0, -.27), h + const V3(0, -.02, -.4), .03, .04, 0xFFEE5A24);
      scene.flush();
    }

    void net(bool back) {
      final sway = sin(clock * 16) * .06 * _net, long = .42 + .1 * _net;
      V3 at(int i, int j) {
        final a = (i + (j.isOdd ? .5 : 0)) * 2 * pi / 12, k = j / 4, r = ringR * (1 - .42 * k + .1 * _net * sin(k * pi));
        return h + V3(cos(a) * r + sway * k, -long * k, sin(a) * r);
      }

      for (var i = 0; i < 12; i++) {
        if ((sin((i + .5) * 2 * pi / 12) < 0) != back) continue;
        for (var j = 0; j < 4; j++) {
          scene
            ..segment(at(i, j), at(i, j + 1))
            ..segment(at(j.isOdd ? i + 1 : i, j), at(j.isOdd ? i : i - 1, j + 1));
        }
      }
      scene.drawSegments(back ? const Color(0x99FFFFFF) : const Color(0xF2FFFFFF), 1.7);
    }

    rim(true);
    net(true);
    for (final b in _balls) {
      if (b.good) _drawBall(b);
    }
    scene.flush();
    net(false);
    rim(false);
    for (final b in _balls) {
      if (!b.good && !(b.at.z < -.36 || b.at.y > 4.4 && b.at.z < -.2)) {
        if (!b.done) drawTrail(scene, b.trail, ballR, const Color(0xFFFFB27A));
        _drawBall(b);
      }
    }
    if (_wait <= 0 && _left > 0) {
      final path = _flick.path, lift = path.length > 1 ? (path.last.dy - path.first.dy).clamp(-60, 0) / -900 : 0.0;
      scene.mesh(basketballMesh, spot + V3(0, lift + sin(clock * 3) * .012, 0), turn: Turn.about(const V3(.3, 1, .1), clock * .5), scale: ballR, shine: .25);
      scene.flush();
      if (!cover && _balls.isEmpty && score == 0 && path.length < 2) {
        final o = scene.project(spot + const V3(0, .2, 0));
        if (o != null) {
          final k = (clock % 1.3) / 1.3;
          canvas.drawLine(o, o - Offset(0, 100 * k), line(Palet.cream.withValues(alpha: 1 - k), 6));
          canvas.drawCircle(o - Offset(0, 100 * k), 9, fill(Palet.cream.withValues(alpha: 1 - k)));
        }
      }
    }
    scene.flush();
    stadium.drawConfetti(scene);
    drawVignette(scene);
    if (_left > 0 && _left <= 5) drawText(canvas, '${_left.ceil()}', Offset(s.width / 2, s.height * .66), 90, Colors.white, alpha: .5);
  }

  void _drawBall(_Ball b) => scene.mesh(basketballMesh, b.at, turn: Turn.about(const V3(1, .15, .1), -b.turn), scale: ballR, shine: .25);

  void _court() {
    scene.ground(-20, -7.4, 20, 26, fill(const Color(0xFFC98A4B)));
    for (var i = -26; i < 26; i++) {
      if (i.isEven) scene.ground(i * .42, -7.4, (i + 1) * .42, 26, fill(const Color(0xFFD39757)));
    }
    scene
      ..ground(-2.45, -1.575, 2.45, 4.225, fill(const Color(0xFF0B3A6B)))
      ..groundArc(const V3(0, 0, 4.225), 1.8, 0, pi, .06, fill(Colors.white));
    final w = fill(const Color(0xF2FFFFFF));
    for (final k in [-1.0, 1.0]) {
      scene
        ..stripe(V3(2.45 * k, 0, -1.575), V3(2.45 * k, 0, 4.225), .06, w)
        ..stripe(V3(6.6 * k, 0, -1.575), V3(6.6 * k, 0, 1.4), .06, w)
        ..stripe(V3(7.5 * k, 0, -1.575), V3(7.5 * k, 0, 12.4), .06, w);
    }
    scene
      ..stripe(const V3(-2.45, 0, 4.225), const V3(2.45, 0, 4.225), .06, w)
      ..stripe(const V3(-7.5, 0, -1.575), const V3(7.5, 0, -1.575), .06, w)
      ..groundArc(V3.zero, 6.75, .21, pi - .21, .06, w)
      ..groundArc(V3.zero, 1.25, 0, pi, .06, w);
  }
}
