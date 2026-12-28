import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/design/bb.dart';
import '../../core/music/music_picker.dart';
import '../../core/social/people_picker.dart';
import '../communities/communities_screen.dart' show communitySports;
import '../culture/sport_culture_screen.dart' show CultureItem, cultureCatalog;
import '../feed/widgets/post_actions.dart' show cleanPostText;
import '../profile/data/game_repository.dart';
import '../shop/shop.dart';

typedef _Row = Map<String, dynamic>;
final _db = Supabase.instance.client;
List<_Row> _rows(Object? v) => [for (final x in (v as List?) ?? const []) Map<String, dynamic>.from(x as Map)];
String _dayMonth(Object? v) {
  final d = DateTime.parse('$v').toLocal();
  return '${d.day}.${d.month.toString().padLeft(2, '0')} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

String _why(Object e) => e is PostgrestException && e.message.contains('yetki_yok') ? 'Bu işlem için yetkin yok.' : 'Yapılamadı. Bağlantını kontrol edip tekrar dene.';

/// Paylaşılan gönderi ve videolar: yorumları kapatma, düzenleme geçmişi.
class PostsTab extends StatefulWidget {
  const PostsTab({super.key});
  @override
  State<PostsTab> createState() => _PostsTabState();
}

class _PostsTabState extends State<PostsTab> with AutomaticKeepAliveClientMixin {
  static const _kinds = {'hepsi': 'Hepsi', 'foto': 'Fotoğraf', 'video': 'Video', 'duzenlenen': 'Düzenlenen', 'kapali': 'Yoruma kapalı'};
  static const _edits = {
    'yazi': 'yazı değişti', 'fotograf_eklendi': 'fotoğraf eklendi', 'fotograf_kaldirildi': 'fotoğraf kaldırıldı', 'sira': 'fotoğraf sırası değişti', 'kapak': 'kapak değişti',
    'yorum_kapandi': 'yorumlar kapandı', 'yorum_acildi': 'yorumlar açıldı', 'yonetim_yorum_kapatti': 'yorumları yönetim kapattı', 'yonetim_yorum_acti': 'yorumları yönetim açtı',
    'begeni_gizlendi': 'beğeni gizlendi', 'begeni_acildi': 'beğeni göründü', 'gorunurluk': 'görünürlük değişti',
  };
  final _q = TextEditingController();
  String _kind = 'hepsi';
  List<_Row>? _list;
  bool _failed = false, _end = false, _more = false;
  Timer? _wait;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _wait?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    if (_more) return;
    _more = more;
    final kind = _kind, q = _q.text.trim();
    try {
      final r = _rows(await _db.rpc('staff_posts', params: {'p_kind': kind, 'p_query': q, if (more) 'p_before': _list!.last['created_at']}));
      if (!mounted || kind != _kind || q != _q.text.trim()) return;
      setState(() {
        _list = more ? [..._list!, ...r] : r;
        _end = r.length < 30;
        _failed = false;
      });
    } catch (_) {
      if (mounted && !more) setState(() => _failed = true);
    } finally {
      _more = false;
    }
  }

  Future<void> _lock(_Row r) async {
    final lock = r['comments_locked'] != true;
    if (lock && !await askConfirm(context, title: 'Yorumlar kapatılsın mı?', text: 'Sahibi de açamaz. Eski yorumlar silinmez.', yes: 'Kapat')) return;
    try {
      await _db.rpc('staff_lock_comments', params: {'p_post': r['id'], 'p_locked': lock});
      if (mounted) setState(() => r['comments_locked'] = lock);
    } catch (e) {
      if (mounted) showMessage(context, _why(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final t = Theme.of(context).textTheme, c = Theme.of(context).colorScheme, list = _list;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: TextField(
          controller: _q,
          decoration: const InputDecoration(hintText: 'Yazı ya da kullanıcı adı ara', prefixIcon: Icon(Icons.search_rounded)),
          onChanged: (_) {
            _wait?.cancel();
            _wait = Timer(const Duration(milliseconds: 400), _load);
          },
        ),
      ),
      SizedBox(
        height: 48,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
          for (final k in _kinds.entries)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: ChoiceChip(
                label: Text(k.value),
                selected: _kind == k.key,
                labelStyle: TextStyle(color: _kind == k.key ? c.onPrimary : null),
                onSelected: (_) {
                  setState(() {
                    _kind = k.key;
                    _list = null;
                  });
                  _load();
                },
              ),
            ),
        ]),
      ),
      Expanded(
        child: _failed
            ? EmptyNote(text: 'Gönderiler yüklenemedi.', action: 'Tekrar dene', onAction: _load)
            : list == null
                ? const Center(child: CircularProgressIndicator())
                : list.isEmpty
                    ? const EmptyNote(text: 'Bu süzgece uyan gönderi yok. Gizli hesapların paylaşımları burada görünmez.')
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView.separated(
                          padding: const EdgeInsets.only(bottom: 28),
                          itemCount: list.length,
                          separatorBuilder: (_, __) => const Divider(),
                          itemBuilder: (_, i) {
                            if (i == list.length - 1 && !_end) unawaited(_load(more: true));
                            final r = list[i], image = '${r['image'] ?? ''}', locked = r['comments_locked'] == true;
                            final edit = [for (final x in (r['last_edit'] as List?) ?? const []) _edits['$x'] ?? '$x'].join(', ');
                            return InkWell(
                              onTap: () => context.push('/post/${r['id']}'),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(16, 12, 4, 8),
                                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  if (image.isNotEmpty || r['media_type'] == 'video')
                                    Padding(
                                      padding: const EdgeInsets.only(right: 12),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: SizedBox(width: 72, height: 90, child: Stack(fit: StackFit.expand, children: [ColoredBox(color: c.surfaceContainerHigh), if (image.isNotEmpty) CachedNetworkImage(imageUrl: image, fit: BoxFit.cover), if (r['media_type'] == 'video') const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 34, shadows: [Shadow(blurRadius: 8)])])),
                                      ),
                                    ),
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text('${r['display_name'] ?? r['username']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium),
                                      if (cleanPostText('${r['text']}').isNotEmpty) Text(cleanPostText('${r['text']}'), maxLines: 3, overflow: TextOverflow.ellipsis, style: t.bodyMedium),
                                      const SizedBox(height: 4),
                                      Text('${_dayMonth(r['created_at'])}, ${r['likes']} beğeni, ${r['comments']} yorum', style: t.bodySmall),
                                      if (edit.isNotEmpty) Text('Son değişiklik: $edit', style: t.bodySmall),
                                      if (locked || r['allow_comments'] == false) Text(locked ? 'Yorumları yönetim kapattı' : 'Yorumları sahibi kapattı', style: t.bodySmall?.copyWith(color: c.tertiary, fontWeight: FontWeight.w700)),
                                    ]),
                                  ),
                                  IconButton(tooltip: locked ? 'Yorumları aç' : 'Yorumları kapat', onPressed: () => _lock(r), icon: Icon(locked ? Icons.mode_comment_outlined : Icons.comments_disabled_outlined)),
                                ]),
                              ),
                            );
                          },
                        ),
                      ),
      ),
    ]);
  }
}

