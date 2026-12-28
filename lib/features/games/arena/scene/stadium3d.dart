import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../../../core/design/bb.dart';
import '../arena_game.dart' show drawText, fill, line;
import 'scene3d.dart';

class _Seat {
  _Seat(this.at, this.shirt, this.skin, this.phase, this.dim);
  final V3 at;
  final int shirt, skin;
  final double phase, dim;
}

class _Bit {
  _Bit(this.p, this.v, this.color, this.turn);
  V3 p, v;
  final int color;
  double turn, life = 0;
}

/// Gece maçının oynandığı stat: gökyüzü, tribünler, projektörler ve konfeti.
class Stadium {
  Stadium({double back = -9, double width = 60, double side = 34, double far = 70, int rows = 15, this.low = 1.3, this.seat = 1}) {
    final r = Random(11);
    void stand(V3 o, V3 along, V3 out, double half, int rows) {
      _stands.add((o, along, out, half, rows));
      for (var i = rows - 1; i >= 0; i--) {
        for (var x = -half + (i.isOdd ? .42 * seat : 0); x < half; x += .84 * seat) {
          if (r.nextDouble() < .07) continue;
          final shirt = _shirts[r.nextInt(_shirts.length)], dim = .5 + r.nextDouble() * .3 - i * .012;
          _seats.add(_Seat(o + along * (x + (r.nextDouble() - .5) * .2) + out * ((i * .95 + .4) * seat) + V3(0, low + i * .62 * seat, 0), Scene.shade(shirt, V3.up, 0, dim * .82), Scene.shade(_skins[r.nextInt(_skins.length)], V3.up, 0, dim * .9), r.nextDouble() * 6.28, dim));
        }
      }
    }

    stand(V3(0, 0, far), const V3(1, 0, 0), const V3(0, 0, 1), width * .5, rows - 4);
    stand(V3(-side, 0, 20), const V3(0, 0, 1), const V3(-1, 0, 0), 32, rows - 3);
    stand(V3(side, 0, 20), const V3(0, 0, 1), const V3(1, 0, 0), 32, rows - 3);
    stand(V3(0, 0, back), const V3(1, 0, 0), const V3(0, 0, -1), width * .5, rows);
  }
  final double low;

  /// Uzaktaki tribünde seyirciler iri çizilir; sayı artmaz.
  final double seat;
  final _seats = <_Seat>[];
  final _stands = <(V3, V3, V3, double, int)>[];
  final _bits = <_Bit>[];
  final _r = Random(5);
  static const _shirts = [0xFFFDECCD, 0xFFE9EEF3, 0xFFB3261E, 0xFFF2B705, 0xFF3A6EA5, 0xFF1C4468, 0xFF52657A, 0xFFB3261E, 0xFFFDECCD];
  static const _skins = [0xFFE0AC7E, 0xFFC68A5C, 0xFFF0C8A0, 0xFF8A5A3A];

  void party(V3 at, {int count = 90, double power = 1}) {
    const colors = [0xFFFDECCD, 0xFFB3261E, 0xFFF2B705, 0xFFFFFFFF, 0xFF3A6EA5];
    for (var i = 0; i < count; i++) {
      final a = _r.nextDouble() * 6.28, k = (.4 + _r.nextDouble()) * power;
      _bits.add(_Bit(at, V3(cos(a) * 3.2 * k, (3.5 + _r.nextDouble() * 5) * power, sin(a) * 2.4 * k), colors[_r.nextInt(5)], _r.nextDouble() * 6));
    }
  }

  void step(double dt) {
    for (final b in _bits) {
      b
        ..life += dt
        ..turn += dt * 7
        ..v = V3(b.v.x * (1 - dt * 1.4), b.v.y * (1 - dt * 1.1) - 6 * dt, b.v.z * (1 - dt * 1.4))
        ..p = b.p + b.v * dt;
    }
    _bits.removeWhere((b) => b.life > 3 || b.p.y < 0);
  }

  void drawConfetti(Scene s) {
    for (final b in _bits) {
      s.card(b.p, .09, .13 * cos(b.turn).abs() + .02, b.color, tilt: b.turn * .6);
    }
    s.flush(sort: false);
  }

