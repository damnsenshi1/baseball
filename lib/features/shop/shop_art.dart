import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/design/bb.dart';

const _gold = [Color(0xFFFFF3C4), Color(0xFFF2C94C), Color(0xFFB7791F), Color(0xFFFBE08A), Color(0xFF9C6412)];

/// İki renkli ürünlerin renkleri. Kulüp adı ve arması kullanılmaz.
const _pairs = <String, (Color, Color)>{
  'fb': (Color(0xFF0B1F5C), Color(0xFFFFD400)),
  'gs': (Color(0xFFA90432), Color(0xFFFFB511)),
  'bjk': (Color(0xFF111111), Color(0xFFF4F4F4)),
  'bordo': (Color(0xFF7B1733), Color(0xFF4FB3E8)),
  'yesil': (Color(0xFF117A43), Color(0xFFF6FBF7)),
};
(Color, Color)? _pair(String code) => _pairs[code.split('_').first];

Paint _fill(Color c) => Paint()..color = c;
Paint _line(Color c, double w) => Paint()
  ..color = c
  ..strokeWidth = w
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;
Offset _dir(double a) => Offset(cos(a), sin(a));

/// Hareketli çerçeveler. Diğerleri tek kez çizilir, pil harcamaz.
bool frameMoves(String code) => const {'fire_frame', 'neon_frame', 'yildirim_frame', 'champ_frame', 'tac_frame', 'gece_kosusu_frame'}.contains(code);

/// Profil resmi ve takılı çerçevesi. Kapladığı alan resmin 1,36 katıdır.
class FramedAvatar extends StatefulWidget {
  const FramedAvatar({super.key, required this.frame, required this.child, required this.size, this.animate = true});
  final String frame;
  final Widget child;
  final double size;
  final bool animate;
  static const scale = 1.36;
  static bool has(String frame) => _frames.contains(frame);
  static const _frames = {'streak_frame', 'fb_frame', 'gs_frame', 'bjk_frame', 'bordo_frame', 'yesil_frame', 'dikis_frame', 'basket_frame', 'pist_frame', 'fire_frame', 'neon_frame', 'yildirim_frame', 'champ_frame', 'tac_frame', 'gece_kosusu_frame'};
  @override
  State<FramedAvatar> createState() => _FramedAvatarState();
}

class _FramedAvatarState extends State<FramedAvatar> with SingleTickerProviderStateMixin {
  AnimationController? _c;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(FramedAvatar old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.animate && frameMoves(widget.frame) && !MediaQuery.disableAnimationsOf(context)) {
      (_c ??= AnimationController(vsync: this, duration: const Duration(seconds: 6))).repeat();
    } else {
      _c?.stop();
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final out = widget.size * FramedAvatar.scale, surface = Theme.of(context).colorScheme.surface;
    if (!FramedAvatar.has(widget.frame)) return SizedBox.square(dimension: out, child: Align(alignment: Alignment.centerLeft, child: widget.child));
    return SizedBox.square(
      dimension: out,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _FramePainter(widget.frame, _c),
          // Saydam resimlerin arkasından çerçeve görünmesin.
          child: Center(child: Container(width: widget.size, height: widget.size, decoration: BoxDecoration(shape: BoxShape.circle, color: surface), alignment: Alignment.center, child: widget.child)),
        ),
      ),
    );
  }
}

class _FramePainter extends CustomPainter {
  _FramePainter(this.code, this.time) : super(repaint: time);
  final String code;
  final Animation<double>? time;

