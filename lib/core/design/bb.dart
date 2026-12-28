import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import 'app_theme.dart';

export 'app_theme.dart';

/// Profil resmi; resim yoksa ya da açılmazsa adın baş harfleri.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, this.url = '', this.size = 42, this.onTap, this.ring = false, this.ringSeen = false});

  final String name, url;
  final double size;
  final VoidCallback? onTap;

  /// Hikâyesi varsa kırmızı dikiş halkası, görülmüşse gri.
  final bool ring, ringSeen;

  static String initials(String name) {
    final p = name.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    if (p.isEmpty) return '?';
    String up(String x) => x.substring(0, 1).replaceAll('i', 'İ').toUpperCase();
    return p.length == 1 ? up(p.first) : up(p.first) + up(p.last);
  }

  static const _tones = [
    (Color(0xFFDCE6F0), Palet.navy),
    (Palet.cream, Palet.navy),
    (Color(0xFFE3EDE4), Color(0xFF1F4A2C)),
    (Color(0xFFF6DEDA), Color(0xFF7A1610)),
  ];

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final tone = _tones[name.codeUnits.fold<int>(0, (a, b) => a + b) % _tones.length];
    final inner = ring ? size - 11 : size;
    final fallback = Container(
      width: inner,
      height: inner,
      alignment: Alignment.center,
      color: tone.$1,
      child: Text(initials(name), style: display(inner * .4, color: tone.$2)),
    );
    Widget child = ClipOval(
      child: url.isEmpty
          ? fallback
          : CachedNetworkImage(
              imageUrl: url,
              width: inner,
              height: inner,
              fit: BoxFit.cover,
              memCacheWidth: (inner * MediaQuery.devicePixelRatioOf(context)).round(),
              fadeInDuration: const Duration(milliseconds: 120),
              placeholder: (_, __) => fallback,
              errorWidget: (_, __, ___) => fallback,
            ),
    );
    if (ring) {
      child = Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: ringSeen ? c.outline : c.tertiary, width: 2.5)),
        child: child,
      );
    }
    return Semantics(
      label: onTap == null ? null : '$name profili',
      button: onTap != null,
      child: onTap == null ? child : GestureDetector(onTap: onTap, child: child),
    );
  }
}

/// Beyzbol topunun kırmızı dikişi: uygulamanın imzası.
class StitchPainter extends CustomPainter {
  const StitchPainter({this.corner = false});

  /// true: tek dikiş sağ üstten (profil), false: iki yandan (giriş).
  final bool corner;

  @override
  void paint(Canvas canvas, Size s) {
    final line = Paint()
      ..color = const Color(0xFFC8372B)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    void seam(Path path, double side) {
      canvas.drawPath(path, line);
      for (final m in path.computeMetrics()) {
        for (double d = 14; d < m.length; d += 30) {
          final t = m.getTangentForOffset(d)!;
          final a = t.angle * -1 + side;
          canvas.drawLine(t.position + Offset(math.cos(a), math.sin(a)) * 11, t.position - Offset(math.cos(a), math.sin(a)) * 11, line..strokeWidth = 4);
        }
      }
      line.strokeWidth = 3;
    }

    final w = s.width, h = s.height;
    if (corner) {
      seam(Path()..moveTo(w * .42, -10)..cubicTo(w * .53, h * .45, w * .75, h * .76, w + 20, h * .72), 1.1);
      return;
    }
    seam(Path()..moveTo(-30, h * .07)..cubicTo(w * .2, h * .2, w * .25, h * .62, 10, h + 10), 1.1);
    seam(Path()..moveTo(w + 30, -10)..cubicTo(w * .78, h * .14, w * .73, h * .65, w, h + 10), 2.0);
  }

  @override
  bool shouldRepaint(StitchPainter old) => old.corner != corner;
}

/// Kesikli dikiş çizgisi; canlı maç başlığının altında.
class StitchLine extends StatelessWidget {
  const StitchLine({super.key});
  @override
  Widget build(BuildContext context) => const SizedBox(height: 12, width: double.infinity, child: CustomPaint(painter: _DashPainter()));
}

class _DashPainter extends CustomPainter {
  const _DashPainter();
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..color = const Color(0xFFC8372B)
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    for (double x = 8; x < s.width - 8; x += 14) {
      canvas.drawLine(Offset(x, 9), Offset(x + 5, 3), p);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => false;
}

/// Kısa bilgi mesajı.
void showMessage(BuildContext context, String text, {String? action, VoidCallback? onAction}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(text),
      action: action == null ? null : SnackBarAction(label: action, onPressed: onAction ?? () {}),
    ));
}

/// 1.250 → "1,3 B", 2.400.000 → "2,4 Mn"
String compactCount(int n) {
  String f(double v) => v.toStringAsFixed(v < 10 ? 1 : 0).replaceAll('.', ',').replaceAll(',0', '');
  if (n >= 1000000) return '${f(n / 1000000)} Mn';
  if (n >= 1000) return '${f(n / 1000)} B';
  return '$n';
}

String shortAgo(DateTime? date) {
  if (date == null) return '';
  final d = DateTime.now().toUtc().difference(date.toUtc());
  if (d.inMinutes < 1) return 'şimdi';
  if (d.inMinutes < 60) return '${d.inMinutes} dk';
  if (d.inHours < 24) return '${d.inHours} sa';
  if (d.inDays < 7) return '${d.inDays} gün';
  final l = date.toLocal();
  return '${l.day}.${l.month.toString().padLeft(2, '0')}.${l.year}';
}

