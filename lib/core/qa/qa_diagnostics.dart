import 'dart:collection';
import 'package:flutter/foundation.dart';

class QaRuntimeIssue {
  const QaRuntimeIssue({
    required this.kind,
    required this.message,
    required this.at,
    this.context = '',
  });
  final String kind;
  final String message;
  final DateTime at;
  final String context;
}

/// Uygulama oturumu boyunca Flutter/assertion/platform problemlerini küçük bir
/// ring-buffer'da tutar. QA Lab bu kayıtları hata tekrar üretildikten sonra
/// okuyarak yalnız "overflow oldu" değil, mümkün olduğunca kaynak bağlamını da
/// gösterebilir.
class QaDiagnostics {
  QaDiagnostics._();
  static final ListQueue<QaRuntimeIssue> _issues = ListQueue<QaRuntimeIssue>();
  static final ListQueue<String> _events = ListQueue<String>();
  static const int _max = 160;
  static const int _maxEvents = 80;
  static String _area = 'Bilinmiyor';

  static void recordFlutterError(FlutterErrorDetails details) {
    final raw = details.exceptionAsString();
    final lower = raw.toLowerCase();
    final kind = lower.contains('overflowed') || lower.contains('renderflex')
        ? 'overflow'
        : lower.contains('_dependents.isempty')
            ? 'provider_lifecycle'
            : lower.contains('assertion')
                ? 'assertion'
                : 'flutter';
    final parts = <String>[
      'ekran=$_area',
      if (_events.isNotEmpty) 'son_akış=${_events.toList().reversed.take(8).toList().reversed.join(' > ')}',
      if ((details.library ?? '').trim().isNotEmpty) details.library!.trim(),
      if (details.context != null) details.context!.toDescription(),
      if (details.stack != null) _stackHead(details.stack.toString()),
    ].where((e) => e.trim().isNotEmpty).toList();
    _add(QaRuntimeIssue(
      kind: kind,
      message: _compact(raw),
      context: _compact(parts.join(' • ')),
      at: DateTime.now(),
    ));
  }

  static void record(
    Object error, {
    StackTrace? stack,
    String kind = 'runtime',
    String context = '',
  }) {
    final parts = <String>[
      'ekran=$_area',
      if (context.trim().isNotEmpty) context.trim(),
      if (stack != null) _stackHead(stack.toString()),
    ];
    _add(QaRuntimeIssue(
      kind: kind,
      message: _compact(error.toString()),
      context: _compact(parts.join(' • ')),
      at: DateTime.now(),
    ));
  }

  static void _add(QaRuntimeIssue issue) {
    if (_issues.length >= _max) _issues.removeFirst();
    _issues.addLast(issue);
  }

  static void markArea(String area) {
    final clean = area.trim();
    if (clean.isEmpty) return;
    if (_area != clean) markEvent('ekran:$clean');
    _area = clean;
  }

  static void markEvent(String event) {
    final clean=event.replaceAll(RegExp(r'\s+'),' ').trim();
    if(clean.isEmpty)return;
    final stamp=DateTime.now().toIso8601String().substring(11,23);
    if(_events.length>=_maxEvents)_events.removeFirst();
    _events.addLast('$stamp $clean');
  }

  static String get currentArea => _area;
  static List<String> get eventTrail => List.unmodifiable(_events);
  static List<QaRuntimeIssue> get issues => List.unmodifiable(_issues);
  static List<QaRuntimeIssue> whereKind(String kind) => issues.where((e) => e.kind == kind).toList();
  static void clear() { _issues.clear(); _events.clear(); }

  static String _stackHead(String value) {
    final lines = value.split('\n').where((e) => e.trim().isNotEmpty).take(12);
    return lines.join(' / ');
  }

  static String _compact(String value) {
    final v = value.replaceAll('\n', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return v.length <= 520 ? v : '${v.substring(0, 517)}…';
  }
}
