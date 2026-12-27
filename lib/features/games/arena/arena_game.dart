import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/design/bb.dart';

enum Arena {
  penalti('Penaltı', 'Topu parmağınla kaleye doğru savur. Hızlı savurursan yükseğe gider, çok sert vurursan direği aşar. Üç kez kaçırırsan oyun biter.', 'gol', Icons.sports_soccer_rounded),
  beyzbol('Beyzbol vuruşu', 'Top tam önüne gelince ekrana dokun. Ne kadar iyi zamanlarsan top o kadar uzağa gider. Kutunun dışına gelen toplara vurma. 12 atış hakkın var.', 'puan', Icons.sports_baseball_rounded),
  basket('Basket atışı', 'Topu yukarı doğru savur. 45 saniyede olabildiğince çok sayı at. Çembere değmeden giren atış 3 sayıdır.', 'sayı', Icons.sports_basketball_rounded);

  const Arena(this.title, this.how, this.unit, this.icon);
  final String title, how, unit;
  final IconData icon;
}

/// Bir oyunun kuralları ve çizimi. Zamanı ekran verir; oyun yalnızca [tick] ile ilerler.
abstract class ArenaGame extends ChangeNotifier {
  ArenaGame([int? seed]) : rnd = Random(seed);
  final Random rnd;
  int score = 0;
  bool over = false;
  Size size = Size.zero;

  /// Ekranın ortasında kısa süre görünen yazı.
  String flash = '';
  double _flashLeft = 0;

  /// Ses ve titreşim için olaylar: vurus, sopa, file, direk, tribun, duduk, kac.
  void Function(String)? onEvent;

  /// Skor yanındaki bilgi (can, kalan süre, atış).
  String get info;

  void step(double dt);
  void down(Offset p) {}
  void move(Offset p, double t) {}
  void up(Offset p, double t) {}
  void draw(Canvas canvas, Size size);

  void say(String text, [double seconds = 1.1]) {
    flash = text;
    _flashLeft = seconds;
  }

  double get flashPart => (_flashLeft / .35).clamp(0, 1);

  void tick(double dt) {
    if (size.isEmpty) return;
    if (_flashLeft > 0) {
      _flashLeft -= dt;
      if (_flashLeft <= 0) flash = '';
    }
    step(dt);
    notifyListeners();
  }
}

/// Parmağın son anlardaki hızı.
class Flick {
  final _p = <(Offset, double)>[];
  Offset? get start => _p.firstOrNull?.$1;
  Offset? get last => _p.lastOrNull?.$1;
  Iterable<Offset> get path => _p.map((x) => x.$1);
  void begin(Offset p) => _p
    ..clear()
    ..add((p, 0));
  void add(Offset p, double t) {
    if (_p.isNotEmpty) _p.add((p, t));
  }

  void clear() => _p.clear();

  Offset velocity() {
    if (_p.length < 2) return Offset.zero;
    final end = _p.last;
    var from = _p.first;
    for (final x in _p.reversed) {
      from = x;
      if (end.$2 - x.$2 > .11) break;
    }
    final dt = max(end.$2 - from.$2, .016);
    return (end.$1 - from.$1) / dt;
  }

  /// Yolun ortasının düz çizgiden sapması: falso. -1 sol, 1 sağ.
  double bend() {
    if (_p.length < 4) return 0;
    final a = _p.first.$1, b = _p.last.$1, m = _p[_p.length ~/ 2].$1;
    final d = b - a;
    if (d.distance < 20) return 0;
    return (((m.dx - a.dx) * d.dy - (m.dy - a.dy) * d.dx) / d.distance / d.distance * 4).clamp(-1, 1).toDouble();
  }
}

// ------------------------------------------------------------ Ortak çizimler

Paint fill(Color c) => Paint()..color = c;
Paint line(Color c, double w) => Paint()
  ..color = c
  ..strokeWidth = w
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