  /// Gökyüzü, tribün ve seyirci. [cheer] 0-1.
  void draw(Scene s, double clock, double cheer) {
    final c = s.canvas, size = s.size;
    c.drawRect(Offset.zero & size, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, size.height * .5), const [Color(0xFF020B16), Color(0xFF0C2C4E)]));
    for (final (o, a, out, half, rows) in _stands) {
      if ((s.camera.pos - o).dot(out) > 0) continue;
      final top = V3(0, low + (rows * .62 + .4) * seat, 0), b = out * ((rows * .95 + .8) * seat);
      s.face([o - a * half + V3(0, low - .3, 0), o + a * half + V3(0, low - .3, 0), o + a * half + b + top, o - a * half + b + top], fill(const Color(0xFF0B2036)));
      // Çatı ve ön duvar.
      final roof = V3(0, top.y + 3.2 * seat, 0);
      s.face([o - a * half + b + roof, o + a * half + b + roof, o + a * half + out * 3 + roof + V3.up * 1.2, o - a * half + out * 3 + roof + V3.up * 1.2], fill(const Color(0xFF06131F)));
      s.face([o - a * half + b + top, o + a * half + b + top, o + a * half + b + roof, o - a * half + b + roof], fill(const Color(0xFF081A2C)));
      s.face([o - a * half, o + a * half, o + a * half + V3(0, low - .2, 0), o - a * half + V3(0, low - .2, 0)], fill(const Color(0xFF122E4B)));
    }
    for (final x in _seats) {
      final d = s.depth(x.at);
      if (d < 2) continue;
      final jump = cheer * max(0.0, sin(clock * 9 + x.phase)) * .34 * seat + sin(clock * 1.4 + x.phase) * .02;
      final at = x.at + V3(0, jump, 0);
      s.card(at + V3(0, .32 * seat, 0), .44 * seat, .6 * seat, x.shirt);
      if (cheer > .25 && x.phase > 2) {
        s.card(at + V3(-.24 * seat, .82 * seat, 0), .1 * seat, .46 * seat, x.shirt, tilt: .2);
        s.card(at + V3(.24 * seat, .82 * seat, 0), .1 * seat, .46 * seat, x.shirt, tilt: -.2);
      }
      s.dot(at + V3(0, .76 * seat, 0), .25 * seat, .3 * seat, x.skin);
    }
    s.flush(sort: false);
    // Projektörler ve telefon ışıkları.
    for (final (o, a, out, half, rows) in _stands) {
      if ((s.camera.pos - o).dot(out) > 0) continue;
      for (final k in [-.62, -.21, .21, .62]) {
        final at = o + a * (half * .5 * k) + out * (rows * .55 * seat) + V3(0, low + (rows * .62 + 4.6) * seat, 0), p = s.project(at);
        if (p == null || p.dx < -80 || p.dx > size.width + 80) continue;
        final r = s.scaleAt(at) * 5.2 * seat;
        c.drawCircle(p, r, Paint()..shader = ui.Gradient.radial(p, r, const [Color(0x66FFF6DD), Color(0x22FFF6DD), Color(0x00FFF6DD)], const [0, .35, 1]));
        for (var i = 0; i < 8; i++) {
          c.drawCircle(p + Offset((i % 4 - 1.5) * r * .11, (i ~/ 4 - .5) * r * .11), r * .045, fill(const Color(0xFFFFFBEF)));
        }
      }
    }
    if (cheer > .1) {
      for (var i = 0; i < 14; i++) {
        final x = _seats[_r.nextInt(_seats.length)], p = s.project(x.at + const V3(0, .7, 0));
        if (p != null) c.drawCircle(p, 1.6 + _r.nextDouble() * 2.4, fill(Color.fromRGBO(255, 255, 255, .9 * cheer)));
      }
    }
  }
}

/// Yazılı reklam panoları. [x0]-[x1] arası, [z]'de.
void drawBoards(Scene s, double z, double x0, double x1, {double h = .95, double facing = 1, double w = 5.2}) {
  if ((s.camera.pos.z - z) * facing <= 0) return;
  const colors = [Palet.navy, Palet.cream, Palet.red];
  for (var i = 0, x = x0; x < x1; i++, x += w) {
    final on = colors[i % 3];
    s.face([V3(x, 0, z), V3(x + w - .04, 0, z), V3(x + w - .04, h, z), V3(x, h, z)], fill(on));
    s.onPlane(V3(x + w / 2, h / 2, z), V3(w / 520 * facing, 0, 0), V3(0, -w / 520, 0), (c) => drawText(c, i % 3 == 2 ? 'SPORSEVERLER' : 'BASEBALL', Offset.zero, 66, i % 3 == 1 ? Palet.navy : Palet.cream, maxWidth: 440));
  }
  s.stripe(V3(x0, h, z), V3(x1, h, z), .05, fill(const Color(0xFFDDE5EC)));
}

final _grassA = fill(const Color(0xFF1E7A3C)), _grassB = fill(const Color(0xFF268A47));
final _blades = () {
  final r = Random(2);
  return [for (var i = 0; i < 420; i++) (r.nextDouble() * 2 - 1, r.nextDouble(), r.nextDouble())];
}();

