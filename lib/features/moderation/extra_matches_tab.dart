import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/design/bb.dart';
import '../../services/free_sports_api.dart';
import '../live_scores/match_data.dart';
import '../live_scores/match_providers.dart';

/// Skor kaynaklarında olmayan maçlar buradan eklenir ve yönetilir. Skor değişince
/// takımı takip edenlere gol bildirimi en geç yirmi saniyede gider.
class ExtraMatchesTab extends ConsumerStatefulWidget {
  const ExtraMatchesTab({super.key});
  @override
  ConsumerState<ExtraMatchesTab> createState() => _ExtraMatchesTabState();
}

class _ExtraMatchesTabState extends ConsumerState<ExtraMatchesTab> {
  static const _next = {'pre': ('h1', 'Maçı başlat'), 'h1': ('ht', 'İlk yarı bitti'), 'ht': ('h2', 'İkinci yarıyı başlat'), 'h2': ('post', 'Maçı bitir'), 'et': ('pen', 'Penaltılara geç'), 'pen': ('post', 'Maçı bitir')};
  List<Map<String, dynamic>>? _rows;
  bool _failed = false, _busy = false;
  SupabaseQueryBuilder get _t => Supabase.instance.client.from('extra_matches');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _t.select().gte('starts_at', DateTime.now().toUtc().subtract(const Duration(days: 7)).toIso8601String()).order('starts_at', ascending: true);
      if (mounted) setState(() {
        _rows = r;
        _failed = false;
      });
      ref.invalidate(nextTurkishProvider);
      ref.invalidate(footballDateProvider);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _do(Future<Object?> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
      await _load();
    } catch (_) {
      if (mounted) showMessage(context, 'Kaydedilemedi. Bağlantını kontrol et.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _set(Map<String, dynamic> m, Map<String, dynamic> v) => _do(() => _update(m, v));

  Future<void> _update(Map<String, dynamic> m, Map<String, dynamic> v) async {
    final done = await _t.update(v).eq('id', m['id']).select('id');
    if (done.isEmpty) throw StateError('maç güncellenmedi');
  }

  Future<void> _edit([Map<String, dynamic>? m]) async {
    final v = await showModalBottomSheet<Map<String, dynamic>>(context: context, isScrollControlled: true, useSafeArea: true, builder: (_) => _Form(row: m));
    if (v == null) return;
    await _do(() => m == null ? _t.insert(v) : _update(m, v));
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    if (_failed && rows == null) return EmptyNote(text: 'Maçlar yüklenemedi.', action: 'Tekrar dene', onAction: _load);
    if (rows == null) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Text('Süper Kupa gibi skor kaynaklarında olmayan maçları buradan yönetirsin. Skoru artırınca takımı takip edenlere gol bildirimi gider.', style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: _busy ? null : _edit, icon: const Icon(Icons.add_rounded), label: const Text('Maç ekle')),
        for (final m in rows) _card(m),
        if (rows.isEmpty) const Padding(padding: EdgeInsets.only(top: 30), child: EmptyNote(text: 'Eklenmiş maç yok.')),
      ]),
    );
  }

  Widget _card(Map<String, dynamic> m) {
    final t = Theme.of(context).textTheme;
    final e = FreeSportsApi.extraEvent(m);
    final d = turkeyTime(e.date)!;
    final phase = '${m['phase']}', next = _next[phase];
    Widget side(String name, String key) {
      final n = (m[key] as num).toInt();
      return Row(children: [
        Expanded(child: Text(name, style: t.titleMedium)),
        if (e.started || e.live) IconButton(tooltip: '$name skorunu azalt', onPressed: _busy || n == 0 ? null : () => _set(m, {key: n - 1}), icon: const Icon(Icons.remove_circle_outline_rounded)),
        if (e.started || e.live) SizedBox(width: 34, child: Text('$n', textAlign: TextAlign.center, style: display(26, color: Theme.of(context).colorScheme.onSurface))),
        if (e.started || e.live) IconButton(tooltip: '$name gol', onPressed: _busy ? null : () => _set(m, {key: n + 1}), icon: const Icon(Icons.add_circle_rounded)),
      ]);
    }

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: DecoratedBox(
        decoration: BoxDecoration(border: Border.all(color: Theme.of(context).colorScheme.outlineVariant), borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text([m['competition'], if ('${m['round']}'.isNotEmpty) m['round'], '${d.day} ${monthsShort[d.month - 1]}', matchClock(e)].join(', '), style: t.bodySmall)),
              PopupMenuButton<String>(
                tooltip: 'Maç seçenekleri',
                onSelected: (v) async {
                  if (v == 'edit') return _edit(m);
                  if (v != 'delete') return _set(m, {'phase': v});
                  if (await askConfirm(context, title: 'Maç silinsin mi?', yes: 'Sil', danger: true)) await _do(() => _t.delete().eq('id', m['id']));
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('Düzenle')),
                  if (phase == 'h2') const PopupMenuItem(value: 'et', child: Text('Uzatmaya geç')),
                  if (phase == 'pre') const PopupMenuItem(value: 'off', child: Text('Ertelendi')),
                  if (phase != 'pre') const PopupMenuItem(value: 'pre', child: Text('Başlamamış yap')),
                  const PopupMenuItem(value: 'delete', child: Text('Sil')),
                ],
              ),
            ]),
            side('${m['home']}', 'home_score'),
            side('${m['away']}', 'away_score'),
            if (next != null) Padding(padding: const EdgeInsets.only(top: 8, right: 8), child: SizedBox(width: double.infinity, child: OutlinedButton(onPressed: _busy ? null : () => _set(m, {'phase': next.$1}), child: Text(next.$2)))),
          ]),
        ),
      ),
    );
  }
}