  @override
  void paint(Canvas canvas, Size s) {
    final t = time?.value ?? .12, c = s.center(Offset.zero), unit = s.width / FramedAvatar.scale;
    final inner = unit / 2, w = unit * .085, r = inner + w / 2 + unit * .008;
    void ring(Paint p, [double? radius]) => canvas.drawCircle(c, radius ?? r, p);
    Shader sweep(List<Color> colors, [double turn = 0]) => ui.Gradient.sweep(c, colors, [for (var i = 0; i < colors.length; i++) i / (colors.length - 1)], TileMode.clamp, 0, 2 * pi, (Matrix4.translationValues(c.dx, c.dy, 0)..rotateZ(turn)..translateByDouble(-c.dx, -c.dy, 0, 1)).storage);
    final pair = _pair(code);
    if (pair != null) {
      // Atkı dokusu: iki renk dilimler ve ince kenarlar.
      const n = 16;
      for (var i = 0; i < n; i++) {
        canvas.drawArc(Rect.fromCircle(center: c, radius: r), i * 2 * pi / n - pi / 2, 2 * pi / n + .01, false, _line(i.isEven ? pair.$1 : pair.$2, w)..strokeCap = StrokeCap.butt);
      }
      ring(_line(pair.$1, unit * .016), r + w / 2);
      ring(_line(Colors.black.withValues(alpha: .18), unit * .008), r - w / 2);
      return;
    }
    switch (code) {
      case 'streak_frame':
        ring(_line(const Color(0xFF16A3B8), w)..shader = sweep(const [Color(0xFF16A3B8), Palet.navy, Color(0xFF16A3B8)]));
        for (var i = 0; i < 24; i++) {
          final d = _dir(i * pi / 12);
          canvas.drawLine(c + d * (r - w * .22), c + d * (r + w * .22), _line(Colors.white.withValues(alpha: .75), unit * .012));
        }
      case 'dikis_frame':
        ring(_line(const Color(0xFFFBF7EF), w * 1.25));
        ring(_line(const Color(0xFFD9CFBE), unit * .008), r + w * .62);
        ring(_line(const Color(0xFFD9CFBE), unit * .008), r - w * .6);
        for (var i = 0; i < 40; i++) {
          final a = i * 2 * pi / 40, d = _dir(a), tip = _dir(a + .07);
          canvas.drawLine(c + d * r, c + tip * (r + w * .4), _line(Palet.red, unit * .018));
          canvas.drawLine(c + d * r, c + tip * (r - w * .4), _line(Palet.red, unit * .018));
        }
      case 'basket_frame':
        for (var i = 0; i < 20; i++) {
          final a = i * pi / 10;
          canvas.drawArc(Rect.fromCircle(center: c + _dir(a) * (r + w * .55), radius: w * .62), a + pi * .62, pi * .76, false, _line(Colors.white, unit * .016));
          canvas.drawCircle(c + _dir(a) * (r + w * .5), unit * .014, _fill(const Color(0xFFD5DCE4)));
        }
        ring(_line(const Color(0xFFB8420F), w * .82));
        ring(_line(const Color(0xFFF26A1B), w * .5));
        ring(_line(const Color(0xFFFFB07A), w * .12), r - w * .1);
      case 'pist_frame':
        ring(_line(const Color(0xFFB53A24), w * 1.5));
        for (final k in [-.72, -.24, .24, .72]) {
          ring(_line(Colors.white.withValues(alpha: .92), unit * .01), r + w * k);
        }
        for (var i = 0; i < 6; i++) {
          final d = _dir(-pi / 2 + i * .055);
          canvas.drawLine(c + d * (r - w * .74), c + d * (r + w * .74), _line(Colors.white, unit * .012));
        }
      case 'fire_frame':
        const n = 22;
        for (final (scale, color) in const [(1.0, Color(0xFFE23B12)), (.68, Color(0xFFF98A1B)), (.36, Color(0xFFFFD95A))]) {
          final p = Path();
          for (var i = 0; i < n; i++) {
            final a = i * 2 * pi / n - pi / 2;
            final lick = .5 + .5 * sin(t * 2 * pi * (2 + i % 3) + i * 1.9), up = .7 + .3 * -sin(a);
            final h = w * (.75 + 1.15 * lick) * up * scale, half = pi / n * .98, base = r - w * .3;
            final l = c + _dir(a - half) * base, m = c + _dir(a + half) * base, tip = c + _dir(a + .1 * sin(t * 4 * pi + i)) * (base + w * .5 + h);
            p
              ..moveTo(l.dx, l.dy)
              ..quadraticBezierTo((c + _dir(a - half * .9) * (base + h * .6)).dx, (c + _dir(a - half * .9) * (base + h * .6)).dy, tip.dx, tip.dy)
              ..quadraticBezierTo((c + _dir(a + half * .9) * (base + h * .6)).dx, (c + _dir(a + half * .9) * (base + h * .6)).dy, m.dx, m.dy)
              ..close();
          }
          canvas.drawPath(p, _fill(color));
        }
        ring(_line(const Color(0xFFB32408), w * .55), r - w * .22);
        ring(_line(const Color(0xFFFFB03A), unit * .012), r - w * .1);
      case 'neon_frame':
        final glow = sweep(const [Color(0xFFFF2BD6), Color(0xFF7A3CFF), Color(0xFF19E3FF), Color(0xFFFF2BD6)], t * 2 * pi);
        ring(_line(Colors.white, w * 1.5)
          ..shader = glow
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, unit * .045));
        ring(_line(const Color(0xFF10142B), w));
        ring(_line(Colors.white, w * .42)..shader = glow);
        ring(_line(Colors.white.withValues(alpha: .85), unit * .01));
      case 'yildirim_frame':
        ring(_line(const Color(0xFF0D1B3D), w));
        ring(_line(const Color(0xFF3F7BFF), unit * .014), r + w * .5);
        ring(_line(const Color(0xFF3F7BFF), unit * .014), r - w * .5);
        for (var i = 0; i < 5; i++) {
          final power = pow(max(0, sin(t * 2 * pi * 3 + i * 2.4)), 2).toDouble(), from = i * 2 * pi / 5 + (t * 6).floor() * .7;
          final rnd = Random(i * 31 + (t * 24).floor());
          final p = Path();
          for (var k = 0; k <= 7; k++) {
            final o = c + _dir(from + k * .13) * (r + (k == 0 || k == 7 ? 0 : (rnd.nextDouble() - .5) * w * 1.7));
            k == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
          }
          canvas.drawPath(p, _line(const Color(0xFF6FD3FF).withValues(alpha: .35 + .5 * power), unit * .045)..maskFilter = MaskFilter.blur(BlurStyle.normal, unit * .02));
          canvas.drawPath(p, _line(Colors.white.withValues(alpha: .55 + .45 * power), unit * .014));
        }
      case 'gece_kosusu_frame':
        ring(_line(const Color(0xFF131A3A), w));
        ring(_line(Colors.white, w * .7)..shader = sweep(const [Color(0x0019E3FF), Color(0x0019E3FF), Color(0xFF5B6CFF), Color(0xFFBFF3FF)], t * 4 * pi));
        final head = c + _dir(t * 4 * pi) * r;
        canvas.drawCircle(head, w * .8, _fill(const Color(0xAA9BE8FF))..maskFilter = MaskFilter.blur(BlurStyle.normal, w * .5));
        canvas.drawCircle(head, w * .34, _fill(Colors.white));
      case 'champ_frame' || 'tac_frame':
        ring(_line(Colors.white, w)..shader = sweep([..._gold, _gold.first], t * 2 * pi));
        ring(_line(const Color(0xFF8A5A10), unit * .01), r + w * .5);
        ring(_line(const Color(0xFF8A5A10), unit * .01), r - w * .5);
        code == 'champ_frame' ? _laurel(canvas, c, r, w) : _crown(canvas, c, r, w);
        // Gezinen parıltı.
        for (var i = 0; i < 3; i++) {
          final k = (t * 3 + i / 3) % 1, a = -pi / 2 + i * 2.2 + (t * 3 + i / 3).floor() * 1.3;
          _spark(canvas, c + _dir(a) * (r + w * .1), w * .9 * sin(k * pi));
        }
    }
  }

  static void _spark(Canvas canvas, Offset at, double size) {
    if (size <= 0) return;
    final p = Path();
    for (var i = 0; i < 8; i++) {
      final o = at + _dir(i * pi / 4) * (i.isEven ? size : size * .18);
      i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(p..close(), _fill(Colors.white));
  }

  static void _laurel(Canvas canvas, Offset c, double r, double w) {
    for (final side in [-1.0, 1.0]) {
      for (var i = 0; i < 9; i++) {
        final a = pi / 2 - side * (.22 + i * .27), at = c + _dir(a) * (r + w * .42);
        for (final out in [-.55, .75]) {
          canvas.save();
          canvas.translate(at.dx, at.dy);
          canvas.rotate(a - side * (pi / 2 + out * -side * -.0) - side * out * .75);
          final len = w * (1.55 - i * .06), leaf = Path()
            ..moveTo(0, 0)
            ..quadraticBezierTo(len * .5, -w * .42, len, 0)
            ..quadraticBezierTo(len * .5, w * .42, 0, 0);
          canvas.drawPath(leaf, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(len, 0), const [Color(0xFFB7791F), Color(0xFFFFE08A)]));
          canvas.drawPath(leaf, _line(const Color(0xFF8A5A10), w * .07));
          canvas.restore();
        }
      }
    }
    canvas.drawCircle(c + Offset(0, r + w * .35), w * .55, _fill(Palet.red));
    canvas.drawCircle(c + Offset(0, r + w * .35), w * .55, _line(const Color(0xFFFFE08A), w * .16));
  }

  static void _crown(Canvas canvas, Offset c, double r, double w) {
    final base = c.dy - r - w * .1, half = w * 3.1, h = w * 2.5;
    final p = Path()
      ..moveTo(c.dx - half, base)
      ..lineTo(c.dx - half * 1.12, base - h * .62)
      ..lineTo(c.dx - half * .52, base - h * .26)
      ..lineTo(c.dx, base - h * .92)
      ..lineTo(c.dx + half * .52, base - h * .26)
      ..lineTo(c.dx + half * 1.12, base - h * .62)
      ..lineTo(c.dx + half, base)
      ..quadraticBezierTo(c.dx, base + w * .55, c.dx - half, base)
      ..close();
    canvas.drawPath(p.shift(Offset(0, w * .18)), _fill(const Color(0x55000000)));
    canvas.drawPath(p, Paint()..shader = ui.Gradient.linear(Offset(c.dx - half, base - h), Offset(c.dx + half, base), const [Color(0xFFFFE795), Color(0xFFE0A526), Color(0xFFFFF0B5), Color(0xFFB7791F)], const [0, .4, .6, 1]));
    canvas.drawPath(p, _line(const Color(0xFF8A5A10), w * .13));
    for (final (x, y, color) in [(-1.12, .66, Palet.red), (0.0, .96, const Color(0xFF2F7BD8)), (1.12, .66, Palet.red)]) {
      canvas.drawCircle(Offset(c.dx + half * x, base - h * y), w * .3, _fill(color));
      canvas.drawCircle(Offset(c.dx + half * x - w * .08, base - h * y - w * .08), w * .1, _fill(Colors.white70));
    }
    for (final x in [-.5, 0.0, .5]) {
      canvas.drawCircle(Offset(c.dx + half * x, base - w * .02), w * .17, _fill(x == 0 ? const Color(0xFF2F9E5B) : Palet.red));
    }
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.code != code || old.time != time;
}