/// Mağaza ürünleri, puanlar ve haftalık ödüller.
class ShopTab extends ConsumerStatefulWidget {
  const ShopTab({super.key, required this.owner});
  final bool owner;
  @override
  ConsumerState<ShopTab> createState() => _ShopTabState();
}

class _ShopTabState extends ConsumerState<ShopTab> {
  static const _slots = {'cerceve': 'Çerçeveler', 'kapak': 'Kapaklar', 'rozet': 'Rozetler', 'kart': 'Kartlar'};
  _Row? _data;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = Map<String, dynamic>.from(await _db.rpc('staff_shop') as Map);
      if (mounted) {
        setState(() {
          _data = r;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _edit(_Row i) async {
    final v = await showModalBottomSheet<({int price, bool active})>(context: context, isScrollControlled: true, builder: (_) => _PriceSheet(item: i));
    if (v == null) return;
    try {
      await _db.rpc('staff_shop_set', params: {'p_code': i['code'], 'p_price': v.price, 'p_active': v.active});
      ref.invalidate(shopProvider);
      await _load();
      if (mounted) showMessage(context, '${i['name']} güncellendi.');
    } catch (e) {
      if (mounted) showMessage(context, _why(e));
    }
  }

  Future<void> _points() async {
    final p = await showPeoplePicker(context, ref, title: 'Kimin puanı değişsin?');
    if (p == null || !mounted) return;
    await _give('${p['id']}', '${p['display_name'] ?? p['username']}');
  }

  Future<void> _give(String id, String name) async {
    final n = await showDialog<int>(context: context, builder: (_) => _AmountDialog(name: name));
    if (n == null || n == 0) return;
    try {
      final now = await _db.rpc('staff_points', params: {'p_user': id, 'p_amount': n});
      ref
        ..invalidate(shopProvider)
        ..invalidate(gameStatsProvider);
      await _load();
      if (mounted) showMessage(context, '$name artık $now puana sahip.');
    } catch (e) {
      if (mounted) showMessage(context, _why(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _data, t = Theme.of(context).textTheme;
    if (d == null) return _failed ? EmptyNote(text: 'Mağaza bilgileri yüklenemedi.', action: 'Tekrar dene', onAction: _load) : const Center(child: CircularProgressIndicator());
    final items = _rows(d['items']), prizes = _rows(d['prizes']);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        ListTile(title: const Text('Üyelerdeki toplam puan'), trailing: Text('${d['points']}', style: t.titleLarge)),
        ListTile(title: const Text('Satılan ürün'), trailing: Text('${items.fold<int>(0, (a, x) => a + ((x['sold'] as num?)?.toInt() ?? 0))}', style: t.titleLarge)),
        if (widget.owner) ...[
          SettingRow('Kendime puan ekle', onTap: () => _give(_db.auth.currentUser!.id, 'Hesabın')),
          SettingRow('Bir üyenin puanını değiştir', onTap: _points),
        ],
        for (final s in _slots.entries) ...[
          SectionTitle(s.value),
          for (final i in items.where((x) => x['slot'] == s.key))
            ListTile(
              leading: SizedBox(width: 56, height: 56, child: Opacity(opacity: i['active'] == true ? 1 : .4, child: FittedBox(child: SizedBox(width: 110, height: 110, child: ClipRRect(borderRadius: BorderRadius.circular(18), child: ShopArt(ShopItem(code: '${i['code']}', slot: s.key, name: ''))))))),
              title: Text('${i['name']}'),
              subtitle: Text([
                i['plus'] == true ? 'Plus üyelere' : i['price'] == 0 ? 'Ücretsiz' : i['now'] != i['price'] ? '${i['price']} puan, bu hafta ${i['now']}' : '${i['price']} puan',
                '${i['sold']} satış',
                if (i['active'] != true) 'satışta değil',
              ].join(', ')),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _edit(i),
            ),
        ],
        const SectionTitle('Haftanın ödülleri'),
        if (prizes.isEmpty) const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: Text('Henüz ödül dağıtılmadı. Her pazar gecesi, en az 5 kişinin oynadığı oyunlarda ilk üçe 100, 60 ve 30 puan verilir.')),
        for (final p in prizes) ListTile(dense: true, title: Text('${p['place']}. ${p['name']}'), subtitle: Text('${gameNames[p['game']] ?? p['game']}, ${p['week']} haftası'), trailing: Text('${p['bp']} puan')),
      ]),
    );
  }
}

class _PriceSheet extends StatefulWidget {
  const _PriceSheet({required this.item});
  final _Row item;
  @override
  State<_PriceSheet> createState() => _PriceSheetState();
}

class _PriceSheetState extends State<_PriceSheet> {
  late final _price = TextEditingController(text: '${widget.item['price']}');
  late bool _active = widget.item['active'] == true;
  String? _error;
  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${widget.item['name']}', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            TextField(controller: _price, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'Fiyat (puan)', errorText: _error, helperText: '0 yazarsan herkes ücretsiz kullanır.')),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Mağazada satışta'), subtitle: const Text('Kapatınca alanlarda durur, yeni kimse alamaz.'), value: _active, onChanged: (v) => setState(() => _active = v)),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: () {
                final n = int.tryParse(_price.text.trim());
                if (n == null || n < 0 || n > 100000) return setState(() => _error = '0 ile 100000 arasında bir sayı yaz.');
                Navigator.pop(context, (price: n, active: _active));
              },
              child: const Text('Kaydet'),
            ),
          ]),
        ),
      );
}