/// Ekran başlığı: geri, başlık, sağda düğmeler.
class PageHeader extends StatelessWidget implements PreferredSizeWidget {
  const PageHeader({super.key, required this.title, this.actions = const [], this.close = false, this.onBack});
  final String title;
  final List<Widget> actions;
  final bool close;
  final VoidCallback? onBack;

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) {
    final can = onBack != null || Navigator.canPop(context);
    return AppBar(
      automaticallyImplyLeading: false,
      leading: can
          ? IconButton(
              tooltip: close ? 'Kapat' : 'Geri',
              onPressed: onBack ?? () => Navigator.maybePop(context),
              icon: Icon(close ? Icons.close_rounded : Icons.arrow_back_ios_new_rounded, size: close ? 26 : 22),
            )
          : null,
      titleSpacing: can ? 0 : 16,
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      actions: [...actions, const SizedBox(width: 4)],
    );
  }
}

/// Boş ya da hatalı ekran: ne olduğunu ve ne yapılacağını söyler.
class EmptyNote extends StatelessWidget {
  const EmptyNote({super.key, required this.text, this.title = '', this.action = '', this.onAction});
  final String title, text, action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (title.isNotEmpty) ...[Text(title, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge), const SizedBox(height: 6)],
            Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
            if (action.isNotEmpty) ...[const SizedBox(height: 18), FilledButton(onPressed: onAction, child: Text(action))],
          ]),
        ),
      );
}

/// Liste içi küçük başlık.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.action = '', this.onAction, this.padding = const EdgeInsets.fromLTRB(16, 22, 8, 6)});
  final String text, action;
  final VoidCallback? onAction;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Row(children: [
          Expanded(child: Semantics(header: true, child: Text(text, style: Theme.of(context).textTheme.titleMedium))),
          if (action.isNotEmpty) TextButton(onPressed: onAction, child: Text(action)),
        ]),
      );
}

/// Ayar satırı: ad solda, değer ve ok sağda, altında ince çizgi.
class SettingRow extends StatelessWidget {
  const SettingRow(this.title, {super.key, this.value = '', this.note = '', this.icon, this.onTap, this.danger = false, this.trailing, this.leading});
  final String title, value, note;

  /// Simge yerine küçük resim.
  final Widget? leading;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool danger;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final color = danger ? c.error : null;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      ListTile(
        minTileHeight: 58,
        leading: leading ?? (icon == null ? null : Icon(icon, color: color)),
        title: Text(title, style: color == null ? null : TextStyle(color: color)),
        subtitle: note.isEmpty ? null : Text(note),
        trailing: trailing ??
            (danger
                ? null
                : Row(mainAxisSize: MainAxisSize.min, children: [
                    if (value.isNotEmpty) ConstrainedBox(constraints: const BoxConstraints(maxWidth: 130), child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: c.onSurfaceVariant))),
                    if (onTap != null) ...[const SizedBox(width: 4), Icon(Icons.chevron_right_rounded, color: c.onSurfaceVariant)],
                  ])),
        onTap: onTap,
      ),
      const Divider(indent: 16, endIndent: 16),
    ]);
  }
}

/// Lacivert vurgu alanı; ekranda en fazla bir tane.
class NavyPanel extends StatelessWidget {
  const NavyPanel({super.key, required this.child, this.padding = const EdgeInsets.all(18), this.margin = EdgeInsets.zero});
  final Widget child;
  final EdgeInsets padding, margin;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: margin,
        padding: padding,
        decoration: BoxDecoration(color: Theme.of(context).brightness == Brightness.dark ? Palet.nightCard : Palet.navy, borderRadius: BorderRadius.circular(20)),
        child: DefaultTextStyle.merge(style: const TextStyle(color: Colors.white), child: IconTheme.merge(data: const IconThemeData(color: Palet.cream), child: child)),
      );
}

Future<bool> askConfirm(BuildContext context, {required String title, String text = '', required String yes, bool danger = false}) async =>
    await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: text.isEmpty ? null : Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Vazgeç')),
          FilledButton(
            style: danger ? FilledButton.styleFrom(backgroundColor: Theme.of(d).colorScheme.error, foregroundColor: Theme.of(d).colorScheme.onError) : null,
            onPressed: () => Navigator.pop(d, true),
            child: Text(yes),
          ),
        ],
      ),
    ) ==
    true;

/// Tek satırlık yazı sorar; vazgeçilirse null.
Future<String?> askText(BuildContext context, {required String title, String hint = '', required String yes, int max = 40, String initial = ''}) =>
    showDialog<String>(context: context, builder: (_) => _AskText(title: title, hint: hint, yes: yes, max: max, initial: initial));

class _AskText extends StatefulWidget {
  const _AskText({required this.title, required this.hint, required this.yes, required this.max, required this.initial});
  final String title, hint, yes, initial;
  final int max;
  @override
  State<_AskText> createState() => _AskTextState();
}

class _AskTextState extends State<_AskText> {
  late final _c = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _done() {
    if (_c.text.trim().isNotEmpty) Navigator.pop(context, _c.text.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(controller: _c, autofocus: true, maxLength: widget.max, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(hintText: widget.hint), onSubmitted: (_) => _done()),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')), FilledButton(onPressed: _done, child: Text(widget.yes))],
      );
}
