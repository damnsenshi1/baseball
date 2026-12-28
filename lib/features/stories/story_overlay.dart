import 'package:flutter/material.dart';

import '../../core/design/bb.dart';

/// Hikâyeye eklenen öğe. Konum 0–1 arası, tuvalin yüzdesi olarak saklanır.
class StoryOverlay {
  StoryOverlay({required this.kind, required this.text, this.data = const {}, this.x = .5, this.y = .5, this.scale = 1, this.rotation = 0, this.color = 0xFFFFFFFF, this.filled = false});

  /// text, mention, workout, location, music, match, hashtag, draw
  final String kind;
  String text;
  Map<String, dynamic> data;
  double x, y, scale, rotation;
  int color;
  bool filled;

  factory StoryOverlay.from(Map<String, dynamic> m) {
    double n(String k, double f) => (m[k] as num?)?.toDouble() ?? f;
    return StoryOverlay(
      kind: (m['kind'] ?? 'text').toString(),
      text: (m['text'] ?? '').toString(),
      data: m['data'] is Map ? Map<String, dynamic>.from(m['data'] as Map) : const {},
      x: n('x', .5),
      y: n('y', .5),
      scale: n('scale', 1),
      rotation: n('rotation', 0),
      color: (m['color'] as num?)?.toInt() ?? 0xFFFFFFFF,
      filled: m['filled'] == true,
    );
  }

  Map<String, dynamic> toJson() => {'kind': kind, 'text': text, if (data.isNotEmpty) 'data': data, 'x': x, 'y': y, 'scale': scale, 'rotation': rotation, 'color': color, 'filled': filled};
}

/// Hazır görünümler. Sıra değişmez; hikâyede numarası saklanır.
const storyFilters = <(String, List<double>?)>[
  ('Doğal', null),
  ('Stadyum', [1.18, 0, 0, 0, -14, 0, 1.14, 0, 0, -12, 0, 0, 1.24, 0, -6, 0, 0, 0, 1, 0]),
  ('Akşam', [1.16, .08, 0, 0, 8, .02, 1.02, 0, 0, 0, 0, 0, .84, 0, -4, 0, 0, 0, 1, 0]),
  ('Serin', [.9, 0, .04, 0, 0, 0, 1.02, .04, 0, 2, .02, .06, 1.16, 0, 8, 0, 0, 0, 1, 0]),
  ('Siyah beyaz', [.33, .59, .11, 0, 0, .33, .59, .11, 0, 0, .33, .59, .11, 0, 0, 0, 0, 0, 1, 0]),
  ('Eski', [.62, .42, .12, 0, 8, .3, .66, .12, 0, 4, .22, .34, .48, 0, 0, 0, 0, 0, 1, 0]),
  ('Canlı', [1.36, -.18, -.06, 0, 0, -.1, 1.3, -.08, 0, 0, -.08, -.16, 1.36, 0, 0, 0, 0, 0, 1, 0]),
];

Widget storyFiltered(int filter, Widget child) {
  final m = storyFilters[filter.clamp(0, storyFilters.length - 1)].$2;
  return m == null ? child : ColorFiltered(colorFilter: ColorFilter.matrix(m), child: child);
}

/// Parmakla çizim. Noktalar 0–1 arası, kalınlık tuval genişliğinin oranıdır.
class StoryDrawing extends CustomPainter {
  const StoryDrawing(this.strokes);
  final List<Map<String, dynamic>> strokes;
  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      final p = [for (final v in s['p'] as List? ?? const []) (v as num).toDouble()];
      if (p.length < 2) continue;
      final paint = Paint()
        ..color = Color((s['c'] as num?)?.toInt() ?? 0xFFFFFFFF)
        ..strokeWidth = ((s['w'] as num?)?.toDouble() ?? .015) * size.width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final path = Path()..moveTo(p[0] * size.width, p[1] * size.height);
      if (p.length == 2) path.lineTo(p[0] * size.width + .1, p[1] * size.height);
      for (var i = 2; i + 3 < p.length; i += 2) {
        path.quadraticBezierTo(p[i] * size.width, p[i + 1] * size.height, (p[i] + p[i + 2]) / 2 * size.width, (p[i + 1] + p[i + 3]) / 2 * size.height);
      }
      if (p.length >= 4) path.lineTo(p[p.length - 2] * size.width, p[p.length - 1] * size.height);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(StoryDrawing old) => true;
}

