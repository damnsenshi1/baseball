import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/design/bb.dart';
import 'arena_game.dart';

enum _P { aim, fly, after }

class PenaltyGame extends ArenaGame {
  PenaltyGame([super.seed]) {
    _next();
  }
  int misses = 0, shots = 0;
  _P _phase = _P.aim;
  final _flick = Flick();
  double _t = 0, _flight = .6, _cheer = 0, _clock = 0, _spin = 0, _net = 0;

  // Kale düzleminde: x -1..1 direkler arası, y 0 çizgi, 1 üst direk.
  Offset _target = Offset.zero, _dive = Offset.zero;
  double _curve = 0, _keeperDelay = .2;
  bool _saved = false, _post = false, _bonusHit = false;
  Offset? _bonus;

  @override
  String get info => '${3 - misses} hak';

  Rect get goal {
    final w = size.width * .8, h = min(w * .42, size.height * .24), top = size.height * .27;
    return Rect.fromLTWH((size.width - w) / 2, top, w, h);
  }

  Offset get _spot => Offset(size.width / 2, size.height * .8);
  double get _r => size.width * .062;
  Offset _at(Offset g) => Offset(goal.center.dx + g.dx * goal.width / 2, goal.bottom - g.dy * goal.height);

  void _next() {
    _phase = _P.aim;
    _t = 0;
    _flick.clear();
    _bonusHit = _saved = _post = false;
    // Dört vuruşta bir halka çıkar; içinden geçen gol iki sayılır.
    _bonus = shots % 4 == 3 ? Offset((rnd.nextBool() ? 1 : -1) * (.45 + rnd.nextDouble() * .3), .45 + rnd.nextDouble() * .3) : null;
  }

  @override
  void down(Offset p) {
    if (_phase == _P.aim && p.dy > goal.bottom) _flick.begin(p);
  }

  @override
  void move(Offset p, double t) => _flick.add(p, t);

  @override
  void up(Offset p, double t) {
    if (_phase != _P.aim || _flick.start == null) return;
    _flick.add(p, t);
    final v = _flick.velocity();
    if (v.dy > -260) return _flick.clear();
    shoot(v, _flick.bend());
  }

  /// [v] parmağın hızı (nokta/saniye), [bend] falso.
  void shoot(Offset v, double bend) {
    shots++;
    final far = _spot.dy - goal.bottom;
    final x = v.dx / -v.dy * far * 1.15 / (goal.width / 2);
    final power = ((-v.dy / size.height) - .55) / 2.6;
    _target = Offset(x.clamp(-2, 2).toDouble(), (power * 1.12).clamp(.04, 1.7).toDouble());
    _curve = bend * .5;
    _flight = (.78 - power * .22).clamp(.5, .8).toDouble();
    // Kaleci zamanla daha iyi okur ve daha hızlı uzanır.
    final skill = min(1.0, score / 18);
    final reads = rnd.nextDouble() < .34 + skill * .4;
    final side = reads ? _target.dx.sign : (rnd.nextDouble() < .42 ? 0.0 : (rnd.nextBool() ? 1.0 : -1.0));
    final reach = .58 + skill * .24 + rnd.nextDouble() * .1;
    _dive = Offset(reads ? _target.dx.clamp(-reach, reach).toDouble() : side * reach * (.6 + rnd.nextDouble() * .4), reads ? _target.dy.clamp(.18, .3 + skill * .4 + rnd.nextDouble() * .18).toDouble() : .2 + rnd.nextDouble() * .45);
    _keeperDelay = .2 - skill * .12;
    _phase = _P.fly;
    _t = 0;
    onEvent?.call('vurus');
  }

  void _arrive() {
    _phase = _P.after;
    _t = 0;
    const post = .035;
    final x = _target.dx.abs(), y = _target.dy;
    final inside = x < 1 - post && y < 1 - post;
    _post = !inside && x < 1 + post * 1.6 && y < 1 + post * 2.4;
    final d = Offset((_target.dx - _dive.dx) * goal.width / 2, (_target.dy - _dive.dy) * goal.height);
    _saved = inside && d.distance < goal.height * .3;
    if (inside && !_saved) {
      final b = _bonus;
      _bonusHit = b != null && Offset((_target.dx - b.dx) * goal.width / 2, (_target.dy - b.dy) * goal.height).distance < goal.height * .24;
      score += _bonusHit ? 2 : 1;
      _cheer = _net = 1;
      say(_bonusHit ? 'Halkadan! +2' : 'GOL!');
      onEvent?.call('file');
      onEvent?.call('tribun');
    } else {
      misses++;
      say(_saved ? 'Kurtardı' : _post ? 'Direk!' : y >= 1 ? 'Üstten dışarı' : 'Dışarı');
      onEvent?.call(_post ? 'direk' : 'kac');
    }
  }