// ------------------------------------------------------------------ Kapaklar

class CoverArt extends StatelessWidget {
  const CoverArt(this.code, {super.key});
  final String code;
  static bool has(String code) => const {'pulse_bg', 'stadium_lights', 'elmas_theme', 'parke_theme', 'kort_theme', 'mac_gecesi_theme', 'gun_batimi_theme', 'konfeti_theme'}.contains(code) || (code.endsWith('_theme') && _pair(code) != null);
  @override
  Widget build(BuildContext context) => ClipRect(child: RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: _CoverPainter(code))));
}

class _CoverPainter extends CustomPainter {
  const _CoverPainter(this.code);
  final String code;

  void _grad(Canvas canvas, Size s, List<Color> colors, {bool down = true}) => canvas.drawRect(Offset.zero & s, Paint()..shader = ui.Gradient.linear(Offset.zero, down ? Offset(0, s.height) : Offset(s.width, s.height), colors, [for (var i = 0; i < colors.length; i++) i / (colors.length - 1)]));

  void _crowd(Canvas canvas, Size s, double from, double to, List<Color> colors) {
    final r = Random(9), gap = s.height * .062;
    for (var row = 0; from + row * gap < to; row++) {
      for (var x = row.isOdd ? gap / 2 : 0.0; x < s.width + gap; x += gap * 1.12) {
        canvas.drawCircle(Offset(x + (r.nextDouble() - .5) * 2, from + row * gap + (r.nextDouble() - .5) * 3), gap * .33, _fill(colors[r.nextInt(colors.length)].withValues(alpha: .55 + r.nextDouble() * .45)));
      }
    }
  }

