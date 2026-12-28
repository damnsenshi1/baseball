import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/design/bb.dart';

enum Arena {
  penalti('Penaltı', 'Parmağını toptan kaleye çek, nerede bırakırsan top oraya gider. Kavisli çekersen aynı kavisi alır, hızlı çekersen sert gider. Üç kez kaçırırsan oyun biter.', 'puan', Icons.sports_soccer_rounded),
  frikik('Frikik', 'Parmağını toptan kaleye çek, nerede bırakırsan top oraya gider. Barajın yanından kavisle dolan ya da yavaş çekip üstünden aşır. Sekiz frikik var.', 'puan', Icons.sports_soccer_rounded),
  kaleci('Kaleci', 'Eldivenler sende. Parmağını ekranda gezdir, gelen şutun önüne geç. Altın top iki kat sayılır. Üç gol yersen oyun biter.', 'puan', Icons.back_hand_rounded),
  beyzbol('Beyzbol vuruşu', 'Top tam önüne gelince ekrana dokun. Ne kadar iyi zamanlarsan top o kadar uzağa gider. Kutunun dışına gelen toplara vurma. 12 atış hakkın var.', 'puan', Icons.sports_baseball_rounded),
  basket('Basket atışı', 'Topu yukarı doğru savur. 45 saniyede olabildiğince çok sayı at. Çembere değmeden giren atış 3 sayıdır.', 'sayı', Icons.sports_basketball_rounded);

  const Arena(this.title, this.how, this.unit, this.icon);
  final String title, how, unit;
  final IconData icon;
}

/// Bir oyunun kuralları ve çizimi. Zamanı ekran verir; oyun yalnızca [tick] ile ilerler.
abstract class ArenaGame extends ChangeNotifier {
  ArenaGame([int? seed, this.level = 2]) : rnd = Random(seed);
  final Random rnd;

  /// 1 kolay, 2 orta, 3 zor. Puan bununla çarpılır.
  final int level;
  int score = 0;

  /// Kapak resmi: ipuçları çizilmez.
  bool cover = false;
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
    // Parmağın değdiği anın saati ilk hareketle öğrenilir.
    if (_p.length == 1) _p[0] = (_p[0].$1, t - .012);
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

  /// Yolun başı ile sonu arasındaki yön, bırakma anındaki hızla.
  Offset throwing() {
    final v = velocity().distance, d = _p.length < 2 ? Offset.zero : _p.last.$1 - _p.first.$1;
    return d.distance < 1 ? Offset.zero : d / d.distance * v;
  }

  /// Kavis: yolun düz çizgiden en çok ayrıldığı yer, boyuna oranla. Eksi sol, artı sağ.
  double bend() {
    if (_p.length < 4) return 0;
    final a = _p.first.$1, d = _p.last.$1 - a, l = d.distance;
    if (l < 20) return 0;
    var most = 0.0;
    for (final (p, _) in _p) {
      final m = p - a, k = (m.dy * d.dx - m.dx * d.dy) / l / l;
      if (k.abs() > most.abs()) most = k;
    }
    return most.abs() < .03 ? 0 : most.clamp(-.6, .6).toDouble();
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
