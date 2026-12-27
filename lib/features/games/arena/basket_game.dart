import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/design/bb.dart';
import 'arena_game.dart';

class _Shot {
  _Shot(this.from, this.x, this.power);
  final Offset from;

  /// Çember merkezine göre varış: 0 tam orta, 1 çemberin kenarı. [power] 0 iyi, eksi kısa, artı uzun.
  final double x, power;
  double t = 0, spin = 0;
  bool judged = false, good = false, clean = false;
  Offset hit = Offset.zero;
}

class BasketGame extends ArenaGame {
  BasketGame([super.seed]);
  static const seconds = 45.0, _flight = .82;
  double _left = seconds, _clock = 0, _cheer = 0, _netSwing = 0, _hoopX = 0, _ballX = .5, _wait = 0, _go = 0;
  int streak = 0;
  final _flick = Flick();
  final _shots = <_Shot>[];

  @override
  String get info => '${_left.ceil()} sn';

  double get _rim => size.width * .125;
  Offset get _hoop => Offset(size.width * (.5 + _hoopX), size.height * .36);
  Offset get _spot => Offset(size.width * _ballX, size.height * .83);
  double get _r => size.width * .095;

  @override
  void down(Offset p) {
    if (_wait <= 0 && _left > 0 && p.dy > size.height * .5) _flick.begin(p);
  }

  @override
  void move(Offset p, double t) => _flick.add(p, t);

  @override
  void up(Offset p, double t) {
    if (_flick.start == null) return;
    _flick.add(p, t);
    final v = _flick.velocity();
    _flick.clear();
    if (_wait > 0 || _left <= 0 || v.dy > -300) return;
    shoot(v);
  }

  void shoot(Offset v) {
    if (_left <= 0) return;
    final far = _spot.dy - _hoop.dy;
    final x = _spot.dx + v.dx / -v.dy * far;
    // Rahat bir savuruş aralığı tam güçtür; dışına çıktıkça kısa ya da uzun düşer.
    final speed = -v.dy / size.height;
    final power = speed < 1.0 ? (speed - 1.0) * 1.8 : speed > 3.4 ? (speed - 3.4) * .5 : 0.0;
    _shots.add(_Shot(_spot, (x - _hoop.dx) / _rim, power.clamp(-1.2, 1.2).toDouble()));
    _wait = .5;
    onEvent?.call('kac');
  }

  /// Potanın topun varacağı andaki yerine düz atış.
  @visibleForTesting
  Offset testAim() {
    final then = score >= 10 ? sin((_clock + _flight) * (score >= 30 ? 1.7 : 1.05)) * .2 : 0.0;
    final x = size.width * (.5 + then), far = _spot.dy - _hoop.dy;
    return Offset((x - _spot.dx) / far, -1) * size.height * 1.8;
  }

  @override
  void step(double dt) {
    _clock += dt;
    _cheer = max(0, _cheer - dt);
    _netSwing = max(0, _netSwing - dt * 1.8);
    if (_go > 0 || _shots.isNotEmpty || _clock > .6) _go = 1;
    if (_go > 0 && _left > 0) _left = max(0, _left - dt);
    // 10 sayıdan sonra pota yürür, 30'dan sonra hızlanır.
    if (score >= 10 && _left > 0) _hoopX = sin(_clock * (score >= 30 ? 1.7 : 1.05)) * .2;
    if (_wait > 0) {
      _wait -= dt;
      if (_wait <= 0) _ballX = .28 + rnd.nextDouble() * .44;
    }
    for (final s in _shots) {
      s.t += dt;
      s.spin -= dt * 7;
      if (!s.judged && s.t >= _flight) _judge(s);
    }
    _shots.removeWhere((s) => s.t > 1.7);
    if (_left <= 0 && _shots.isEmpty) over = true;
  }

  void _judge(_Shot s) {
    s.judged = true;
    s.hit = _hoop;
    final x = s.x.abs();
    s.clean = x < .34 && s.power.abs() < .05;
    // Çembere çarpan top bazen içeri düşer.
    s.good = s.clean || (x < .62 && s.power.abs() < .22) || (x < .88 && s.power.abs() < .3 && rnd.nextDouble() < .45);
    if (s.good) {
      streak++;
      score += s.clean ? 3 : 2;
      _netSwing = 1;
      _cheer = streak >= 3 ? 1 : .35;
      say(streak >= 3 ? '$streak üst üste!' : s.clean ? 'Tertemiz! +3' : '+2', .8);
      onEvent?.call('file');
      if (streak >= 3) onEvent?.call('tribun');
    } else {
      streak = 0;
      onEvent?.call(x < 1.5 ? 'direk' : 'kac');
      say(s.power < -.2 ? 'Kısa kaldı' : s.power > .2 ? 'Fazla sert' : 'Olmadı', .7);
    }
  }