  void _lights(Canvas canvas, Size s, List<double> xs) {
    for (final x in xs) {
      final at = Offset(s.width * x, s.height * .16), reach = s.height * 1.1;
      canvas.drawCircle(at, reach, Paint()..shader = ui.Gradient.radial(at, reach, const [Color(0x99FFF6DD), Color(0x22FFF6DD), Color(0x00FFF6DD)], const [0, .35, 1]));
      for (var i = 0; i < 8; i++) {
        canvas.drawCircle(at + Offset((i % 4 - 1.5) * s.height * .045, (i ~/ 4) * s.height * .045), s.height * .016, _fill(const Color(0xFFFFFBEA)));
      }
    }
  }

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height, c = s.center(Offset.zero), rnd = Random(5);
    final white = _line(Colors.white.withValues(alpha: .9), h * .014);
    final pair = _pair(code);
    if (pair != null) {
      _grad(canvas, s, [Color.lerp(pair.$1, Colors.black, .35)!, pair.$1]);
      _crowd(canvas, s, 0, h, [pair.$1, pair.$2, pair.$2, Color.lerp(pair.$1, Colors.white, .2)!]);
      canvas.drawRect(Offset.zero & s, _fill(pair.$1.withValues(alpha: .28)));
      for (final (x, y, k) in const [(.14, .3, 1.0), (.42, .52, 1.25), (.7, .26, 1.1), (.92, .56, .9)]) {
        final a = Offset(w * x, h * y), fw = h * .44 * k, fh = h * .3 * k;
        canvas.drawLine(a + Offset(-fw * .5, -fh * .55), a + Offset(-fw * .5, h), _line(const Color(0xFF3B2A1A), h * .014));
        for (var b = 0; b < 4; b++) {
          final p = Path();
          for (var i = 0; i <= 12; i++) {
            final u = i / 12, o = a + Offset(-fw * .5 + fw * u, -fh * .5 + fh * b / 4 + sin(u * 5 + x * 9) * fh * .09 * u);
            i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
          }
          for (var i = 12; i >= 0; i--) {
            final u = i / 12, o = a + Offset(-fw * .5 + fw * u, -fh * .5 + fh * (b + 1) / 4 + sin(u * 5 + x * 9) * fh * .09 * u);
            p.lineTo(o.dx, o.dy);
          }
          canvas.drawPath(p..close(), _fill(b.isEven ? pair.$1 : pair.$2));
        }
      }
      return;
    }
    switch (code) {
      case 'pulse_bg':
        _grad(canvas, s, const [Color(0xFF0B1F3A), Color(0xFF123A66)], down: false);
        for (var k = 0; k < 7; k++) {
          final p = Path()..moveTo(0, h * (.3 + k * .08));
          for (var x = 0.0; x <= w; x += 6) {
            p.lineTo(x, h * (.3 + k * .08) + sin(x / w * 9 + k * .6) * h * .13 * sin(x / w * pi));
          }
          canvas.drawPath(p, _line(Color.lerp(Palet.cream, const Color(0xFF3FA7E0), k / 6)!.withValues(alpha: .8), h * .012));
        }
      case 'stadium_lights':
        _grad(canvas, s, const [Color(0xFF04211C), Color(0xFF0E5A3A)]);
        for (var i = 0; i < 9; i += 2) {
          canvas.drawPath(Path()..addPolygon([Offset(w * (.5 + (i / 9 - .5) * .9), h * .42), Offset(w * (.5 + ((i + 1) / 9 - .5) * .9), h * .42), Offset(w * (.5 + ((i + 1) / 9 - .5) * 2.4), h), Offset(w * (.5 + (i / 9 - .5) * 2.4), h)], true), _fill(const Color(0xFF1C8A54)));
        }
        canvas.drawLine(Offset(0, h * .42), Offset(w, h * .42), white);
        canvas.drawOval(Rect.fromCenter(center: Offset(w / 2, h * .78), width: h * 1.3, height: h * .34), white);
        _lights(canvas, s, const [.1, .37, .63, .9]);
      case 'elmas_theme':
        _grad(canvas, s, const [Color(0xFF1C6B3B), Color(0xFF2C8F52)]);
        for (var i = -4; i < 14; i += 2) {
          canvas.drawPath(Path()..addPolygon([Offset(w * i / 10, 0), Offset(w * (i + 1) / 10, 0), Offset(w * (i + 1) / 10 + h, h), Offset(w * i / 10 + h, h)], true), _fill(const Color(0x14FFFFFF)));
        }
        final home = Offset(w / 2, h * 1.02), d = h * .5;
        canvas.drawArc(Rect.fromCircle(center: home, radius: d * 1.62), -pi * .78, pi * .56, true, _fill(const Color(0xFFBE8450)));
        canvas.drawPath(Path()..addPolygon([home, home + Offset(d * .78, -d * .78), home + Offset(0, -d * 1.56), home + Offset(-d * .78, -d * .78)], true), _fill(const Color(0xFF2C8F52)));
        canvas.drawLine(home, home + Offset(-h * 1.3, -h * 1.3), white);
        canvas.drawLine(home, home + Offset(h * 1.3, -h * 1.3), white);
        canvas.drawCircle(home + Offset(0, -d * .8), d * .16, _fill(const Color(0xFFBE8450)));
        for (final o in [Offset(d * .78, -d * .78), Offset(0, -d * 1.56), Offset(-d * .78, -d * .78)]) {
          canvas.save();
          canvas.translate(home.dx + o.dx, home.dy + o.dy);
          canvas.rotate(pi / 4);
          canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: h * .055, height: h * .055), _fill(Colors.white));
          canvas.restore();
        }
      case 'parke_theme':
        _grad(canvas, s, const [Color(0xFFC98A4B), Color(0xFFE3AE6C)], down: false);
        for (var y = 0; y < 14; y++) {
          for (var x = y.isOdd ? -.5 : 0.0; x < 9; x++) {
            canvas.drawRect(Rect.fromLTWH(w * x / 8, h * y / 14, w / 8, h / 14), _fill(Colors.black.withValues(alpha: rnd.nextDouble() * .07)));
          }
          canvas.drawLine(Offset(0, h * y / 14), Offset(w, h * y / 14), _line(const Color(0x1F000000), .8));
        }
        for (final (x, side) in [(0.0, 1.0), (w, -1.0)]) {
          final box = Rect.fromPoints(Offset(x, h * .3), Offset(x + side * h * .56, h * .7));
          canvas.drawRect(box, _fill(const Color(0xFFB0341F)));
          canvas.drawRect(box, white);
          canvas.drawArc(Rect.fromCircle(center: Offset(x + side * h * .56, h / 2), radius: h * .17), side > 0 ? -pi / 2 : pi / 2, pi, false, white);
          canvas.drawArc(Rect.fromCircle(center: Offset(x + side * h * .1, h / 2), radius: h * .82), side > 0 ? -pi / 2 : pi / 2, pi, false, white);
        }
        canvas.drawLine(Offset(c.dx, 0), Offset(c.dx, h), white);
        canvas.drawCircle(c, h * .2, _fill(Palet.navy));
        canvas.drawCircle(c, h * .2, white);
      case 'kort_theme':
        _grad(canvas, s, const [Color(0xFFB4512B), Color(0xFFCB6A3C)]);
        for (var i = 0; i < 260; i++) {
          canvas.drawCircle(Offset(rnd.nextDouble() * w, rnd.nextDouble() * h), rnd.nextDouble() * 1.6, _fill(Colors.black.withValues(alpha: .07)));
        }
        final court = Rect.fromCenter(center: c, width: w * .86, height: h * .74);
        canvas.drawRect(court, white);
        canvas.drawLine(court.topLeft + Offset(0, h * .1), court.topRight + Offset(0, h * .1), white);
        canvas.drawLine(court.bottomLeft - Offset(0, h * .1), court.bottomRight - Offset(0, h * .1), white);
        for (final k in [.27, .73]) {
          canvas.drawLine(Offset(court.left + court.width * k, court.top + h * .1), Offset(court.left + court.width * k, court.bottom - h * .1), white);
        }
        canvas.drawLine(Offset(court.left + court.width * .27, c.dy), Offset(court.left + court.width * .73, c.dy), white);
        canvas.drawLine(Offset(c.dx, h * .06), Offset(c.dx, h * .94), _line(const Color(0xFF2B1A12), h * .02));
        final ball = Offset(w * .67, h * .33);
        canvas.drawOval(Rect.fromCenter(center: ball + Offset(h * .05, h * .07), width: h * .1, height: h * .05), _fill(const Color(0x44000000)));
        canvas.drawCircle(ball, h * .05, _fill(const Color(0xFFD9F04B)));
        canvas.drawArc(Rect.fromCircle(center: ball - Offset(h * .055, 0), radius: h * .05), -.9, 1.8, false, _line(Colors.white, h * .008));
      case 'mac_gecesi_theme':
        _grad(canvas, s, const [Color(0xFF050B1C), Color(0xFF152C5B)]);
        for (var i = 0; i < 40; i++) {
          canvas.drawCircle(Offset(rnd.nextDouble() * w, rnd.nextDouble() * h * .3), rnd.nextDouble() * 1.3, _fill(Colors.white54));
        }
        canvas.drawPath(Path()..moveTo(0, h * .3)..quadraticBezierTo(w / 2, h * .46, w, h * .3)..lineTo(w, h)..lineTo(0, h)..close(), _fill(const Color(0xFF0E2145)));
        canvas.save();
        canvas.clipPath(Path()..moveTo(0, h * .33)..quadraticBezierTo(w / 2, h * .49, w, h * .33)..lineTo(w, h * .74)..lineTo(0, h * .74)..close());
        _crowd(canvas, s, h * .33, h * .76, const [Color(0xFF6E8FC4), Palet.cream, Color(0xFFD94F3D), Color(0xFF3F5E94), Colors.white]);
        canvas.restore();
        canvas.drawRect(Rect.fromLTRB(0, h * .74, w, h), _fill(const Color(0xFF1E8B4C)));
        for (var i = 0; i < 12; i += 2) {
          canvas.drawRect(Rect.fromLTWH(w * i / 12, h * .74, w / 12, h * .26), _fill(const Color(0xFF26A05A)));
        }
        canvas.drawLine(Offset(0, h * .8), Offset(w, h * .8), white);
        _lights(canvas, s, const [.08, .92]);
        for (final x in [.08, .92]) {
          canvas.drawLine(Offset(w * x, h * .22), Offset(w * x, h * .42), _line(const Color(0xFF7F92B5), h * .018));
        }
      case 'gun_batimi_theme':
        _grad(canvas, s, const [Color(0xFF3A1C5A), Color(0xFFD1495B), Color(0xFFF79256), Color(0xFFFFD27D)]);
        final sun = Offset(w * .64, h * .6);
        canvas.drawCircle(sun, h * .8, Paint()..shader = ui.Gradient.radial(sun, h * .8, const [Color(0xAAFFF1C1), Color(0x00FFF1C1)]));
        canvas.drawCircle(sun, h * .17, _fill(const Color(0xFFFFF4D2)));
        for (final (y, x, len) in const [(.2, .1, .3), (.28, .5, .22), (.36, .02, .2), (.16, .72, .2)]) {
          canvas.drawLine(Offset(w * x, h * y), Offset(w * (x + len), h * y), _line(const Color(0x55FFE3B8), h * .03));
        }
        canvas.drawRect(Rect.fromLTRB(0, h * .66, w, h), _fill(const Color(0xFF1C3B2A)));
        final dark = _fill(const Color(0xFF15121F));
        for (var i = 0; i < 26; i++) {
          final x = w * i / 25, t = h * (.05 + rnd.nextDouble() * .08);
          canvas.drawRect(Rect.fromLTWH(x, h * .66 - t, w / 24, t), dark);
        }
        final goal = _line(Colors.white, h * .02);
        canvas.drawPath(Path()..moveTo(w * .12, h * .88)..lineTo(w * .12, h * .56)..lineTo(w * .4, h * .56)..lineTo(w * .4, h * .88), goal);
        canvas.drawPath(Path()..addPolygon([Offset(w * .12, h * .88), Offset(w * .4, h * .88), Offset(w * .3, h), Offset(-w * .02, h)], true), _fill(const Color(0x44000000)));
        // Topa vuran oyuncu.
        final f = Offset(w * .56, h * .9), u = h * .36;
        final body = _line(const Color(0xFF15121F), u * .13);
        canvas.drawLine(f, f + Offset(u * .05, -u * .42), body);
        canvas.drawLine(f + Offset(u * .05, -u * .42), f + Offset(-u * .3, -u * .2), body);
        canvas.drawLine(f + Offset(u * .05, -u * .42), f + Offset(u * .1, -u * .8), _line(const Color(0xFF15121F), u * .19));
        canvas.drawLine(f + Offset(u * .1, -u * .76), f + Offset(u * .38, -u * .62), _line(const Color(0xFF15121F), u * .09));
        canvas.drawLine(f + Offset(u * .08, -u * .76), f + Offset(-u * .2, -u * .7), _line(const Color(0xFF15121F), u * .09));
        canvas.drawCircle(f + Offset(u * .11, -u * 1.02), u * .12, dark);
        canvas.drawCircle(f + Offset(-u * .52, -u * .22), u * .1, dark);
      case 'konfeti_theme':
        _grad(canvas, s, const [Color(0xFF0B1F3A), Color(0xFF2A1140)]);
        for (var i = 0; i < 14; i++) {
          final a = -pi / 2 + (i - 6.5) * .22;
          canvas.drawPath(Path()..addPolygon([Offset(w / 2, h * .9), Offset(w / 2, h * .9) + _dir(a - .05) * w, Offset(w / 2, h * .9) + _dir(a + .05) * w], true), _fill(const Color(0xFFF2C94C).withValues(alpha: .1)));
        }
        const paper = [Color(0xFFF2C94C), Palet.red, Palet.cream, Color(0xFF3FA7E0), Color(0xFF2F9E5B)];
        for (var i = 0; i < 120; i++) {
          canvas.save();
          canvas.translate(rnd.nextDouble() * w, rnd.nextDouble() * h);
          canvas.rotate(rnd.nextDouble() * pi);
          canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: h * (.02 + rnd.nextDouble() * .03), height: h * .016), _fill(paper[rnd.nextInt(5)]));
          canvas.restore();
        }
        drawCup(canvas, Offset(w / 2, h * .5), h * .7);
    }
  }

  @override
  bool shouldRepaint(_CoverPainter old) => old.code != code;
}