class _AmountDialog extends StatefulWidget {
  const _AmountDialog({required this.name});
  final String name;
  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  final _n = TextEditingController(text: '500');
  @override
  void dispose() {
    _n.dispose();
    super.dispose();
  }

  void _done(int sign) {
    final n = int.tryParse(_n.text.trim());
    if (n != null && n > 0 && n <= 5000) Navigator.pop(context, n * sign);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.name),
        content: TextField(controller: _n, autofocus: true, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Puan', helperText: 'En çok 5000. İşlem kayda geçer.')),
        actions: [
          TextButton(onPressed: () => _done(-1), child: const Text('Geri al')),
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(96, 44)), onPressed: () => _done(1), child: const Text('Ekle')),
        ],
      );
}

const gameNames = {'penalti': 'Penaltı', 'frikik': 'Frikik', 'kaleci': 'Kaleci', 'beyzbol': 'Beyzbol', 'basket': 'Basket', 'refleks': 'Refleks', 'bilgi': 'Spor bilgisi'};

/// Sorular ve haftanın skorları.
class GamesTab extends StatefulWidget {
  const GamesTab({super.key});
  @override
  State<GamesTab> createState() => _GamesTabState();
}

class _GamesTabState extends State<GamesTab> {
  static const _kinds = {'gundem': 'Günün maçları', 'bilgi': 'Bilgi', 'sporcu': 'Sporcuyu bul', 'takim': 'Takımı bul'};
  final _q = TextEditingController();
  bool _scores = false, _failed = false, _end = false;
  String _kind = 'gundem', _game = 'penalti';
  int _total = 0;
  List<_Row>? _list;
  Timer? _wait;
  Set<String> _closed = {};

