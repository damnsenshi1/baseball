import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Ekran denemeleri için bellekte çalışan küçük bir PostgREST taklidi.
/// Yalnızca uygulamanın kullandığı süzgeçleri bilir.
class FakeBackend {
  FakeBackend(this.tables, {Map<String, Object? Function(Map<String, dynamic>)> rpc = const {}, this.pages = const {}}) : rpc = {...rpc};
  final Map<String, List<Map<String, dynamic>>> tables;
  final Map<String, Object? Function(Map<String, dynamic>)> rpc;

  /// Dış siteler: adresin içinde geçen parça → JSON.
  final Map<String, Object> pages;
  final writes = <String>[];
  /// Oturum yenilenince dönen yanıt.
  Map<String, dynamic>? oturum;
  (int, Object) Function(String path, Map<String, dynamic> body)? auth;

  http.Client client() => MockClient((r) async {
        final path = r.url.path;
        http.Response json(Object? v, [int code = 200, Map<String, String> h = const {}]) => http.Response.bytes(utf8.encode(jsonEncode(v)), code, headers: {'content-type': 'application/json; charset=utf-8', ...h}, request: r);
        for (final e in pages.entries) {
          if (r.url.toString().contains(e.key)) return json(e.value);
        }
        if (path.startsWith('/auth/v1/settings')) return json({'external': {'google': false}});
        if (path.startsWith('/auth/v1/') && auth != null) {
          final v = auth!(path.substring(9), r.body.isEmpty ? {} : Map<String, dynamic>.from(jsonDecode(r.body) as Map));
          return json(v.$2, v.$1);
        }
        if (path.startsWith('/auth/v1/token') && oturum != null) return json(oturum);
        if (path.startsWith('/auth/v1/user') && oturum != null) return json(oturum!['user']);
        if (path.startsWith('/rest/v1/rpc/')) {
          final name = path.split('/').last;
          final body = (r.body.isEmpty ? null : jsonDecode(r.body) as Map<String, dynamic>?) ?? <String, dynamic>{};
          return rpc.containsKey(name) ? json(rpc[name]!(body)) : json(null);
        }
        if (!path.startsWith('/rest/v1/')) return json({'message': 'yok'}, 404);
        final table = path.split('/').last;
        final rows = tables[table] ??= [];
        if (r.method == 'POST') {
          final b = jsonDecode(r.body);
          for (final x in b is List ? b : [b]) {
            writes.add('$table+');
            rows.add({'id': 'yeni-${rows.length}', 'created_at': DateTime.now().toUtc().toIso8601String(), ...Map<String, dynamic>.from(x as Map)});
          }
          return json(_one(r) ? rows.last : [rows.last], 201);
        }
        final hit = rows.where((x) => _match(x, r.url.queryParametersAll)).toList();
        if (r.method == 'PATCH') {
          final b = Map<String, dynamic>.from(jsonDecode(r.body) as Map);
          for (final x in hit) {
            x.addAll(b);
          }
          writes.add('$table~');
          return json(hit);
        }
        if (r.method == 'DELETE') {
          writes.add('$table-');
          rows.removeWhere(hit.contains);
          return json(hit);
        }
        final order = r.url.queryParameters['order'];
        if (order != null) {
          final p = order.split(',').first.split('.');
          hit.sort((a, b) => '${a[p[0]]}'.compareTo('${b[p[0]]}') * (p.contains('desc') ? -1 : 1));
        }
        final limit = int.tryParse(r.url.queryParameters['limit'] ?? '');
        final out = limit == null ? hit : hit.take(limit).toList();
        final range = {'content-range': '0-${out.length}/${hit.length}'};
        if (r.method == 'HEAD') return http.Response('', 200, headers: range, request: r);
        if (_one(r)) return out.isEmpty ? json({'code': 'PGRST116', 'message': 'yok', 'details': 'Results contain 0 rows'}, 406) : json(out.first);
        return json(out, 200, range);
      });

  bool _one(http.BaseRequest r) => (r.headers['Accept'] ?? r.headers['accept'] ?? '').contains('pgrst.object');

  bool _match(Map<String, dynamic> row, Map<String, List<String>> q) {
    for (final e in q.entries) {
      if (const {'select', 'order', 'limit', 'offset', 'on_conflict', 'columns', 'and'}.contains(e.key)) continue;
      if (e.key == 'or') {
        if (!_or(row, e.value.first)) return false;
        continue;
      }
      if (e.value.any((v) => !_test(row[e.key], v))) return false;
    }
    return true;
  }

  bool _or(Map<String, dynamic> row, String v) {
    final parts = <String>[];
    var depth = 0, start = 1;
    for (var i = 0; i < v.length; i++) {
      if (v[i] == '(') depth++;
      if (v[i] == ')') depth--;
      if ((v[i] == ',' && depth == 1) || (depth == 0 && i == v.length - 1)) {
        parts.add(v.substring(start, i));
        start = i + 1;
      }
    }
    return parts.any((p) {
      final all = p.startsWith('and(') ? p.substring(4, p.length - 1).split(',') : [p];
      return all.every((x) {
        final i = x.indexOf('.');
        return _test(row[x.substring(0, i)], x.substring(i + 1));
      });
    });
  }

  bool _test(Object? value, String f) {
    if (f.startsWith('not.')) return !_test(value, f.substring(4));
    final i = f.indexOf('.');
    final op = f.substring(0, i), arg = f.substring(i + 1);
    final s = '$value';
    return switch (op) {
      'eq' => s == arg,
      'neq' => s != arg,
      'gt' => value != null && s.compareTo(arg) > 0,
      'lt' => value != null && s.compareTo(arg) < 0,
      'gte' => value != null && s.compareTo(arg) >= 0,
      'lte' => value != null && s.compareTo(arg) <= 0,
      'is' => arg == 'null' ? value == null : s == arg,
      'in' => arg.substring(1, arg.length - 1).split(',').map((x) => x.replaceAll('"', '')).contains(s),
      'ilike' || 'like' => s.toLowerCase().contains(arg.replaceAll(RegExp(r'[%*\\]'), '').toLowerCase()),
      _ => true,
    };
  }
}