  Offset _at(_Shot s) {
    if (s.t <= _flight) {
      final k = s.t / _flight;
      final to = _hoop + Offset(s.x * _rim, s.power * -size.height * .1);
      return Offset.lerp(s.from, to, k)! - Offset(0, sin(k * pi) * size.height * .2);
    }
    final f = s.t - _flight;
    if (s.good) return Offset(s.hit.dx + (1 - min(1, f * 5)) * s.x * _rim, s.hit.dy + f * size.height * .28 + f * f * size.height * .55);
    final side = s.x == 0 ? 1.0 : s.x.sign;
    return s.hit + Offset(s.x * _rim + side * f * size.width * .55, s.power * -size.height * .1 - f * size.height * .22 + f * f * size.height * 1.15);
  }

  double _scale(_Shot s) => s.t < _flight ? 1 - .5 * s.t / _flight : .5;

  @override
  void draw(Canvas canvas, Size s) {
    size = s;
    final floor = s.height * .6;
    drawStadium(canvas, s, floor, _cheer);
    canvas.drawRect(Rect.fromLTRB(0, floor, s.width, s.height), Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFB9793F), Color(0xFFE0A964)]).createShader(Rect.fromLTRB(0, floor, s.width, s.height)));
    for (var i = -8; i < 17; i++) {
      canvas.drawLine(Offset(s.width * i / 8, floor), Offset(s.width * (.5 + (i / 8 - .5) * 2.2), s.height), line(const Color(0x22000000), 1.2));
    }
    canvas.drawRect(Rect.fromLTWH(0, floor - 4, s.width, 8), fill(Palet.navy));
    final white = line(Colors.white.withValues(alpha: .85), 3.5);
    canvas.drawPath(Path()..moveTo(s.width * .36, floor + 4)..lineTo(s.width * .22, s.height * .76)..lineTo(s.width * .78, s.height * .76)..lineTo(s.width * .64, floor + 4), white);
    canvas.drawArc(Rect.fromCenter(center: Offset(s.width / 2, s.height * .76), width: s.width * .42, height: s.height * .11), 0, pi, false, white);

    final h = _hoop, rim = _rim;
    // Direk ve pano
    canvas.drawLine(Offset(h.dx, h.dy - 20), Offset(s.width / 2 + (h.dx - s.width / 2) * .7, floor), line(const Color(0xFF2B4058), 12));
    final board = Rect.fromCenter(center: Offset(h.dx, h.dy - rim * .95), width: rim * 4.1, height: rim * 2.5);
    canvas.drawRRect(RRect.fromRectAndRadius(board, const Radius.circular(8)), fill(const Color(0xF2FFFFFF)));
    canvas.drawRRect(RRect.fromRectAndRadius(board, const Radius.circular(8)), line(Palet.navy, 5));
    canvas.drawRect(Rect.fromCenter(center: Offset(h.dx, h.dy - rim * .75), width: rim * 1.6, height: rim * 1.15), line(Palet.red, 4));

    // Önce çemberin arkası, düşen toplar, sonra file ve çemberin önü.
    final oval = Rect.fromCenter(center: h, width: rim * 2, height: rim * .5);
    canvas.drawArc(oval, pi, pi, false, line(const Color(0xFFC9481B), 6));
    void ball(_Shot x) => drawBall(canvas, _at(x), _r * _scale(x), Arena.basket, x.spin);
    for (final x in _shots) {
      if (x.judged && x.good) ball(x);
    }
    final net = line(Colors.white.withValues(alpha: .9), 1.8), low = rim * (1.25 + .35 * sin(_netSwing * pi * 3) * _netSwing);
    for (var i = 0; i <= 8; i++) {
      final a = pi * i / 8, top = h + Offset(-cos(a) * rim, sin(a) * rim * .25);
      final b1 = h + Offset(-cos(pi * (i + 1).clamp(0, 8) / 8) * rim * .55, low), b2 = h + Offset(-cos(pi * (i - 1).clamp(0, 8) / 8) * rim * .55, low);
      canvas.drawLine(top, b1, net);
      canvas.drawLine(top, b2, net);
    }
    canvas.drawArc(oval, 0, pi, false, line(const Color(0xFFE85D26), 6));
    for (final x in _shots) {
      if (!(x.judged && x.good)) ball(x);
    }

    if (_wait <= 0 && _left > 0) {
      drawShadow(canvas, _spot + Offset(0, _r * 1.05), _r * 1.8);
      final path = _flick.path;
      final lift = path.length > 1 ? Offset(0, (path.last.dy - path.first.dy).clamp(-40, 0) * .3) : Offset.zero;
      drawBall(canvas, _spot + lift, _r, Arena.basket, 0);
      if (score == 0 && _shots.isEmpty && path.length < 2) {
        final k = (_clock % 1.3) / 1.3, from = _spot - Offset(0, _r * 1.5);
        canvas.drawLine(from, from - Offset(0, 80 * k), line(Palet.navy.withValues(alpha: 1 - k), 6));
      }
    }
    if (_left > 0 && _left <= 5) drawText(canvas, '${_left.ceil()}', Offset(s.width / 2, s.height * .7), 90, Colors.white, alpha: .5);
  }
}