/// Kendi kupamız: iki kulplu, beyzbol dikişli.
void drawCup(Canvas canvas, Offset c, double h) {
  final u = h / 10;
  final gold = Paint()..shader = ui.Gradient.linear(c - Offset(u * 3, u * 4), c + Offset(u * 3, u * 4), _gold, const [0, .3, .55, .75, 1]);
  final edge = _line(const Color(0xFF7A4E0C), u * .16);
  for (final side in [-1.0, 1.0]) {
    final p = Path()..moveTo(c.dx + side * u * 2.2, c.dy - u * 3.4)..cubicTo(c.dx + side * u * 4.6, c.dy - u * 3.6, c.dx + side * u * 4.2, c.dy + u * .2, c.dx + side * u * 1.5, c.dy + u * .3);
    canvas.drawPath(p, _line(const Color(0xFF7A4E0C), u * .75));
    canvas.drawPath(p, _line(const Color(0xFFF2C94C), u * .45));
  }
  final bowl = Path()
    ..moveTo(c.dx - u * 2.6, c.dy - u * 4.3)
    ..lineTo(c.dx + u * 2.6, c.dy - u * 4.3)
    ..cubicTo(c.dx + u * 2.5, c.dy - u * .6, c.dx + u * 1.2, c.dy + u * 1.3, c.dx + u * .5, c.dy + u * 1.7)
    ..lineTo(c.dx + u * .5, c.dy + u * 3)
    ..lineTo(c.dx + u * 1.7, c.dy + u * 3.6)
    ..lineTo(c.dx - u * 1.7, c.dy + u * 3.6)
    ..lineTo(c.dx - u * .5, c.dy + u * 3)
    ..lineTo(c.dx - u * .5, c.dy + u * 1.7)
    ..cubicTo(c.dx - u * 1.2, c.dy + u * 1.3, c.dx - u * 2.5, c.dy - u * .6, c.dx - u * 2.6, c.dy - u * 4.3)
    ..close();
  canvas.drawPath(bowl, gold);
  canvas.drawPath(bowl, edge);
  canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: c + Offset(0, u * 4.2), width: u * 4.4, height: u * 1.1), Radius.circular(u * .2)), _fill(Palet.nightDeep));
  canvas.drawOval(Rect.fromCenter(center: c - Offset(0, u * 4.3), width: u * 5.2, height: u * .9), _fill(const Color(0xFF9C6412)));
  canvas.drawPath(Path()..moveTo(c.dx - u * 1.7, c.dy - u * 3.4)..quadraticBezierTo(c.dx - u * 1.6, c.dy - u * .8, c.dx - u * .8, c.dy + u * .4), _line(Colors.white.withValues(alpha: .7), u * .4));
  final star = Path();
  for (var i = 0; i < 10; i++) {
    final o = c + Offset(u * .3, -u * 1.7) + _dir(-pi / 2 + i * pi / 5) * (i.isEven ? u * 1.05 : u * .45);
    i == 0 ? star.moveTo(o.dx, o.dy) : star.lineTo(o.dx, o.dy);
  }
  canvas.drawPath(star..close(), _fill(const Color(0xFF9C6412)));
}