  @override
  void step(double dt) {
    _t += dt;
    _clock += dt;
    _cheer = max(0, _cheer - dt * .8);
    _net = max(0, _net - dt * 1.4);
    if (_phase == _P.fly) {
      _spin += dt * 14;
      if (_t >= _flight) _arrive();
    } else if (_phase == _P.after && _t > 1.15) {
      if (misses >= 3) {
        over = true;
      } else {
        _next();
      }
    }
  }

  @override
  void draw(Canvas canvas, Size s) {
    size = s;
    final g = goal, line0 = g.bottom;
    drawStadium(canvas, s, line0 - 6, _cheer);
    // Reklam panosu ve çim.
    canvas.drawRect(Rect.fromLTWH(0, line0 - 26, s.width, 24), fill(Palet.navy));
    for (var i = 0; i < 4; i++) {
      drawText(canvas, 'BASEBALL', Offset(s.width * (i + .5) / 4, line0 - 14), 15, Palet.cream);
    }
    canvas.drawRect(Rect.fromLTRB(0, line0 - 3, s.width, s.height), fill(const Color(0xFF1F7A3D)));
    var y = line0 - 3, h = 16.0;
    for (var i = 0; y < s.height; i++) {
      if (i.isEven) canvas.drawRect(Rect.fromLTWH(0, y, s.width, h), fill(const Color(0xFF23884A)));
      y += h;
      h *= 1.32;
    }
    final white = line(Colors.white.withValues(alpha: .85), 3);
    canvas.drawLine(Offset(0, line0), Offset(s.width, line0), white);
    final box = Path()
      ..moveTo(-s.width * .02, line0)
      ..moveTo(s.width * .04, line0)
      ..lineTo(-s.width * .06, line0 + (s.height - line0) * .34)
      ..lineTo(s.width * 1.06, line0 + (s.height - line0) * .34)
      ..lineTo(s.width * .96, line0);
    canvas.drawPath(box, white);
    drawShadow(canvas, _spot + Offset(0, _r * .95), 20);

    _drawNet(canvas, g);
    if (_bonus != null && _phase != _P.after) {
      final c = _at(_bonus!), r = g.height * .22 * (1 + .06 * sin(_clock * 6));
      canvas.drawCircle(c, r, line(const Color(0xFFF2B705), 5));
      drawText(canvas, '+2', c, 24, const Color(0xFFF2B705));
    }
    // Direğin arkasına giden top kaleciden önce çizilir.
    final behind = _phase == _P.after && !_saved;
    if (behind) _drawBall(canvas);
    _drawKeeper(canvas, g);
    final posts = line(Colors.white, 7);
    canvas.drawPath(Path()..moveTo(g.left, g.bottom)..lineTo(g.left, g.top)..lineTo(g.right, g.top)..lineTo(g.right, g.bottom), posts);
    if (!behind) _drawBall(canvas);

    if (_phase == _P.aim) {
      final path = _flick.path.toList();
      if (path.length > 1) {
        for (var i = 1; i < path.length; i++) {
          canvas.drawLine(path[i - 1], path[i], line(Palet.cream.withValues(alpha: .15 + .7 * i / path.length), 6));
        }
      } else if (shots == 0) {
        final k = (_clock % 1.4) / 1.4;
        final from = _spot - Offset(0, _r * 1.8);
        canvas.drawLine(from, from - Offset(0, 90 * k), line(Palet.cream.withValues(alpha: 1 - k), 6));
      }
    }
  }

