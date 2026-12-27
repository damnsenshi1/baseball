import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/design/bb.dart';
import 'arena_game.dart';

enum _B { ready, windup, pitch, hit, after }

class BaseballGame extends ArenaGame {
  BaseballGame([super.seed]);
  static const total = 12;
  int pitches = 0;
  _B _phase = _B.ready;
  double _t = 0, _clock = 0, _travel = 1, _swing = -1, _cheer = 0, _spin = 0;
  Offset _from = Offset.zero, _to = Offset.zero, _bend = Offset.zero, _land = Offset.zero;
  bool _strike = true, _missed = false;
  String _kind = '';
  double _power = 0;

  @override
  String get info => 'Atış ${min(pitches + (_phase == _B.ready ? 1 : 0), total).clamp(1, total)} / $total';

  Rect get _zone => Rect.fromCenter(center: Offset(size.width / 2, size.height * .66), width: size.width * .3, height: size.height * .15);
  Offset get _mound => Offset(size.width / 2, size.height * .43);
  double get _horizon => size.height * .34;

  @override
  void down(Offset p) => swing();

  /// Vurucu sopayı savurur. Topa en yakın an, topun kutuya vardığı andır.
  void swing() {
    if (_phase != _B.pitch || _swing >= 0 || _missed) return;
    _swing = 0;
    final off = _t - _travel; // eksi: erken
    if (!_strike || off.abs() > .135) {
      _missed = true;
      return;
    }
    final a = off.abs();
    final (points, text) = a < .034 ? (4, 'HOME RUN!') : a < .062 ? (3, 'Üç kale!') : a < .095 ? (2, 'İki kale!') : (1, 'Bir kale');
    score += points;
    _power = points / 4;
    // Erken vuruş sola, geç vuruş sağa gider.
    _land = Offset(size.width * (.5 + off / .135 * .42), _horizon - (points == 4 ? size.height * .16 : -size.height * .03 * (4 - points)));
    _phase = _B.hit;
    _t = 0;
    if (points >= 3) _cheer = 1;
    say(points == 4 ? text : '$text +$points', 1.3);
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
    final z = _zone;
    final level = min(1.0, pitches / total);
    final type = rnd.nextInt(3);
    _kind = const ['Hızlı top', 'Kavisli top', 'Yavaş top'][type];
    _travel = const [.74, .95, 1.22][type] - level * .1;
    _from = _mound + Offset(size.width * .035, -size.height * .075);
    _to = _strike
        ? Offset(z.left + z.width * (.2 + rnd.nextDouble() * .6), z.top + z.height * (.2 + rnd.nextDouble() * .6))
        : Offset(z.center.dx + (rnd.nextBool() ? 1 : -1) * z.width * (.85 + rnd.nextDouble() * .25), z.top + z.height * rnd.nextDouble());
    _bend = type == 1 ? Offset((rnd.nextBool() ? 1 : -1) * size.width * .13, -size.height * .05) : type == 2 ? Offset(0, -size.height * .07) : Offset.zero;
    _phase = _B.pitch;
    _t = 0;
  }