// ------------------------------------------------------------------ Rozetler

class BadgeArt extends StatelessWidget {
  const BadgeArt(this.code, {super.key, this.size = 28});
  final String code;
  final double size;
  static bool has(String code) => const {'football_badge', 'basketball_badge', 'beyzbol_badge', 'voleybol_badge', 'derby_badge', 'alev_badge', 'yildiz_badge', 'kupa_badge'}.contains(code) || (code.endsWith('_badge') && _pair(code) != null);
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _BadgePainter(code));
}

class _BadgePainter extends CustomPainter {
  const _BadgePainter(this.code);
  final String code;

  static Path _shield(Offset c, double r) => Path()
    ..moveTo(c.dx, c.dy - r)
    ..quadraticBezierTo(c.dx + r * .5, c.dy - r * .74, c.dx + r * .86, c.dy - r * .72)
    ..quadraticBezierTo(c.dx + r * .96, c.dy + r * .42, c.dx, c.dy + r)
    ..quadraticBezierTo(c.dx - r * .96, c.dy + r * .42, c.dx - r * .86, c.dy - r * .72)
    ..quadraticBezierTo(c.dx - r * .5, c.dy - r * .74, c.dx, c.dy - r)
    ..close();

  static Path _star(Offset c, double r, [double inner = .45]) {
    final p = Path();
    for (var i = 0; i < 10; i++) {
      final o = c + _dir(-pi / 2 + i * pi / 5) * (i.isEven ? r : r * inner);
      i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
    }
    return p..close();
  }

  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero), r = s.width / 2 * .96;
    Paint gold(double k) => Paint()..shader = ui.Gradient.linear(c - Offset(k, k), c + Offset(k, k), _gold, const [0, .3, .55, .75, 1]);
    void base(Path p, Paint rim, void Function() body) {
      canvas.drawPath(p, rim);
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.scale(.86);
      canvas.translate(-c.dx, -c.dy);
      canvas.clipPath(p);
      body();
      // Mine parlaklığı.
      canvas.drawOval(Rect.fromCenter(center: c - Offset(r * .3, r * .8), width: r * 2.4, height: r * 1.3), _fill(Colors.white.withValues(alpha: .16)));
      canvas.restore();
    }

    final full = Rect.fromCircle(center: c, radius: r), circle = Path()..addOval(full);
    final pair = _pair(code);
    if (pair != null) {
      base(_shield(c, r), gold(r), () {
        for (var i = 0; i < 5; i++) {
          canvas.drawRect(Rect.fromLTWH(c.dx - r + i * r * .4, c.dy - r, r * .41, r * 2), _fill(i.isEven ? pair.$1 : pair.$2));
        }
        canvas.drawCircle(c, r * .42, _fill(Colors.white));
        canvas.drawPath(_star(c, r * .34), _fill(pair.$1));
      });
      return;
    }
    switch (code) {
      case 'football_badge':
        base(circle, _fill(const Color(0xFF0C5A33)), () {
          canvas.drawCircle(c, r, _fill(Colors.white));
          for (var i = 0; i < 6; i++) {
            final a = i * 2 * pi / 5 - pi / 2, at = i == 5 ? c : c + _dir(a) * r * .86, p = Path();
            for (var k = 0; k < 5; k++) {
              final o = at + _dir(-pi / 2 + k * 2 * pi / 5 + (i == 5 ? 0 : pi / 5 + a + pi / 2)) * r * .34;
              k == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
            }
            canvas.drawPath(p..close(), _fill(Palet.navy));
            if (i < 5) canvas.drawLine(c + _dir(a) * r * .3, at, _line(Palet.navy, r * .07));
          }
        });
      case 'basketball_badge':
        base(circle, _fill(const Color(0xFF7A3210)), () {
          canvas.drawCircle(c, r, _fill(const Color(0xFFE77A2C)));
          final l = _line(const Color(0xFF4A1E08), r * .09);
          canvas
            ..drawLine(c - Offset(r, 0), c + Offset(r, 0), l)
            ..drawLine(c - Offset(0, r), c + Offset(0, r), l)
            ..drawCircle(c - Offset(r * 1.3, 0), r * .85, l)
            ..drawCircle(c + Offset(r * 1.3, 0), r * .85, l);
        });
      case 'beyzbol_badge':
        base(circle, _fill(Palet.navy), () {
          canvas.drawCircle(c, r, _fill(const Color(0xFFFBF7EF)));
          for (final k in [-1.0, 1.0]) {
            final o = c + Offset(k * r * 1.32, 0);
            canvas.drawCircle(o, r * .95, _line(Palet.red, r * .07));
            for (var i = -3; i <= 3; i++) {
              final a = (k < 0 ? 0 : pi) + i * .24, at = o + _dir(a) * r * .95;
              canvas.drawLine(at + Offset(-r * .1, r * .07), at + Offset(r * .1, -r * .07), _line(Palet.red, r * .06));
            }
          }
        });
      case 'voleybol_badge':
        base(circle, _fill(const Color(0xFF14456F)), () {
          canvas.drawCircle(c, r, _fill(const Color(0xFFF7D44A)));
          for (var i = 0; i < 3; i++) {
            canvas.drawArc(Rect.fromCircle(center: c + _dir(i * 2 * pi / 3) * r * .52, radius: r * .82), i * 2 * pi / 3 + pi * .52, pi * .62, false, _line(const Color(0xFF1F5E96), r * .3));
          }
          for (var i = 0; i < 3; i++) {
            canvas.drawLine(c, c + _dir(i * 2 * pi / 3 + .5) * r, _line(Colors.white, r * .07));
          }
        });
      case 'derby_badge':
        base(_shield(c, r), _fill(const Color(0xFFB9C4D0)), () {
          canvas.drawRect(full, _fill(Palet.navy));
          canvas.drawPath(Path()..addPolygon([c + Offset(r * .35, -r), c + Offset(r, -r), c + Offset(r, r), c + Offset(-r * .35, r)], true), _fill(Palet.red));
          canvas.drawPath(Path()..addPolygon([c + Offset(r * .3, -r * .75), c + Offset(-r * .4, r * .1), c + Offset(-r * .02, r * .1), c + Offset(-r * .28, r * .78), c + Offset(r * .42, -r * .12), c + Offset(r * .04, -r * .12)], true), _fill(Palet.cream));
        });
      case 'alev_badge':
        base(circle, _fill(const Color(0xFF7D1D08)), () {
          canvas.drawCircle(c, r, _fill(const Color(0xFF2A0D0A)));
          for (final (k, color) in const [(1.0, Color(0xFFE23B12)), (.68, Color(0xFFF98A1B)), (.38, Color(0xFFFFD95A))]) {
            final b = c + Offset(0, r * .78), h = r * 1.55 * k, w = r * .66 * k;
            canvas.drawPath(Path()..moveTo(b.dx, b.dy - h)..cubicTo(b.dx + w * .3, b.dy - h * .68, b.dx + w * 1.25, b.dy - h * .5, b.dx + w, b.dy - h * .22)..cubicTo(b.dx + w * .7, b.dy + h * .06, b.dx - w * .7, b.dy + h * .06, b.dx - w, b.dy - h * .22)..cubicTo(b.dx - w * 1.1, b.dy - h * .45, b.dx - w * .45, b.dy - h * .5, b.dx, b.dy - h)..close(), _fill(color));
          }
        });
      case 'yildiz_badge':
        canvas.drawPath(_star(c + Offset(0, r * .06), r * 1.02, .5), _fill(const Color(0xFF7A4E0C)));
        for (var i = 0; i < 5; i++) {
          final a = -pi / 2 + i * 2 * pi / 5, o = c + Offset(0, r * .06), tip = o + _dir(a) * r * .9;
          canvas.drawPath(Path()..addPolygon([o, o + _dir(a - pi / 5) * r * .44, tip], true), _fill(const Color(0xFFFFE795)));
          canvas.drawPath(Path()..addPolygon([o, o + _dir(a + pi / 5) * r * .44, tip], true), _fill(const Color(0xFFDB9A1C)));
        }
      case 'kupa_badge':
        base(circle, gold(r), () {
          canvas.drawCircle(c, r, Paint()..shader = ui.Gradient.radial(c, r, const [Color(0xFF1D4A7A), Palet.nightDeep]));
          drawCup(canvas, c + Offset(0, r * .04), r * 1.45);
        });
    }
  }

  @override
  bool shouldRepaint(_BadgePainter old) => old.code != code;
}