  void _drawNet(Canvas canvas, Rect g) {
    canvas.drawRect(g, fill(const Color(0x33000000)));
    final p = line(Colors.white.withValues(alpha: .34), 1);
    Offset push(double x, double y) {
      final hit = _at(_target), d = (Offset(x, y) - hit).distance;
      return Offset(x, y - _net * 16 * exp(-d * d / 1800));
    }

    for (var i = 0; i <= 18; i++) {
      final path = Path();
      for (var k = 0; k <= 10; k++) {
        final o = push(g.left + g.width * i / 18, g.top + g.height * k / 10);
        k == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(path, p);
    }
    for (var k = 0; k <= 8; k++) {
      final path = Path();
      for (var i = 0; i <= 24; i++) {
        final o = push(g.left + g.width * i / 24, g.top + g.height * k / 8);
        i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(path, p);
    }
  }

  void _drawBall(Canvas canvas) {
    if (_phase == _P.aim) return drawBall(canvas, _spot, _r, Arena.penalti, _spin);
    final end = _saved ? _dive : _target;
    final k = _phase == _P.fly ? (_t / _flight).clamp(0.0, 1.0) : 1.0;
    final to = _at(end);
    var at = Offset.lerp(_spot, to, Curves.easeOut.transform(k))!;
    at += Offset(sin(k * pi) * _curve * size.width * .3, -sin(k * pi) * size.height * .05);
    var r = _r * (1 - .56 * k);
    if (_phase == _P.after) {
      final f = min(1.0, _t / .5);
      if (_saved || _post) {
        at += Offset((_post ? (_target.dx > 0 ? 60 : -60) : -_dive.dx * 40) * f, f * f * 90 + (_saved ? 0 : 0));
        r *= 1 + f * .3;
      } else {
        at = Offset(at.dx, min(at.dy + f * f * 120, max(goal.bottom - r, at.dy)));
      }
    }
    if (_phase == _P.fly) drawShadow(canvas, Offset(at.dx, _spot.dy + (_at(Offset(end.dx, 0)).dy - _spot.dy) * k + r), r * 1.8);
    drawBall(canvas, at, r, Arena.penalti, _spin);
  }

  void _drawKeeper(Canvas canvas, Rect g) {
    final h = g.height * .78;
    var k = 0.0;
    if (_phase == _P.fly) k = ((_t - _keeperDelay) / max(.12, _flight - _keeperDelay)).clamp(0.0, 1.0);
    if (_phase == _P.after) k = 1;
    k = Curves.easeOutCubic.transform(k);
    final idle = _phase == _P.aim ? sin(_clock * 3.2) * .07 : 0.0;
    final hands = Offset.lerp(Offset(idle, .55), _dive, k)!;
    final side = _dive.dx.abs() < .15 ? 0.0 : _dive.dx.sign;
    // Gövde, ellerin gittiği yere uzanır.
    final hand = _at(hands), hips = Offset(g.center.dx + (idle + (_dive.dx - side * .3) * k * .82) * g.width / 2, g.bottom - h * (.46 + (hands.dy - .2).clamp(0, 1) * .42 * k));
    final lean = side * k * 1.25;
    canvas.save();
    drawShadow(canvas, Offset(hips.dx, g.bottom + 2), h * .55);
    canvas.translate(hips.dx, hips.dy);
    canvas.rotate(lean);
    final skin = fill(const Color(0xFFE0AC7E));
    // Bacaklar
    for (final x in [-1.0, 1.0]) {
      final knee = Offset(x * h * (.1 + k * .05), h * .22), foot = Offset(x * h * (.11 + (x == -side ? .2 * k : 0)), h * .45);
      canvas.drawPath(Path()..moveTo(x * h * .06, 0)..lineTo(knee.dx, knee.dy)..lineTo(foot.dx, foot.dy), line(Palet.nightDeep, h * .1));
      canvas.drawCircle(foot, h * .055, fill(Colors.white));
    }
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(0, -h * .17), width: h * .29, height: h * .4), Radius.circular(h * .08)), fill(const Color(0xFFF2B705)));
    drawText(canvas, '1', Offset(0, -h * .18), h * .2, Palet.navy);
    canvas.drawCircle(Offset(0, -h * .46), h * .1, skin);
    canvas.drawArc(Rect.fromCircle(center: Offset(0, -h * .47), radius: h * .1), pi, pi, true, fill(const Color(0xFF3A2414)));
    canvas.restore();
    // Kollar ve eldivenler
    for (final x in [-1.0, 1.0]) {
      final sh = hips + _turn(Offset(x * h * .13, -h * .31), lean);
      final rest = hips + Offset(x * h * .34, -h * (.2 + .05 * sin(_clock * 3.2 + x)));
      final to = Offset.lerp(rest, hand + _turn(Offset(x * h * .07, 0), lean), k)!;
      canvas.drawLine(sh, to, line(const Color(0xFFF2B705), h * .085));
      canvas.drawCircle(to, h * .075, fill(Colors.white));
      canvas.drawCircle(to, h * .075, line(Palet.red, 2));
    }
  }

  static Offset _turn(Offset o, double a) => Offset(o.dx * cos(a) - o.dy * sin(a), o.dx * sin(a) + o.dy * cos(a));
}