  Future<void> _loadClosed() async {
    try {
      final r = await _db.from('closed_games').select('game');
      if (mounted) setState(() => _closed = {for (final x in r) '${x['game']}'});
    } catch (_) {
      // Liste gelmezse anahtar açık görünür; skorlar yine yüklenir.
    }
  }

  @override
  void initState() {
    super.initState();
    _loadClosed();
    _load();
  }

  @override
  void dispose() {
    _wait?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    final key = '$_scores$_kind$_game${_q.text}';
    try {
      final List<_Row> rows;
      if (_scores) {
        rows = _rows(await _db.rpc('staff_scores', params: {'p_game': _game}));
      } else {
        final r = Map<String, dynamic>.from(await _db.rpc('staff_quiz', params: {'p_kind': _kind, 'p_query': _q.text.trim(), 'p_offset': more ? _list!.length : 0}) as Map);
        rows = _rows(r['rows']);
        _total = (r['total'] as num?)?.toInt() ?? 0;
      }
      if (!mounted || key != '$_scores$_kind$_game${_q.text}') return;
      setState(() {
        _list = more ? [..._list!, ...rows] : rows;
        _end = _scores || rows.length < 40;
        _failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _pick(VoidCallback f) {
    setState(() {
      f();
      _list = null;
      _failed = false;
    });
    _load();
  }

  Future<void> _run(Future<Object?> Function() f, String done) async {
    try {
      await f();
      await _load();
      if (mounted) showMessage(context, done);
    } catch (e) {
      if (mounted) showMessage(context, e is PostgrestException && e.code == '23505' ? 'Bu soru zaten var.' : _why(e));
    }
  }

  Future<void> _question([_Row? row]) async {
    final v = await Navigator.of(context).push<_Row>(MaterialPageRoute(builder: (_) => _QuestionForm(row: row)));
    if (v == null) return;
    if (v['delete'] == true) return _run(() => _db.rpc('staff_quiz_delete', params: {'p_id': row!['id']}), 'Soru silindi.');
    await _run(() => _db.rpc('staff_quiz_save', params: {'p_id': row?['id'], 'p_kind': _kind == 'gundem' && row == null ? 'bilgi' : _kind, ...v}), row == null ? 'Soru eklendi.' : 'Soru güncellendi.');
  }

  Future<void> _dropScore(_Row r) async {
    if (!await askConfirm(context, title: 'Skor silinsin mi?', text: '${r['name']} sıralamadan düşer, bu oyundan aldığı ${r['bp']} puan geri alınır.', yes: 'Sil', danger: true)) return;
    await _run(() => _db.rpc('staff_score_delete', params: {'p_session': r['id']}), 'Skor silindi.');
  }

  @override
  Widget build(BuildContext context) {
    final list = _list, c = Theme.of(context).colorScheme, t = Theme.of(context).textTheme;
    Widget chips(Map<String, String> m, String now, ValueChanged<String> pick) => SizedBox(
          height: 48,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
            for (final e in m.entries) Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: ChoiceChip(label: Text(e.value), selected: now == e.key, labelStyle: TextStyle(color: now == e.key ? c.onPrimary : null), onSelected: (_) => pick(e.key))),
          ]),
        );
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
        child: SegmentedButton<bool>(showSelectedIcon: false, segments: const [ButtonSegment(value: false, label: Text('Sorular')), ButtonSegment(value: true, label: Text('Skorlar'))], selected: {_scores}, onSelectionChanged: (v) => _pick(() => _scores = v.first)),
      ),
      if (_scores) chips({for (final e in gameNames.entries) e.key: e.value}, _game, (k) => _pick(() => _game = k)) else chips(_kinds, _kind, (k) => _pick(() => _kind = k)),
      if (_scores && !const {'refleks', 'bilgi'}.contains(_game))
        SwitchListTile(
          title: Text('${gameNames[_game]} oyunu açık'),
          subtitle: const Text('Kapatınca oyunlar listesinden kalkar.'),
          value: !_closed.contains(_game),
          onChanged: (v) => _run(() async {
            await _db.rpc('staff_game_open', params: {'p_game': _game, 'p_open': v});
            await _loadClosed();
            return null;
          }, v ? 'Oyun açıldı.' : 'Oyun kapatıldı.'),
        ),
      if (!_scores)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _q,
                decoration: const InputDecoration(hintText: 'Soru ara', prefixIcon: Icon(Icons.search_rounded)),
                onChanged: (_) {
                  _wait?.cancel();
                  _wait = Timer(const Duration(milliseconds: 400), _load);
                },
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(tooltip: 'Soru ekle', onPressed: _question, icon: const Icon(Icons.add_rounded)),
          ]),
        ),
      Expanded(
        child: _failed
            ? EmptyNote(text: 'Yüklenemedi.', action: 'Tekrar dene', onAction: _load)
            : list == null
                ? const Center(child: CircularProgressIndicator())
                : list.isEmpty
                    ? EmptyNote(text: _scores ? 'Bu hafta bu oyunda skor yok.' : 'Soru yok.')
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView.builder(
                          padding: const EdgeInsets.only(bottom: 28),
                          itemCount: list.length + (_scores ? 0 : 1),
                          itemBuilder: (_, n) {
                            if (!_scores && n == 0) return Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 4), child: Text('Kullanımda $_total soru var.', style: t.bodySmall));
                            final r = list[_scores ? n : n - 1];
                            if (_scores) {
                              return ListTile(
                                leading: SizedBox(width: 30, child: Text('${n + 1}', style: t.titleLarge)),
                                title: Text('${r['name']}'),
                                subtitle: Text('${r['level'] == null ? '' : '${const ['Kolay', 'Orta', 'Zor'][((r['level'] as num).toInt() - 1).clamp(0, 2)]}, '}${r['seconds']} saniye sürdü, ${_dayMonth(r['finished_at'])}'),
                                trailing: Row(mainAxisSize: MainAxisSize.min, children: [Text(_game == 'refleks' ? '${r['score']} ms' : '${r['score']}', style: t.titleMedium), IconButton(tooltip: 'Skoru sil', onPressed: () => _dropScore(r), icon: Icon(Icons.delete_outline_rounded, color: c.error))]),
                              );
                            }
                            if (n == list.length && !_end) unawaited(_load(more: true));
                            return ListTile(title: Text('${r['question']}'), subtitle: Text('Cevap: ${r['answer']}'), trailing: const Icon(Icons.edit_outlined), onTap: () => _question(r));
                          },
                        ),
                      ),
      ),
    ]);
  }
}