// ------------------------------------------------------------ Kart tasarımları

/// Kartın zemini. Yazı rengi [ink] ile gelir.
class CardArt extends StatelessWidget {
  const CardArt(this.code, {super.key, this.number = true});
  final String code;
  final bool number;
  static const _skins = <String, (List<Color>, Color, String)>{
    'card_keeper_1': ([Color(0xFF07351F), Color(0xFF1C8A54)], Colors.white, '1'),
    'card_center_12': ([Color(0xFF20123F), Color(0xFF6B4BC2)], Colors.white, '12'),
    'card_playmaker_8': ([Color(0xFF0B2A57), Color(0xFF2F8FD8)], Colors.white, '8'),
    'card_guard_3': ([Color(0xFF5A1C07), Color(0xFFE8772B)], Colors.white, '3'),
    'card_striker_10': ([Color(0xFF4A0820), Color(0xFFD12D4E)], Colors.white, '10'),
    'neon_card': ([Color(0xFF0A0D1F), Color(0xFF1A1440)], Colors.white, ''),
    'altin_card': ([Color(0xFFFFF0B8), Color(0xFFC98A1B)], Color(0xFF3B2606), ''),
  };
  static bool has(String code) => _skins.containsKey(code);
  static Color ink(String code) => _skins[code]?.$2 ?? Palet.navy;
  @override
  Widget build(BuildContext context) => ClipRect(child: RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: _CardPainter(code, number))));
}