const storyBackgrounds = [Palet.navy, Palet.cream, Color(0xFF8E1F18), Color(0xFF1F5B3A), Color(0xFF14181F), Color(0xFFE9EEF3)];

/// Fotoğrafın kayması; kenarda boşluk kalmayacak kadarına izin verilir.
Offset storyShift(double x, double y, double scale, Size size) {
  final most = (scale - 1).abs() / 2;
  return Offset(x.clamp(-most, most) * size.width, y.clamp(-most, most) * size.height);
}

class StoryOverlayView extends StatelessWidget {
  const StoryOverlayView({super.key, required this.overlay});
  final StoryOverlay overlay;

  static const _icons = {'mention': Icons.alternate_email_rounded, 'location': Icons.location_on_rounded, 'music': Icons.music_note_rounded, 'hashtag': Icons.tag_rounded, 'match': Icons.scoreboard_rounded};

  @override
  Widget build(BuildContext context) {
    final o = overlay;
    if (o.kind == 'text') {
      final color = Color(o.color);
      final back = color.computeLuminance() > .5 ? Palet.navy : Palet.cream;
      return Container(
        constraints: const BoxConstraints(maxWidth: 300),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: o.filled ? BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)) : null,
        child: Text(o.text, textAlign: TextAlign.center, style: display(30, color: o.filled ? back : color, height: 1.15).copyWith(shadows: o.filled ? null : const [Shadow(color: Colors.black45, blurRadius: 10)])),
      );
    }
    BoxDecoration card() => BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 12)]);
    if (o.kind == 'workout') {
      return Container(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
        decoration: card(),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text((o.data['value'] ?? o.text).toString(), style: display(34, color: Palet.navy, height: 1.05)),
          if ((o.data['label'] ?? '').toString().isNotEmpty) Text(o.data['label'].toString(), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Palet.navy)),
        ]),
      );
    }
    if (o.kind == 'match' && o.data['home'] != null) {
      return Container(
        constraints: const BoxConstraints(maxWidth: 290),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(color: Palet.navy, borderRadius: BorderRadius.circular(14), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 12)]),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: Text('${o.data['home']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Palet.cream, fontWeight: FontWeight.w600, fontSize: 15))),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text('${o.data['score'] ?? '–'}', style: display(28, color: Palet.cream, height: 1))),
          Flexible(child: Text('${o.data['away']}', maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: const TextStyle(color: Palet.cream, fontWeight: FontWeight.w600, fontSize: 15))),
        ]),
      );
    }
    return Container(
      constraints: const BoxConstraints(maxWidth: 260),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: card(),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (_icons[o.kind] != null && o.kind != 'mention' && o.kind != 'hashtag') ...[Icon(_icons[o.kind], size: 19, color: Palet.navy), const SizedBox(width: 6)],
        Flexible(child: Text(o.text, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Palet.navy, fontSize: 17, fontWeight: FontWeight.w700))),
      ]),
    );
  }
}

/// Öğeyi tuvalde yerine koyar.
class PlacedOverlay extends StatelessWidget {
  const PlacedOverlay({super.key, required this.overlay, this.child});
  final StoryOverlay overlay;
  final Widget? child;
  @override
  Widget build(BuildContext context) => Positioned.fill(
        child: Align(
          alignment: Alignment(overlay.x * 2 - 1, overlay.y * 2 - 1),
          child: Transform.rotate(angle: overlay.rotation, child: Transform.scale(scale: overlay.scale, child: child ?? StoryOverlayView(overlay: overlay))),
        ),
      );
}
