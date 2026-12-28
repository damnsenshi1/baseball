import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/design/bb.dart';

/// Üst üste binen küçük profil resimleri.
class FaceStack extends StatelessWidget {
  const FaceStack(this.faces, {super.key, this.size = 30});
  final List<({String name, String url})> faces;
  final double size;
  @override
  Widget build(BuildContext context) => faces.isEmpty
      ? const SizedBox.shrink()
      : SizedBox(
          width: size * .72 * (faces.length - 1) + size + 4,
          height: size + 4,
          child: Stack(children: [
            for (final (i, f) in faces.indexed)
              Positioned(left: i * size * .72, child: Container(padding: const EdgeInsets.all(2), decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, shape: BoxShape.circle), child: Avatar(name: f.name, url: f.url, size: size))),
          ]),
        );
}

/// Topluluğun kapağı. Fotoğraf seçilmediyse sporuna göre saha çizgileri çizilir.
class CommunityCover extends StatelessWidget {
  const CommunityCover({super.key, required this.name, required this.sport, this.url = '', this.height = 140});
  final String name, sport, url;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        width: double.infinity,
        child: url.isEmpty ? SportField(sport) : CachedNetworkImage(imageUrl: url, fit: BoxFit.cover, errorWidget: (_, __, ___) => SportField(sport), placeholder: (_, __) => SportField(sport)),
      );
}

/// Spora göre renk ve saha çizimi.
class SportField extends StatelessWidget {
  const SportField(this.sport, {super.key});
  final String sport;

  static (Color, Color, String) look(String sport) {
    final s = sport.toLowerCase();
    bool has(String x) => s.contains(x);
    if (has('amerikan')) return (const Color(0xFF2F6B3A), const Color(0xFF1C4726), 'yard');
    if (has('futbol')) return (const Color(0xFF2B7A45), const Color(0xFF17512B), 'futbol');
    if (has('basket')) return (const Color(0xFFC76A2C), const Color(0xFF8E4416), 'basket');
    if (has('voley')) return (const Color(0xFFD9A441), const Color(0xFF2C5E91), 'voleybol');
    if (has('tenis')) return (const Color(0xFF2A7F86), const Color(0xFF155158), 'tenis');
    if (has('beyzbol')) return (const Color(0xFFB9773F), const Color(0xFF2B6A3A), 'beyzbol');
    if (has('yüz')) return (const Color(0xFF2A8FC4), const Color(0xFF135A85), 'kulvar');
    if (has('koşu') || has('atlet')) return (const Color(0xFFB5492F), const Color(0xFF7D2B19), 'kulvar');
    if (has('motor') || has('formula') || has('bisiklet')) return (const Color(0xFF39434F), const Color(0xFF1B222B), 'yol');
    if (has('dövüş') || has('boks')) return (const Color(0xFF8E2A26), const Color(0xFF4F1210), 'ring');
    if (has('buz') || has('hokey')) return (const Color(0xFF9CC7DE), const Color(0xFF5B93B3), 'buz');
    return (const Color(0xFF1D4E80), Palet.navy, 'dikis');
  }

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _Field(look(sport)), child: const SizedBox.expand());
}

class _Field extends CustomPainter {
  const _Field(this.look);
  final (Color, Color, String) look;