class _CardPainter extends CustomPainter {
  const _CardPainter(this.code, this.number);
  final String code;
  final bool number;

  @override
  void paint(Canvas canvas, Size s) {
    final skin = CardArt._skins[code];
    if (skin == null) return;
    final w = s.width, h = s.height, all = Offset.zero & s;
    canvas.drawRect(all, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(w, h), skin.$1));
    if (code == 'neon_card') {
      for (var i = 0; i < 9; i++) {
        final p = Path()..moveTo(-20, h * (i / 8) - w * .25)..lineTo(w * .38, h * (i / 8))..lineTo(w * .55, h * (i / 8) - w * .12)..lineTo(w + 20, h * (i / 8) + w * .16);
        final c = Color.lerp(const Color(0xFFFF2BD6), const Color(0xFF19E3FF), i / 8)!;
        canvas.drawPath(p, _line(c.withValues(alpha: .5), w * .022)..maskFilter = MaskFilter.blur(BlurStyle.normal, w * .018));
        canvas.drawPath(p, _line(c, w * .006));
      }
    } else if (code == 'altin_card') {
      for (var i = 0; i < 40; i++) {
        canvas.drawLine(Offset(w * i / 20 - w * .5, 0), Offset(w * i / 20 - w, h), _line(Colors.white.withValues(alpha: i % 4 == 0 ? .3 : .09), w * .012));
      }
      final sun = Offset(w * .86, h * .1);
      for (var i = 0; i < 26; i++) {
        canvas.drawPath(Path()..addPolygon([sun, sun + _dir(i * pi / 13) * h, sun + _dir(i * pi / 13 + .06) * h], true), _fill(Colors.white.withValues(alpha: .13)));
      }
    } else {
      // Çapraz şeritler ve nokta doku.
      for (var i = 0; i < 4; i++) {
        final x = w * (.34 + i * .22);
        canvas.drawPath(Path()..addPolygon([Offset(x, 0), Offset(x + w * .1, 0), Offset(x + w * .1 - h * .42, h), Offset(x - h * .42, h)], true), _fill(Colors.white.withValues(alpha: .05 + i * .025)));
      }
      for (var y = 0; y < 16; y++) {
        for (var x = 0; x < 12; x++) {
          canvas.drawCircle(Offset(w * (.52 + x * .045), h * (.5 + y * .034)), w * .011 * (1 - y / 18), _fill(Colors.white.withValues(alpha: .16)));
        }
      }
    }
    if (number && skin.$3.isNotEmpty) {
      final p = TextPainter(text: TextSpan(text: skin.$3, style: display(min(h * .6, w * .8), color: Colors.white.withValues(alpha: .2), height: 1)), textDirection: TextDirection.ltr)..layout();
      p.paint(canvas, Offset(w - p.width - w * .05, h * .02));
    }
    canvas.drawPath(Path()..addPolygon([Offset(w * .02, h), Offset(w * .5, 0), Offset(w * .68, 0), Offset(w * .2, h)], true), Paint()..shader = ui.Gradient.linear(Offset(w * .3, 0), Offset(w * .55, h * .2), const [Color(0x00FFFFFF), Color(0x2EFFFFFF), Color(0x00FFFFFF)], const [0, .5, 1]));
    canvas.drawRRect(RRect.fromRectAndRadius(all.deflate(w * .028), Radius.circular(w * .055)), _line(skin.$2.withValues(alpha: .5), w * .008));
  }

  @override
  bool shouldRepaint(_CardPainter old) => old.code != code || old.number != number;
}