class _QuestionForm extends StatefulWidget {
  const _QuestionForm({this.row});
  final _Row? row;
  @override
  State<_QuestionForm> createState() => _QuestionFormState();
}

class _QuestionFormState extends State<_QuestionForm> {
  late final _t = [TextEditingController(text: '${widget.row?['question'] ?? ''}'), TextEditingController(text: '${widget.row?['answer'] ?? ''}'), for (var i = 0; i < 3; i++) TextEditingController(text: '${(widget.row?['wrong'] as List?)?[i] ?? ''}')];
  String? _error;
  @override
  void dispose() {
    for (final x in _t) {
      x.dispose();
    }
    super.dispose();
  }

  void _save() {
    final v = [for (final x in _t) x.text.trim()];
    final e = v[0].length < 8 ? 'Soruyu yaz.' : v.skip(1).any((x) => x.isEmpty) ? 'Dört seçeneği de doldur.' : v.skip(1).toSet().length < 4 ? 'Seçenekler birbirinden farklı olmalı.' : null;
    if (e != null) return setState(() => _error = e);
    Navigator.pop(context, <String, dynamic>{'p_question': v[0], 'p_answer': v[1], 'p_wrong': v.sublist(2)});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: PageHeader(title: widget.row == null ? 'Soru ekle' : 'Soruyu düzenle'),
        body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 28), children: [
          for (final (i, label) in const ['Soru', 'Doğru cevap', 'Yanlış 1', 'Yanlış 2', 'Yanlış 3'].indexed) Padding(padding: const EdgeInsets.only(bottom: 14), child: TextField(controller: _t[i], maxLength: i == 0 ? 220 : 80, minLines: 1, maxLines: i == 0 ? 4 : 1, decoration: InputDecoration(labelText: label, counterText: ''))),
          if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 16))),
          FilledButton(onPressed: _save, child: const Text('Kaydet')),
          if (widget.row != null) ...[
            const SizedBox(height: 10),
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
              onPressed: () async {
                if (await askConfirm(context, title: 'Soru silinsin mi?', yes: 'Sil', danger: true) && context.mounted) Navigator.pop(context, <String, dynamic>{'delete': true});
              },
              child: const Text('Soruyu sil'),
            ),
          ],
        ]),
      );
}