/// Biçilmiş çim ve kale önü çizgileri. Kale çizgisi z=0, ortası x=0.
void drawPitch(Scene s, {bool box = true, V3? near}) {
  s.ground(-60, -12, 60, 80, _grassA);
  for (var i = -2; i < 14; i++) {
    if (i.isEven) s.ground(-60, i * 4.125, 60, (i + 1) * 4.125, _grassB);
  }
  final white = fill(const Color(0xE6FFFFFF));
  if (box) {
    s.stripe(const V3(-45, 0, 0), const V3(45, 0, 0), .12, white);
    for (final (x, z) in const [(9.16, 5.5), (20.16, 16.5)]) {
      for (final k in [-1.0, 1.0]) {
        s.stripe(V3(x * k, 0, 0), V3(x * k, 0, z), .12, white);
      }
      s.stripe(V3(-x - .06, 0, z), V3(x + .06, 0, z), .12, white);
    }
    s.groundArc(const V3(0, 0, 11), 9.15, .925, pi - .925, .12, white);
    s.face([for (var i = 0; i < 20; i++) V3(cos(i * pi / 10) * .11, 0, 11 + sin(i * pi / 10) * .11)], white);
  }
  if (near != null) {
    // Topun çevresinde seçilen çim yaprakları.
    for (final (x, z, h) in _blades) {
      final a = near + V3(x * 3.2, 0, 1.6 - z * 5);
      s.segment(a, a + V3(x * .02, .02 + h * .035, 0));
    }
    s.drawSegments(line(const Color(0x3A0A3A1A), 1.4));
  }
}

/// Kale direkleri ve filesi.
class Goal {
  Goal({this.half = 3.66, this.height = 2.44, this.deep = 1.9, this.parts = 8});

  /// Üst direğin parça sayısı; önünden kaleci geçiyorsa çok parça doğru sıralanır.
  final int parts;
  final double half, height, deep;

  /// Topun fileye çarptığı yer ve sarsıntı (0-1).
  V3 hit = V3.zero;
  double swing = 0, _time = 0;

  void step(double dt) {
    swing = max(0, swing - dt * .9);
    _time += dt;
  }

  V3 _push(V3 v) {
    if (swing <= 0) return v;
    final d = (v - hit).length, k = exp(-d * d / .9) * swing, w = cos(_time * 15) * .25 + .75;
    return v + V3(0, 0, -k * .75 * w);
  }

  void drawNet(Scene s) {
    final z = -deep, top = height, zt = -deep * .45;
    const nx = 26, ny = 9;
    void grid(V3 Function(double u, double v) at, int nu, int nv) {
      for (var i = 0; i <= nu; i++) {
        for (var j = 0; j < nv; j++) {
          s.segment(_push(at(i / nu, j / nv)), _push(at(i / nu, (j + 1) / nv)));
        }
      }
      for (var j = 0; j <= nv; j++) {
        for (var i = 0; i < nu; i += 1) {
          s.segment(_push(at(i / nu, j / nv)), _push(at((i + 1) / nu, j / nv)));
        }
      }
    }

    // Arka, üst ve yanlar.
    grid((u, v) => V3(-half + 2 * half * u, top * (1 - v), zt + (z - zt) * v), nx, ny);
    grid((u, v) => V3(-half + 2 * half * u, top, zt * v), nx, 3);
    for (final k in [-half, half]) {
      grid((u, v) => V3(k, top * (1 - v), (zt + (z - zt) * v) * u), 5, ny);
    }
    s.drawSegments(line(const Color(0x66FFFFFF), 1));
  }

  void drawPosts(Scene s) {
    const r = .062, w = 0xFFFFFFFF;
    for (final k in [-half - r, half + r]) {
      s.limb(V3(k, 0, 0), V3(k, height + r, 0), r, r, w, shine: .5);
      s.limb(V3(k, height + r, 0), V3(k, height, -deep * .45), .03, .03, 0xFFD7DEE5);
    }
    // Üst direk parçalı; kaleciyle doğru sıralansın.
    final long = (half + r) * 2 / parts;
    for (var i = 0; i < parts; i++) {
      final a = -half - r + i * long;
      s.limb(V3(a, height + r, 0), V3(a + long, height + r, 0), r, r, w, shine: .5);
    }
  }

  void shadows(Scene s) {
    for (final k in [-half, half]) {
      s.shadow(V3(k, 0, 0), V3(k, height, 0), .07);
    }
    s.shadow(V3(-half, height, 0), V3(half, height, 0), .07);
  }
}

/// Topun ardında kalan iz.
void drawTrail(Scene s, List<V3> path, double r, Color color) {
  for (var i = 1; i < path.length; i++) {
    final a = s.project(path[i - 1]), b = s.project(path[i]), k = i / path.length;
    if (a == null || b == null) continue;
    s.canvas.drawLine(a, b, line(color.withValues(alpha: .55 * k * k), max(1, s.scaleAt(path[i]) * r * 1.5 * k)));
  }
}

/// Kenarlara doğru koyulaşma.
void drawVignette(Canvas c, Size s) => c.drawRect(Offset.zero & s, Paint()..shader = ui.Gradient.radial(Offset(s.width / 2, s.height * .5), s.height * .66, const [Color(0x00000000), Color(0x00000000), Color(0x8C020B16)], const [0, .6, 1]));
