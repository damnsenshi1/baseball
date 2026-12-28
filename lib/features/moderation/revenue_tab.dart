import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/design/bb.dart';
import '../../core/media/xfile_upload.dart';
import '../../core/social/people_picker.dart';
import '../live_scores/match_data.dart' show monthsShort;
import '../live_scores/match_providers.dart' show turkeyToday;
import '../monetization/monetization.dart';

typedef _Row = Map<String, dynamic>;

/// Reklam ve Plus yönetimi. Her şey kapalı başlar.
class RevenueTab extends ConsumerStatefulWidget {
  const RevenueTab({super.key, required this.owner});
  final bool owner;
  @override
  ConsumerState<RevenueTab> createState() => _RevenueTabState();
}

class _RevenueTabState extends ConsumerState<RevenueTab> {
  final _c = Supabase.instance.client;
  _Row? _settings;
  List<_Row> _rows = const [];
  Map<String, _Row> _report = const {};
  List<_Row> _plus = const [];
  bool _failed = false, _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait<Object?>([_c.from('monetization').select().limit(1), _c.from('sponsors').select().order('created_at', ascending: false), _c.rpc('sponsor_report'), _c.rpc('staff_plus_list')]);
      if (!mounted) return;
      setState(() {
        _settings = (r[0]! as List).first as _Row;
        _rows = List<_Row>.from(r[1]! as List);
        _report = {for (final x in (r[2] as List?) ?? const []) '${x['sponsor_id']}': Map<String, dynamic>.from(x as Map)};
        _plus = [for (final x in (r[3] as List?) ?? const []) Map<String, dynamic>.from(x as Map)];
        _failed = false;
      });
      ref.invalidate(monetizationProvider);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _do(Future<Object?> Function() f, [String done = '']) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await f();
      if (r is List && r.isEmpty) throw StateError('değişmedi');
      await _load();
      if (done.isNotEmpty && mounted) showMessage(context, done);
    } catch (_) {
      if (mounted) showMessage(context, 'Kaydedilemedi. Bağlantını kontrol et.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setting(_Row v) => _do(() => _c.from('monetization').update({...v, 'updated_at': DateTime.now().toUtc().toIso8601String()}).eq('id', true).select('id'));

  Future<void> _edit([_Row? row]) async {
    final v = await Navigator.of(context).push<_Row>(MaterialPageRoute(builder: (_) => _SponsorForm(row: row)));
    if (v == null) return;
    await _do(() => row == null ? _c.from('sponsors').insert(v) : _c.from('sponsors').update(v).eq('id', row['id']).select('id'));
  }

  Future<void> _gift({_Row? to}) async {
    final me = _c.auth.currentUser!.id;
    var p = to;
    if (p == null) {
      final who = await showModalBottomSheet<String>(
        context: context,
        builder: (s) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(leading: const Icon(Icons.person_rounded), title: const Text('Kendime'), subtitle: const Text('Plus’ı kendi hesabında dene.'), onTap: () => Navigator.pop(s, 'ben')),
            ListTile(leading: const Icon(Icons.group_outlined), title: const Text('Başka birine'), onTap: () => Navigator.pop(s, 'baska')),
          ]),
        ),
      );
      if (who == null || !mounted) return;
      p = who == 'ben' ? {'id': me} : await showPeoplePicker(context, ref, title: 'Kime Plus veriyorsun?');
    }
    if (p == null || !mounted) return;
    final id = p['id'];
    final days = await showModalBottomSheet<int>(
      context: context,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (d, label) in const [(7, '7 gün'), (30, '30 gün'), (365, '1 yıl'), (0, 'Hediye Plus’ı geri al')]) ListTile(title: Text(label), onTap: () => Navigator.pop(s, d)),
        ]),
      ),
    );
    if (days == null) return;
    await _do(() => _c.rpc('gift_plus', params: {'p_user': id, 'p_days': days}), days == 0 ? 'Plus geri alındı.' : 'Plus tanımlandı.');
  }

  /// Yalnızca yönetimin gördüğü, her yere çıkan hazır reklam.
  Future<void> _trial() async {
    final n = turkeyToday();
    String day(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    await _do(() async {
      await _c.from('sponsors').insert({
        'advertiser': 'Deneme reklamı', 'body': 'Reklamlar üyelere böyle görünecek. Bunu yalnızca yönetim görür.', 'button': 'Siteyi aç', 'target': 'https://senshilabs.com.tr', //
        'places': ['akis', 'video', 'oyun'], 'starts_on': day(n), 'ends_on': day(DateTime(n.year, n.month, n.day + 6)), 'trial': true,
      });
      return _settings?['sponsors_on'] == true ? null : _c.from('monetization').update({'sponsors_on': true}).eq('id', true).select('id');
    }, 'Deneme reklamı açıldı. Ana sayfaya, videolara ve oyunlara bak.');
  }

  static String _day(Object? v) {
    final d = DateTime.parse('$v');
    return '${d.day} ${monthsShort[d.month - 1]}';
  }

  (String, bool) _state(_Row r) {
    final now = turkeyToday(), today = DateTime(now.year, now.month, now.day);
    if (r['active'] != true) return ('Durduruldu', false);
    if (DateTime.parse('${r['starts_on']}').isAfter(today)) return ('Başlamadı', false);
    if (DateTime.parse('${r['ends_on']}').isBefore(today)) return ('Süresi bitti', false);
    return _settings?['sponsors_on'] == true ? ('Yayında', true) : ('Hazır, reklamlar kapalı', false);
  }

  Map<String, int> _numbers(_Row r) => {for (final k in ['views', 'people', 'clicks', 'hides']) k: (_report['${r['id']}']?[k] as num?)?.toInt() ?? 0};

  Future<void> _copyReport(_Row r) async {
    final n = _numbers(r), rate = n['views'] == 0 ? '0' : (n['clicks']! * 100 / n['views']!).toStringAsFixed(1).replaceAll('.', ',');
    await Clipboard.setData(ClipboardData(text: 'BASEBALL reklam raporu\n${r['advertiser']}\n${_day(r['starts_on'])} – ${_day(r['ends_on'])}\n\nGörüntülenme: ${n['views']}\nGünlük tekil kişi toplamı: ${n['people']}\nTıklama: ${n['clicks']}\nTıklama oranı: %$rate'));
    if (mounted) showMessage(context, 'Rapor kopyalandı. İşletmeye WhatsApp’tan yapıştırabilirsin.');
  }

  @override
  Widget build(BuildContext context) {
    final s = _settings;
    if (s == null) return _failed ? EmptyNote(text: 'Gelir ayarları yüklenemedi.', action: 'Tekrar dene', onAction: _load) : const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        SwitchListTile(title: const Text('Reklamları göster'), subtitle: Text(s['sponsors_on'] == true && _rows.isEmpty ? 'Açık, ama henüz reklam eklenmedi. Aşağıdan ekle.' : 'Kapalıyken hiçbir üye reklam görmez.'), value: s['sponsors_on'] == true, onChanged: _busy ? null : (v) => _setting({'sponsors_on': v})),
        ListTile(
          title: const Text('Reklam sıklığı'),
          subtitle: const Text('Akışta ve videolarda'),
          trailing: DropdownButton<int>(
            value: (s['sponsor_every'] as num).toInt(),
            onChanged: _busy ? null : (v) => v == null ? null : _setting({'sponsor_every': v}),
            items: [for (final n in {6, 8, 10, 15, 20, (s['sponsor_every'] as num).toInt()}.toList()..sort()) DropdownMenuItem(value: n, child: Text('$n paylaşımda bir'))],
          ),
        ),
        SwitchListTile(title: const Text('Plus sayfasını göster'), subtitle: const Text('Satın alma, uygulama Google Play’e çıkınca eklenecek.'), value: s['plus_on'] == true, onChanged: _busy ? null : (v) => _setting({'plus_on': v})),
        if (widget.owner) SettingRow('Birine Plus hediye et', onTap: _busy ? null : _gift),
        for (final p in _plus)
          ListTile(leading: const Icon(Icons.verified_outlined), title: Text('${p['name']}'), subtitle: Text('${_day('${p['until']}')} gününe kadar Plus'), trailing: widget.owner && p['source'] == 'hediye' ? TextButton(onPressed: _busy ? null : () => _do(() => _c.rpc('gift_plus', params: {'p_user': p['id'], 'p_days': 0}), 'Plus geri alındı.'), child: const Text('Geri al')) : null),
        const SectionTitle('Reklamlar'),
        if (ref.watch(monetizationProvider).valueOrNull?.plus == true) const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 12), child: Text('Şu an Plus üyesisin, bu yüzden sana reklam görünmez.')),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: FilledButton.icon(onPressed: _busy ? null : _edit, icon: const Icon(Icons.add_rounded), label: const Text('Reklam ekle'))),
        if (!_rows.any((r) => r['trial'] == true)) Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 0), child: OutlinedButton(onPressed: _busy ? null : _trial, child: const Text('Deneme reklamı göster'))),
        if (_rows.isEmpty) const Padding(padding: EdgeInsets.only(top: 24), child: EmptyNote(text: 'Anlaştığın işletmenin reklamını buradan eklersin.')),
        for (final r in _rows) _card(r),
      ]),
    );
  }

  Widget _card(_Row r) {
    final c = Theme.of(context).colorScheme, t = Theme.of(context).textTheme;
    final (state, live) = _state(r);
    final n = _numbers(r);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(border: Border.all(color: c.outlineVariant), borderRadius: BorderRadius.circular(18)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 6, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('${r['advertiser']}', style: t.titleMedium)),
              PopupMenuButton<String>(
                tooltip: 'Reklam seçenekleri',
                onSelected: (v) async {
                  switch (v) {
                    case 'edit':
                      await _edit(r);
                    case 'report':
                      await _copyReport(r);
                    case 'toggle':
                      await _do(() => _c.from('sponsors').update({'active': r['active'] != true}).eq('id', r['id']).select('id'));
                    case 'delete':
                      if (await askConfirm(context, title: 'Reklam silinsin mi?', text: 'Raporu da silinir. Sayılar lazımsa önce raporu kopyala.', yes: 'Sil', danger: true)) await _do(() => _c.from('sponsors').delete().eq('id', r['id']));
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('Düzenle')),
                  PopupMenuItem(value: 'toggle', child: Text(r['active'] == true ? 'Durdur' : 'Devam ettir')),
                  const PopupMenuItem(value: 'report', child: Text('Raporu kopyala')),
                  const PopupMenuItem(value: 'delete', child: Text('Sil')),
                ],
              ),
            ]),
            Text('$state, ${_day(r['starts_on'])} – ${_day(r['ends_on'])}', style: t.bodyMedium?.copyWith(color: live ? const Color(0xFF1F7A3D) : c.onSurfaceVariant, fontWeight: FontWeight.w600)),
            if ('${r['note']}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4, right: 10), child: Text('Not: ${r['note']}', style: t.bodyMedium)),
            const SizedBox(height: 12),
            Row(children: [
              for (final (label, k) in const [('Görüntülenme', 'views'), ('Tıklama', 'clicks'), ('Gizleyen', 'hides')])
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${n[k]}', style: display(28, color: c.onSurface)), FittedBox(child: Text(label, style: t.bodySmall))])),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _SponsorForm extends StatefulWidget {
  const _SponsorForm({this.row});
  final _Row? row;
  @override
  State<_SponsorForm> createState() => _SponsorFormState();
}

class _SponsorFormState extends State<_SponsorForm> {
  late final _t = {for (final k in ['advertiser', 'body', 'button', 'target', 'note']) k: TextEditingController(text: '${widget.row?[k] ?? (k == 'button' ? 'İncele' : '')}')};
  late String _image = '${widget.row?['image_url'] ?? ''}';
  late final _places = {for (final p in (widget.row?['places'] as List?) ?? const ['akis', 'video']) '$p'};
  late DateTimeRange _range;
  bool _uploading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final n = turkeyToday(), today = DateTime(n.year, n.month, n.day);
    _range = widget.row == null ? DateTimeRange(start: today, end: today.add(const Duration(days: 29))) : DateTimeRange(start: DateTime.parse('${widget.row!['starts_on']}'), end: DateTime.parse('${widget.row!['ends_on']}'));
  }

  @override
  void dispose() {
    for (final c in _t.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pick() async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1440, imageQuality: 88);
    if (f == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final ext = f.name.split('.').last.toLowerCase();
      final url = await uploadXFileToStorage(file: f, bucket: 'post-media', folder: Supabase.instance.client.auth.currentUser!.id, extension: const {'png', 'webp'}.contains(ext) ? ext : 'jpg', maxBytes: 8 * 1024 * 1024);
      if (mounted) setState(() => _image = url);
    } catch (_) {
      if (mounted) showMessage(context, 'Görsel yüklenemedi. Tekrar dene.');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  /// Telefon numarası yazılırsa arama, alan adı yazılırsa güvenli bağlantı olur.
  static String? target(String v) {
    final x = v.trim();
    if (RegExp(r'^\+?[0-9 ()-]{7,20}$').hasMatch(x)) {
      final d = x.replaceAll(RegExp(r'[^0-9+]'), '');
      return RegExp(r'^\+?[0-9]{7,15}$').hasMatch(d) ? 'tel:$d' : null;
    }
    if (RegExp(r'^tel:\+?[0-9]{7,15}$').hasMatch(x)) return x;
    final url = x.replaceFirst(RegExp('^http://', caseSensitive: false), 'https://');
    final u = Uri.tryParse(url.startsWith(RegExp('https://', caseSensitive: false)) ? url : 'https://$url');
    return u == null || !u.host.contains('.') || x.contains(' ') || (x.contains(':') && !x.contains('://')) ? null : u.toString();
  }

  void _save() {
    String v(String k) => _t[k]!.text.trim();
    final to = target(v('target'));
    final e = v('advertiser').length < 2 ? 'İşletmenin adını yaz.' : v('body').length < 2 ? 'Reklam yazısını yaz.' : v('button').length < 2 ? 'Düğme yazısını yaz.' : to == null ? 'Geçerli bir bağlantı ya da telefon yaz.' : _places.isEmpty ? 'En az bir yer seç.' : null;
    if (e != null) return setState(() => _error = e);
    String day(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    Navigator.pop(context, <String, dynamic>{'advertiser': v('advertiser'), 'body': v('body'), 'button': v('button'), 'target': to, 'note': v('note'), 'image_url': _image, 'places': _places.toList(), 'starts_on': day(_range.start), 'ends_on': day(_range.end)});
  }

  @override
  Widget build(BuildContext context) {
    String d(DateTime x) => '${x.day} ${monthsShort[x.month - 1]}';
    Widget field(String k, String label, {int max = 60, int lines = 1, String? helper, TextInputType? type}) => Padding(
          padding: const EdgeInsets.only(top: 14),
          child: TextField(controller: _t[k], maxLength: max, minLines: 1, maxLines: lines, keyboardType: type, textCapitalization: k == 'target' ? TextCapitalization.none : TextCapitalization.sentences, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: label, helperText: helper, helperMaxLines: 3, counterText: '')),
        );
    return Scaffold(
      appBar: PageHeader(title: widget.row == null ? 'Reklam ekle' : 'Reklamı düzenle'),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 28), children: [
        field('advertiser', 'İşletmenin adı'),
        field('body', 'Reklam yazısı', max: 280, lines: 5, helper: 'Bahis, alkol ve tütün reklamı ekleme.'),
        field('button', 'Düğme yazısı', max: 24),
        field('target', 'Bağlantı ya da telefon', max: 400, type: TextInputType.url, helper: 'WhatsApp için wa.me/905… biçiminde yaz.'),
        const SizedBox(height: 14),
        OutlinedButton.icon(onPressed: _uploading ? null : _pick, icon: const Icon(Icons.image_outlined), label: Text(_uploading ? 'Görsel yükleniyor' : _image.isEmpty ? 'Görsel seç' : 'Görseli değiştir')),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () async {
            final r = await showDateRangePicker(context: context, initialDateRange: _range, firstDate: DateTime(_range.start.year - 1), lastDate: DateTime(_range.start.year + 3));
            if (r != null && mounted) setState(() => _range = r);
          },
          icon: const Icon(Icons.date_range_rounded),
          label: Text('${d(_range.start)} – ${d(_range.end)}'),
        ),
        const SizedBox(height: 14),
        Wrap(spacing: 8, children: [
          for (final (k, label) in const [('akis', 'Ana akış'), ('video', 'Kısa videolar'), ('oyun', 'Oyunlar')])
            FilterChip(label: Text(label), selected: _places.contains(k), onSelected: (v) => setState(() => v ? _places.add(k) : _places.remove(k))),
        ]),
        field('note', 'Anlaşma notu (yalnızca yönetim görür)', max: 300, lines: 3),
        const SectionTitle('Önizleme'),
        ClipRect(child: SponsorCard(Sponsor(id: 'onizleme', advertiser: _t['advertiser']!.text.isEmpty ? 'İşletme adı' : _t['advertiser']!.text, body: _t['body']!.text.isEmpty ? 'Reklam yazısı' : _t['body']!.text, image: _image, button: _t['button']!.text), preview: true)),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 16))),
        const SizedBox(height: 16),
        FilledButton(onPressed: _uploading ? null : _save, child: const Text('Kaydet')),
      ]),
    );
  }
}