/// Bütün topluluklar. İçeriği görmek için topluluk açılır; özel toplulukların sohbeti burada okunmaz.
class CommunitiesTab extends StatefulWidget {
  const CommunitiesTab({super.key, required this.admin});
  final bool admin;
  @override
  State<CommunitiesTab> createState() => _CommunitiesTabState();
}

class _CommunitiesTabState extends State<CommunitiesTab> {
  final _q = TextEditingController();
  List<_Row>? _list;
  bool _failed = false;
  Timer? _wait;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _wait?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = _rows(await _db.rpc('staff_communities', params: {'p_query': _q.text.trim()}));
      if (!mounted) return;
      setState(() {
        _list = r;
        _failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _close(_Row r) async {
    if (!await askConfirm(context, title: '${r['name']} kapatılsın mı?', text: 'Mesajları, etkinlikleri ve üyelikleri kalıcı olarak silinir. Kurucusuna haber verilir.', yes: 'Topluluğu kapat', danger: true)) return;
    try {
      await _db.rpc('staff_community_delete', params: {'p_id': r['id']});
      await _load();
      if (mounted) showMessage(context, '${r['name']} kapatıldı.');
    } catch (e) {
      if (mounted) showMessage(context, _why(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _list, c = Theme.of(context).colorScheme;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: TextField(
          controller: _q,
          decoration: const InputDecoration(hintText: 'Topluluk ara', prefixIcon: Icon(Icons.search_rounded)),
          onChanged: (_) {
            _wait?.cancel();
            _wait = Timer(const Duration(milliseconds: 400), _load);
          },
        ),
      ),
      Expanded(
        child: _failed
            ? EmptyNote(text: 'Topluluklar yüklenemedi.', action: 'Tekrar dene', onAction: _load)
            : list == null
                ? const Center(child: CircularProgressIndicator())
                : list.isEmpty
                    ? const EmptyNote(text: 'Topluluk yok.')
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
                          for (final r in list)
                            ListTile(
                              leading: Avatar(name: '${r['name']}', url: '${r['avatar_url'] ?? ''}', size: 46),
                              title: Text('${r['name']}'),
                              subtitle: Text('Kurucu: ${r['owner'] ?? 'yok'}\n${r['is_private'] == true ? 'Özel' : 'Açık'}, ${r['members']} üye, ${r['items']} paylaşım, ${r['messages']} mesaj'),
                              isThreeLine: true,
                              trailing: widget.admin ? IconButton(tooltip: 'Topluluğu kapat', onPressed: () => _close(r), icon: Icon(Icons.delete_outline_rounded, color: c.error)) : null,
                              onTap: () => context.push('/communities/${r['id']}'),
                            ),
                        ]),
                      ),
      ),
    ]);
  }
}

/// Spor kültürü listesi: yeni yapım ekle, var olanı düzelt ya da gizle.
class CultureTab extends StatefulWidget {
  const CultureTab({super.key});
  @override
  State<CultureTab> createState() => _CultureTabState();
}