  @override
  void step(double dt) {
    _t += dt;
    _clock += dt;
    _spin += dt * 9;
    if (_swing >= 0) _swing += dt;
    _cheer = max(0, _cheer - dt * .6);
    switch (_phase) {
      case _B.ready:
        if (_t > .7) {
          _phase = _B.windup;
          _t = 0;
        }
      case _B.windup:
        if (_t > .75) _throw();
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
        if (_t > 1.7) _end();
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
  }

  @override
  void draw(Canvas canvas, Size s) {
    size = s;
    final h = _horizon;
    drawStadium(canvas, s, h, _cheer);
    // Dış saha duvarı, çim ve toprak.
    canvas.drawRect(Rect.fromLTWH(0, h - 20, s.width, 22), fill(const Color(0xFF123F2A)));
    canvas.drawRect(Rect.fromLTWH(0, h - 22, s.width, 3), fill(const Color(0xFFF2B705)));
    canvas.drawRect(Rect.fromLTRB(0, h, s.width, s.height), fill(const Color(0xFF237A43)));
    for (var i = 0; i < 9; i++) {
      if (i.isEven) continue;
      final p = Path()
        ..moveTo(s.width * i / 9, h)
        ..lineTo(s.width * (i + 1) / 9, h)
        ..lineTo(s.width * (.5 + ((i + 1) / 9 - .5) * 3.4), s.height)
        ..lineTo(s.width * (.5 + (i / 9 - .5) * 3.4), s.height)
        ..close();
      canvas.drawPath(p, fill(const Color(0xFF298A4D)));
    }
    final dirt = fill(const Color(0xFFB5794A)), home = Offset(s.width / 2, s.height * .84);
    canvas.drawPath(Path()..moveTo(home.dx, home.dy + 60)..lineTo(-s.width * .2, s.height * .5)..quadraticBezierTo(s.width / 2, h + 14, s.width * 1.2, s.height * .5)..close(), dirt);
    canvas.drawPath(Path()..moveTo(home.dx, home.dy - 40)..lineTo(s.width * .06, s.height * .505)..quadraticBezierTo(s.width / 2, h + 44, s.width * .94, s.height * .505)..close(), fill(const Color(0xFF237A43)));
    canvas.drawOval(Rect.fromCenter(center: home, width: s.width * .95, height: s.height * .17), dirt);
    canvas.drawOval(Rect.fromCenter(center: _mound + const Offset(0, 4), width: s.width * .24, height: 20), dirt);
    final chalk = line(Colors.white.withValues(alpha: .9), 3);
    canvas.drawLine(home - const Offset(24, 6), Offset(-s.width * .08, s.height * .5), chalk);
    canvas.drawLine(home + const Offset(24, -6), Offset(s.width * 1.08, s.height * .5), chalk);
    canvas.drawPath(Path()..moveTo(home.dx - 24, home.dy - 8)..lineTo(home.dx + 24, home.dy - 8)..lineTo(home.dx + 24, home.dy + 5)..lineTo(home.dx, home.dy + 18)..lineTo(home.dx - 24, home.dy + 5)..close(), fill(Colors.white));

    _pitcher(canvas);
    final z = _zone;
    canvas.drawRRect(RRect.fromRectAndRadius(z, const Radius.circular(6)), line(Colors.white.withValues(alpha: _phase == _B.pitch ? .75 : .3), 2.5));

    if (_phase == _B.pitch) {
      final k = (_t / _travel).clamp(0.0, 1.18), e = k * k * .55 + k * .45;
      final at = Offset.lerp(_from, _to, e)! + _bend * sin(min(k, 1) * pi);
      final r = size.width * (.012 + .05 * e * e);
      // Varış anını gösteren daralan halka.
      if (_strike && k < 1) canvas.drawCircle(_to, r + (1 - k) * size.width * .2, line(Palet.cream.withValues(alpha: .25 + .6 * k), 3));
      drawBall(canvas, at, r, Arena.beyzbol, _spin);
    } else if (_phase == _B.hit) {
      final k = Curves.easeOut.transform((_t / 1.4).clamp(0.0, 1.0));
      final at = Offset.lerp(_to, _land, k)! - Offset(0, sin(k * pi) * size.height * (.06 + .16 * _power));
      drawBall(canvas, at, size.width * (.062 - .05 * k), Arena.beyzbol, _spin * 2);
    }
    _bat(canvas);
    if (_phase == _B.pitch || _phase == _B.windup) drawText(canvas, _phase == _B.windup ? 'Hazırlan' : _kind, Offset(s.width / 2, s.height * .93), 22, Colors.white.withValues(alpha: .9));
  }

  void _pitcher(Canvas canvas) {
    final m = _mound, u = size.height * .105;
    final wind = _phase == _B.windup ? (_t / .75).clamp(0.0, 1.0) : 0.0, thrown = _phase == _B.pitch ? min(1.0, _t / .18) : (_phase == _B.hit || _phase == _B.after ? 1.0 : 0.0);
    final foot = m, hip = foot - Offset(0, u * .45), neck = hip - Offset(-u * .1 * thrown, u * .42);
    drawShadow(canvas, foot, u * .7);
    final lift = sin(wind * pi) * u * .3;
    canvas.drawLine(hip, foot + Offset(-u * .1, 0), line(Colors.white, u * .13));
    canvas.drawPath(Path()..moveTo(hip.dx, hip.dy)..lineTo(hip.dx + u * .18, hip.dy + u * .2 - lift)..lineTo(hip.dx + u * (.12 + .16 * thrown), foot.dy - lift), line(Colors.white, u * .13));
    canvas.drawLine(hip, neck, line(Palet.red, u * .25));
    canvas.drawCircle(neck - Offset(0, u * .17), u * .12, fill(const Color(0xFFE0AC7E)));
    canvas.drawArc(Rect.fromCircle(center: neck - Offset(0, u * .19), radius: u * .125), pi, pi, true, fill(Palet.navy));
    final a = -.6 - wind * 2.2 + thrown * 3.4;
    final hand = neck + Offset(cos(a) * u * .42, -sin(a) * u * .42 * .9);
    canvas.drawLine(neck + Offset(u * .08, u * .05), hand, line(Palet.red, u * .1));
    canvas.drawCircle(hand, u * .055, fill(const Color(0xFFE0AC7E)));
    canvas.drawLine(neck + Offset(-u * .08, u * .05), neck + Offset(-u * .28, u * .2), line(Palet.red, u * .1));
    canvas.drawCircle(neck + Offset(-u * .3, u * .22), u * .09, fill(const Color(0xFF7A4A22)));
    if (thrown == 0) canvas.drawCircle(hand, u * .05, fill(Colors.white));
  }

  void _bat(Canvas canvas) {
    // Sopa sağ alttan görünür; savrulunca sola döner.
    final k = _swing < 0 ? 0.0 : Curves.easeOutCubic.transform((_swing / .16).clamp(0.0, 1.0));
    final back = _swing > .55 ? ((_swing - .55) / .3).clamp(0.0, 1.0) : 0.0, p = k * (1 - back);
    final pivot = Offset(size.width * .86, size.height * .82), len = size.width * .62;
    canvas.save();
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(-.18 - p * 1.55 + sin(_clock * 3) * .03 * (1 - p));
    final body = Path()
      ..moveTo(-len * .022, 0)
      ..lineTo(-len * .026, -len * .38)
      ..quadraticBezierTo(-len * .06, -len * .6, -len * .06, -len * .94)
      ..quadraticBezierTo(0, -len * 1.02, len * .06, -len * .94)
      ..quadraticBezierTo(len * .06, -len * .6, len * .026, -len * .38)
      ..lineTo(len * .022, 0)
      ..close();
    canvas.drawPath(body.shift(const Offset(5, 5)), fill(const Color(0x44000000)));
    canvas.drawPath(body, Paint()..shader = const LinearGradient(colors: [Color(0xFF8A5527), Color(0xFFD9A066), Color(0xFF8A5527)]).createShader(Rect.fromLTRB(-len * .06, -len, len * .06, 0)));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(-len * .034, -len * .24, len * .068, len * .24), const Radius.circular(5)), fill(Palet.navy));
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(-len * .05, -4, len * .1, 12), const Radius.circular(6)), fill(const Color(0xFF8A5527)));
    for (final y in [-.06, -.16]) {
      canvas.drawCircle(Offset(0, len * y), len * .062, fill(const Color(0xFFE0AC7E)));
    }
    canvas.restore();
  }
}
