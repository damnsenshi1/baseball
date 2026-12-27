import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../design/bb.dart';

/// Kullanıcı adından profiline gider.
Future<void> openUsername(BuildContext context, String username) async {
  try {
    final row = await Supabase.instance.client.from('profiles').select('id').ilike('username', username.replaceAll('_', r'\_')).limit(1).maybeSingle();
    if (!context.mounted) return;
    row == null ? showMessage(context, '@$username bulunamadı.') : context.push('/user/${row['id']}');
  } catch (_) {
    if (context.mounted) showMessage(context, 'Profil açılamadı. Bağlantını kontrol et.');
  }
}

/// @kişi, #konu ve bağlantıları dokunulabilir yazı; uzunsa "devamı" ile açılır.
class RichBody extends StatefulWidget {
  const RichBody(this.text, {super.key, this.lead = '', this.onLeadTap, this.style, this.linkColor, this.collapsedLines, this.onTap});

  /// Yazının başındaki kalın ad (fotoğraf altı yazısı ve yorum).
  final String text, lead;
  final VoidCallback? onLeadTap, onTap;
  final TextStyle? style;
  final Color? linkColor;
  final int? collapsedLines;

  @override
  State<RichBody> createState() => _RichBodyState();
}

class _RichBodyState extends State<RichBody> {
  final _taps = <TapGestureRecognizer>[];
  bool _open = false;

  static final _pattern = RegExp(r'(https?://[^\s]+)|(@[A-Za-z0-9_.]{2,30})|(#[\wçğıöşüÇĞİÖŞÜ]{2,40})', unicode: true);

  @override
  void dispose() {
    for (final t in _taps) {
      t.dispose();
    }
    super.dispose();
  }

  TapGestureRecognizer _tap(VoidCallback f) {
    final t = TapGestureRecognizer()..onTap = f;
    _taps.add(t);
    return t;
  }

  TextSpan _span(TextStyle base, Color link) {
    for (final t in _taps) {
      t.dispose();
    }
    _taps.clear();
    final out = <InlineSpan>[
      if (widget.lead.isNotEmpty)
        TextSpan(text: '${widget.lead} ', style: base.copyWith(fontWeight: FontWeight.w700), recognizer: widget.onLeadTap == null ? null : _tap(widget.onLeadTap!)),
    ];
    final text = widget.text;
    var last = 0;
    for (final m in _pattern.allMatches(text)) {
      if (m.start > last) out.add(TextSpan(text: text.substring(last, m.start)));
      final word = m[0]!;
      out.add(TextSpan(
        text: word,
        style: base.copyWith(color: link, fontWeight: FontWeight.w600),
        recognizer: _tap(() {
          if (m[1] != null) {
            final uri = Uri.tryParse(word);
            if (uri != null) launchUrl(uri, mode: LaunchMode.externalApplication);
          } else if (m[2] != null) {
            openUsername(context, word.substring(1).replaceFirst(RegExp(r'\.+$'), ''));
          } else {
            context.push('/topic/${Uri.encodeComponent(word.substring(1))}');
          }
        }),
      ));
      last = m.end;
    }
    if (last < text.length) out.add(TextSpan(text: text.substring(last)));
    return TextSpan(style: base, children: out);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base = (theme.textTheme.bodyLarge ?? const TextStyle()).merge(widget.style);
    final span = _span(base, widget.linkColor ?? (theme.brightness == Brightness.dark ? const Color(0xFF9CC3EE) : const Color(0xFF1B5A99)));
    final lines = widget.collapsedLines;
    if (lines == null || _open) return GestureDetector(onTap: widget.onTap, child: Text.rich(span));
    return LayoutBuilder(builder: (context, box) {
      final p = TextPainter(text: span, maxLines: lines, textDirection: TextDirection.ltr, textScaler: MediaQuery.textScalerOf(context))..layout(maxWidth: box.maxWidth);
      final long = p.didExceedMaxLines;
      p.dispose();
      return GestureDetector(
        onTap: long ? () => setState(() => _open = true) : widget.onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text.rich(span, maxLines: lines, overflow: TextOverflow.ellipsis),
          if (long)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text('devamını gör', style: base.copyWith(color: widget.style?.color?.withValues(alpha: .75) ?? theme.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
            ),
        ]),
      );
    });
  }
}