class _CultureTabState extends State<CultureTab> {
  Map<String, _Row>? _own;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _db.from('culture_items').select().order('created_at', ascending: false);
      if (!mounted) return;
      setState(() {
        _own = {for (final x in r) '${x['key']}': x};
        _failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _edit([_Row? row]) async {
    final v = await Navigator.of(context).push<_Row>(MaterialPageRoute(builder: (_) => _CultureForm(row: row)));
    if (v == null) return;
    try {
      await _db.from('culture_items').upsert(v, onConflict: 'key');
      await _load();
      if (mounted) showMessage(context, '${v['title']} kaydedildi.');
    } catch (e) {
      if (mounted) showMessage(context, _why(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final own = _own;
    if (own == null) return _failed ? EmptyNote(text: 'Liste yüklenemedi.', action: 'Tekrar dene', onAction: _load) : const Center(child: CircularProgressIndicator());
    _Row base(CultureItem x) => {'key': x.key, 'title': x.title, 'type': x.type, 'sport': x.sport, 'summary': x.summary, 'details': x.details, 'hidden': false};
    final all = [...own.values, for (final x in cultureCatalog) if (!own.containsKey(x.key)) base(x)];
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 8), child: FilledButton.icon(onPressed: _edit, icon: const Icon(Icons.add_rounded), label: const Text('Yapım ekle'))),
        for (final r in all)
          ListTile(
            title: Text('${r['title']}'),
            subtitle: Text('${r['sport']}, ${'${r['type']}'.toLowerCase()}${r['hidden'] == true ? ', gizli' : ''}'),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => _edit(r),
          ),
      ]),
    );
  }
}

class _CultureForm extends StatefulWidget {
  const _CultureForm({this.row});
  final _Row? row;
  @override
  State<_CultureForm> createState() => _CultureFormState();
}

class _CultureFormState extends State<_CultureForm> {
  static const _types = ['Film', 'Dizi', 'Belgesel', 'Anime', 'Kitap'];
  late final _title = TextEditingController(text: '${widget.row?['title'] ?? ''}'), _summary = TextEditingController(text: '${widget.row?['summary'] ?? ''}'), _details = TextEditingController(text: '${widget.row?['details'] ?? ''}');
  late final _type = {for (final t in _types) if ('${widget.row?['type'] ?? ''}'.contains(t)) t};
  late String _sport = '${widget.row?['sport'] ?? 'Futbol'}';
  late bool _hidden = widget.row?['hidden'] == true;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _summary.dispose();
    _details.dispose();
    super.dispose();
  }

  void _save() {
    final title = _title.text.trim(), summary = _summary.text.trim();
    final e = title.isEmpty ? 'Adını yaz.' : _type.isEmpty ? 'Türünü seç.' : summary.length < 5 ? 'Kısa tanıtımını yaz.' : null;
    if (e != null) return setState(() => _error = e);
    final extra = [for (final x in '${widget.row?['type'] ?? ''}'.split(', ')) if (x.isNotEmpty && !_types.contains(x)) x];
    Navigator.pop(context, <String, dynamic>{
      'key': widget.row?['key'] ?? 'ek-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}',
      'title': title, 'type': [..._type, ...extra].join(', '), 'sport': _sport, 'summary': summary, 'details': _details.text.trim(), 'hidden': _hidden, //
    });
  }

  @override
  Widget build(BuildContext context) {
    final sports = {_sport, for (final x in cultureCatalog) x.sport, ...communitySports.where((x) => x != 'Genel' && x != 'Diğer')}.toList()..sort();
    return Scaffold(
      appBar: PageHeader(title: widget.row == null ? 'Yapım ekle' : 'Yapımı düzenle'),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 28), children: [
        TextField(controller: _title, maxLength: 80, decoration: const InputDecoration(labelText: 'Adı', counterText: '')),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [for (final t in _types) FilterChip(label: Text(t), selected: _type.contains(t), onSelected: (v) => setState(() => v ? _type.add(t) : _type.remove(t)))]),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(initialValue: _sport, isExpanded: true, decoration: const InputDecoration(labelText: 'Spor'), items: [for (final s in sports) DropdownMenuItem(value: s, child: Text(s))], onChanged: (v) => _sport = v ?? _sport),
        const SizedBox(height: 14),
        TextField(controller: _summary, maxLength: 200, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'Kısa tanıtım')),
        const SizedBox(height: 8),
        TextField(controller: _details, maxLength: 1200, minLines: 3, maxLines: 8, decoration: const InputDecoration(labelText: 'Uzun tanıtım')),
        if (widget.row != null) SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Listede gizle'), value: _hidden, onChanged: (v) => setState(() => _hidden = v)),
        if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 16))),
        const SizedBox(height: 8),
        FilledButton(onPressed: _save, child: const Text('Kaydet')),
      ]),
    );
  }
}