  @override
  void paint(Canvas canvas, Size s) {
    final (a, b, kind) = look;
    final w = s.width, h = s.height;
    canvas.clipRect(Offset.zero & s);
    canvas.drawRect(Offset.zero & s, Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [a, b]).createShader(Offset.zero & s));
    final line = Paint()
      ..color = Colors.white.withValues(alpha: .55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4;
    final soft = Paint()..color = Colors.white.withValues(alpha: .07);
    void curve(double cx, double cy, double r) => canvas.drawCircle(Offset(cx, cy), r, line);
    switch (kind) {
      case 'futbol':
        for (var i = 0; i < 6; i += 2) {
          canvas.drawRect(Rect.fromLTWH(w * i / 6, 0, w / 6, h), soft);
        }
        canvas.drawLine(Offset(w * .62, 0), Offset(w * .62, h), line);
        curve(w * .62, h * .5, h * .34);
        canvas.drawRect(Rect.fromLTRB(w * .9, h * .16, w * 1.1, h * .84), line);
      case 'yard':
        for (var i = 1; i < 9; i++) {
          canvas.drawLine(Offset(w * i / 9, 0), Offset(w * i / 9, h), line);
        }
      case 'basket':
        for (var i = 0; i < 14; i++) {
          canvas.drawRect(Rect.fromLTWH(0, h * i / 14, w, h / 28), soft);
        }
        canvas.drawArc(Rect.fromCircle(center: Offset(w * 1.02, h * .5), radius: h * .85), 1.2, 3.9, false, line);
        canvas.drawRect(Rect.fromLTRB(w * .78, h * .28, w * 1.05, h * .72), line);
        curve(w * .78, h * .5, h * .22);
      case 'voleybol':
        canvas.drawRect(Rect.fromLTRB(w * .3, h * .14, w * 1.2, h * .86), line);
        canvas.drawLine(Offset(w * .72, 0), Offset(w * .72, h), line..strokeWidth = 4);
      case 'tenis':
        canvas.drawRect(Rect.fromLTRB(w * .28, h * .12, w * 1.2, h * .88), line);
        canvas.drawLine(Offset(w * .28, h * .26), Offset(w, h * .26), line);
        canvas.drawLine(Offset(w * .28, h * .74), Offset(w, h * .74), line);
        canvas.drawLine(Offset(w * .55, h * .26), Offset(w * .55, h * .74), line);
        canvas.drawLine(Offset(w * .55, h * .5), Offset(w, h * .5), line);
      case 'beyzbol':
        canvas.drawPath(Path()..moveTo(w * .75, h * 1.1)..lineTo(w * .5, h * .5)..lineTo(w * .75, -h * .1)..lineTo(w, h * .5)..close(), line);
        curve(w * .75, h * .5, h * .1);
      case 'kulvar':
        for (var i = 1; i < 6; i++) {
          canvas.drawLine(Offset(0, h * i / 6 + h * .1), Offset(w, h * i / 6 - h * .1), line);
        }
      case 'yol':
        for (var i = 0; i < 7; i++) {
          canvas.drawLine(Offset(w * i / 6, h * .62 - i * 2), Offset(w * i / 6 + w * .08, h * .61 - i * 2), line..strokeWidth = 5);
        }
        canvas.drawLine(Offset(0, h * .24), Offset(w, h * .1), line..strokeWidth = 2);
        canvas.drawLine(Offset(0, h * .98), Offset(w, h * .86), line);
      case 'ring':
        for (final y in [.3, .5, .7]) {
          canvas.drawLine(Offset(0, h * y), Offset(w, h * y), line..strokeWidth = 4);
        }
        canvas.drawRect(Rect.fromLTWH(w * .8, h * .18, 14, h * .82), Paint()..color = Palet.cream);
      case 'buz':
        canvas.drawLine(Offset(w * .62, 0), Offset(w * .62, h), line..color = Palet.red.withValues(alpha: .7));
        curve(w * .62, h * .5, h * .3);
      default:
        final p = Paint()
          ..color = Palet.cream.withValues(alpha: .8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6;
        final c = Offset(w * 1.02, h * .1), r = h * 1.05;
        canvas.drawCircle(c, r, p);
        for (var i = 0; i < 26; i++) {
          final d = Offset.fromDirection(1.4 + i * .1);
          canvas.drawLine(c + d * (r - 7), c + Offset.fromDirection(1.44 + i * .1) * (r + 7), p);
        }
    }
  }

  @override
  bool shouldRepaint(_Field old) => old.look != look;
}