class _Form extends StatefulWidget {
  const _Form({this.row});
  final Map<String, dynamic>? row;
  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  late final _c = {for (final k in ['competition', 'round', 'home', 'away', 'venue']) k: TextEditingController(text: '${widget.row?[k] ?? ''}')};
  late DateTime? _at = widget.row == null ? null : turkeyTime(DateTime.parse('${widget.row!['starts_at']}').toUtc());
  String? _error;

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pick() async {
    final n = _at ?? turkeyToday().add(const Duration(hours: 20));
    final d = await showDatePicker(context: context, initialDate: n, firstDate: DateTime(n.year - 1), lastDate: DateTime(n.year + 2));
    if (d == null || !mounted) return;
    final h = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(n));
    if (h != null && mounted) setState(() => _at = DateTime(d.year, d.month, d.day, h.hour, h.minute));
  }

  void _save() {
    final v = {for (final e in _c.entries) e.key: e.value.text.trim()};
    if ([v['competition']!, v['home']!, v['away']!].any((x) => x.length < 2) || _at == null) return setState(() => _error = 'Organizasyon, iki takım ve saat gerekli.');
    final a = _at!;
    // Girilen saat Türkiye saatidir.
    Navigator.pop(context, {...v, 'starts_at': DateTime.utc(a.year, a.month, a.day, a.hour, a.minute).subtract(const Duration(hours: 3)).toIso8601String()});
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.row == null ? 'Maç ekle' : 'Maçı düzenle', style: Theme.of(context).textTheme.titleLarge),
          for (final (k, label) in [('competition', 'Organizasyon (ör. Süper Kupa)'), ('round', 'Tur (isteğe bağlı)'), ('home', 'Ev sahibi'), ('away', 'Deplasman'), ('venue', 'Stat (isteğe bağlı)')])
            Padding(padding: const EdgeInsets.only(top: 12), child: TextField(controller: _c[k], maxLength: k == 'venue' ? 100 : 60, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: label, counterText: ''))),
          const SizedBox(height: 12),
          OutlinedButton.icon(onPressed: _pick, icon: const Icon(Icons.schedule_rounded), label: Text(_at == null ? 'Gün ve saat seç' : '${_at!.day} ${monthsShort[_at!.month - 1]} ${_at!.year}, ${_at!.hour.toString().padLeft(2, '0')}:${_at!.minute.toString().padLeft(2, '0')}')),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          const SizedBox(height: 12),
          FilledButton(onPressed: _save, child: const Text('Kaydet')),
        ]),
      );
}