/// Paylaşımlarda kullanılan şarkılar: öne çıkar ya da kapat.
class SongsTab extends StatefulWidget {
  const SongsTab({super.key});
  @override
  State<SongsTab> createState() => _SongsTabState();
}

class _SongsTabState extends State<SongsTab> {
  _Row? _data;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = Map<String, dynamic>.from(await _db.rpc('staff_music') as Map);
      if (!mounted) return;
      setState(() {
        _data = r;
        _failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _run(Future<Object?> Function() f, String Function(Object? r) done) async {
    try {
      final r = await f();
      await _load();
      if (mounted) showMessage(context, done(r));
    } catch (e) {
      if (mounted) showMessage(context, _why(e));
    }
  }

  Future<void> _add() async {
    final t = await showMusicPicker(context);
    if (t == null || !mounted) return;
    if (t.audioUrl.startsWith('asset://')) return showMessage(context, 'Bu ses zaten listede.');
    await _run(() => _db.rpc('staff_song_feature', params: {'p_on': true, 'p_song': {'url': t.audioUrl, 'title': t.title, 'provider': t.provider, ...t.meta}}), (_) => '${t.title} öne çıkarıldı.');
  }

  Future<void> _block(_Row r) async {
    if (!await askConfirm(context, title: '${r['title']} kapatılsın mı?', text: 'Kimse seçemez, kullanıldığı gönderi ve hikâyelerden de kaldırılır. Paylaşımların kendisi durur.', yes: 'Kapat', danger: true)) return;
    await _run(() => _db.rpc('staff_song_block', params: {'p_url': r['url'], 'p_title': r['title'], 'p_on': true}), (n) => 'Şarkı kapatıldı, $n paylaşımdan kaldırıldı.');
  }

  @override
  Widget build(BuildContext context) {
    final d = _data, c = Theme.of(context).colorScheme;
    if (d == null) return _failed ? EmptyNote(text: 'Şarkılar yüklenemedi.', action: 'Tekrar dene', onAction: _load) : const Center(child: CircularProgressIndicator());
    final featured = _rows(d['featured']), used = _rows(d['used']), blocked = _rows(d['blocked']);
    Widget row(_Row r, List<Widget> actions, String sub) => ListTile(title: Text('${r['title']}', maxLines: 1, overflow: TextOverflow.ellipsis), subtitle: Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis), trailing: Row(mainAxisSize: MainAxisSize.min, children: actions));
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 0), child: FilledButton.icon(onPressed: _add, icon: const Icon(Icons.add_rounded), label: const Text('Şarkı öne çıkar'))),
        const SectionTitle('Öne çıkanlar'),
        if (featured.isEmpty) const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: Text('Seçtiğin şarkılar herkesin listesinde en üstte durur.')),
        for (final r in featured)
          row(r, [
            IconButton(tooltip: 'Öne çıkarmayı bırak', onPressed: () => _run(() => _db.rpc('staff_song_feature', params: {'p_on': false, 'p_song': r}), (_) => 'Listeden çıkarıldı.'), icon: const Icon(Icons.close_rounded)),
            IconButton(tooltip: 'Şarkıyı kapat', onPressed: () => _block(r), icon: Icon(Icons.block_rounded, color: c.error)),
          ], '${r['artist'] ?? ''}, ${r['license'] ?? ''}'),
        const SectionTitle('Kullanılanlar'),
        if (used.isEmpty) const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: Text('Henüz şarkılı paylaşım yok.')),
        for (final r in used) row(r, [if ('${r['url']}'.startsWith('https')) IconButton(tooltip: 'Şarkıyı kapat', onPressed: () => _block(r), icon: Icon(Icons.block_rounded, color: c.error))], '${r['artist'] ?? 'Sanatçı yok'}, ${r['uses']} paylaşım'),
        if (blocked.isNotEmpty) const SectionTitle('Kapatılanlar'),
        for (final r in blocked) row(r, [TextButton(onPressed: () => _run(() => _db.rpc('staff_song_block', params: {'p_url': r['url'], 'p_title': r['title'], 'p_on': false}), (_) => 'Şarkı yeniden seçilebilir.'), child: const Text('Aç'))], _dayMonth(r['at'])),
      ]),
    );
  }
}