/// Gece maçı: gökyüzü, ışıklar ve tribün. [bottom] sahanın başladığı yer.
void drawStadium(Canvas canvas, Size s, double bottom, double cheer) {
  final sky = Rect.fromLTWH(0, 0, s.width, bottom);
  canvas.drawRect(sky, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(0, bottom), const [Color(0xFF03101E), Color(0xFF0B2A4A)]));
  final top = bottom * .42;
  final stand = Path()
    ..moveTo(0, top)
    ..quadraticBezierTo(s.width / 2, top + bottom * .13, s.width, top)
    ..lineTo(s.width, bottom)
    ..lineTo(0, bottom)
    ..close();
  canvas.drawPath(stand, fill(const Color(0xFF12304F)));
  final r = Random(4);
  const shirts = [Palet.cream, Color(0xFFE9EEF3), Palet.red, Color(0xFFF2B705), Color(0xFF7FA6CC), Color(0xFF52657A)];
  final gap = s.width / 26;
  for (var row = 0; row < 40; row++) {
    final y = top + gap * .9 + row * gap * .82;
    if (y > bottom) break;
    for (var i = -1; i < 28; i++) {
      final x = i * gap + (row.isOdd ? gap / 2 : 0) + (r.nextDouble() - .5) * 3;
      final c = shirts[r.nextInt(shirts.length)], jump = cheer * r.nextDouble() * 9, dim = .28 + r.nextDouble() * .3;
      final mid = (x / s.width - .5) * 2, at = Offset(x, y + bottom * .065 * (1 - mid * mid) - jump);
      if (at.dy > bottom) continue;
      canvas.drawCircle(at, gap * .26, fill(c.withValues(alpha: dim)));
    }
  }
  for (final x in [.27, .73]) {
    final at = Offset(s.width * x, bottom * .17);
    canvas.drawCircle(at, s.width * .34, Paint()..shader = ui.Gradient.radial(at, s.width * .34, const [Color(0x4DFFF6DD), Color(0x00FFF6DD)]));
    for (var i = 0; i < 6; i++) {
      canvas.drawCircle(at + Offset((i % 3 - 1) * 9, (i ~/ 3) * 9), 3.4, fill(const Color(0xFFFFF6DD)));
    }
  }
}

void drawBall(Canvas canvas, Offset at, double r, Arena kind, double spin) {
  canvas.save();
  canvas.translate(at.dx, at.dy);
  canvas.rotate(spin);
  final o = Rect.fromCircle(center: Offset.zero, radius: r);
  final base = kind == Arena.basket ? const Color(0xFFD9722B) : Colors.white;
  canvas.drawCircle(Offset.zero, r, fill(base));
  canvas.save();
  canvas.clipPath(Path()..addOval(o));
  switch (kind) {
    case Arena.penalti:
      for (var i = 0; i < 6; i++) {
        final a = i * pi / 3, c = i == 0 ? Offset.zero : Offset(cos(a), sin(a)) * r * .92, q = r * (i == 0 ? .36 : .33);
        final p = Path();
        for (var k = 0; k < 5; k++) {
          final v = c + Offset(cos(k * 2 * pi / 5 + a), sin(k * 2 * pi / 5 + a)) * q;
          k == 0 ? p.moveTo(v.dx, v.dy) : p.lineTo(v.dx, v.dy);
        }
        canvas.drawPath(p..close(), fill(Palet.navy));
      }
    case Arena.beyzbol:
      final w = line(Palet.red, max(1, r * .09));
      for (final k in [-1.0, 1.0]) {
        canvas.drawArc(Rect.fromCircle(center: Offset(k * r * 1.28, 0), radius: r * .92), k < 0 ? -.95 : pi - .95, 1.9, false, w);
        for (var i = -3; i <= 3; i++) {
          final a = (k < 0 ? 0 : pi) + i * .25, c = Offset(k * r * 1.28, 0) + Offset(cos(a), sin(a)) * r * .92;
          canvas.drawLine(c - Offset(r * .1, r * .05), c + Offset(r * .1, -r * .05), w);
        }
      }
    case Arena.basket:
      final w = line(const Color(0xFF3A1D0B), max(1.2, r * .07));
      canvas.drawLine(Offset(-r, 0), Offset(r, 0), w);
      canvas.drawLine(Offset(0, -r), Offset(0, r), w);
      for (final k in [-1.0, 1.0]) {
        canvas.drawCircle(Offset(k * r * 1.25, 0), r * .82, w);
      }
  }
  canvas.restore();
  canvas.rotate(-spin);
  canvas.drawCircle(Offset.zero, r, Paint()..shader = ui.Gradient.radial(Offset(-r * .35, -r * .4), r * 1.5, const [Color(0x40FFFFFF), Color(0x00000000), Color(0x73000000)], const [0, .45, 1]));
  canvas.restore();
}

void drawShadow(Canvas canvas, Offset at, double w) => canvas.drawOval(Rect.fromCenter(center: at, width: w, height: w * .28), fill(const Color(0x55000000)));

void drawText(Canvas canvas, String text, Offset center, double size, Color color, {double alpha = 1, double maxWidth = double.infinity}) {
  final p = TextPainter(
    text: TextSpan(text: text, style: display(size, color: color.withValues(alpha: alpha)).copyWith(shadows: [Shadow(color: Colors.black.withValues(alpha: .55 * alpha), blurRadius: 14)])),
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.center,
  )..layout();
  canvas.save();
  canvas.translate(center.dx, center.dy);
  if (p.width > maxWidth) canvas.scale(maxWidth / p.width);
  p.paint(canvas, Offset(-p.width / 2, -p.height / 2));
  canvas.restore();
}
