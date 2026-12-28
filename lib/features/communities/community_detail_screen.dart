import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/design/bb.dart';
import '../../core/media/xfile_upload.dart';
import '../../core/social/people_picker.dart';
import '../../core/social/rich_body.dart';
import '../moderation/report_dialog.dart';
import '../moderation/sanction_guard.dart';
import 'communities_screen.dart';
import 'community_feed.dart';

typedef _Row = Map<String, dynamic>;
const _roles = {'owner': 'Kurucu', 'admin': 'Yönetici', 'moderator': 'Moderatör', 'member': 'Üye'};

class CommunityDetailScreen extends ConsumerStatefulWidget {
  const CommunityDetailScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<CommunityDetailScreen> createState() => _CommunityState();
}

class _CommunityState extends ConsumerState<CommunityDetailScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  static const _limit = 200;
  final _c = Supabase.instance.client, _text = TextEditingController();
  final _people = <String, _Row>{};
  _Row _info = const {};
  List<_Row> _members = const [], _messages = const [];
  RealtimeChannel? _live;
  Timer? _soon;
  _Row? _reply;
  bool _loading = true, _failed = false, _sending = false;

  String get _uid => _c.auth.currentUser?.id ?? '';
  _Row? get _me => _members.where((m) => m['user_id'] == _uid).firstOrNull;
  bool get _joined => _me?['status'] == 'active' || _info['created_by'] == _uid;
  bool get _manager => _info['created_by'] == _uid || (_me?['status'] == 'active' && const {'owner', 'admin', 'moderator'}.contains(_me?['role']));
  String get _name => '${_info['name'] ?? 'Topluluk'}';

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _soon?.cancel();
    _live?.unsubscribe();
    _text.dispose();
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final (info, members) = await (
        _c.from('communities').select('id,name,slug,description,sport,created_by,is_private,is_hidden,avatar_url,cover_url').eq('id', widget.id).single(),
        _c.from('community_members').select('user_id,role,status,created_at').eq('community_id', widget.id).order('created_at'),
      ).wait;
      await _know([for (final m in members) '${m['user_id']}']);
      if (!mounted) return;
      setState(() {
        _info = info;
        _members = members;
        _loading = _failed = false;
      });
      if (_joined) await _listen();
    } catch (_) {
      if (mounted) setState(() => (_loading = false, _failed = _info.isEmpty));
    }
  }

  Future<void> _know(Iterable<String> ids) async {
    final need = {for (final i in ids) if (!_people.containsKey(i)) i}.toList();
    if (need.isEmpty) return;
    for (final p in await _c.from('profiles').select('id,display_name,username,avatar_url').inFilter('id', need)) {
      _people['${p['id']}'] = p;
    }
  }

  Future<void> _listen() async {
    _live ??= _c
        .channel('community_${widget.id}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'community_messages',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'community_id', value: widget.id),
          callback: (_) {
            _soon?.cancel();
            _soon = Timer(const Duration(milliseconds: 150), _fetch);
          },
        )
        .subscribe((status, _) => status == RealtimeSubscribeStatus.subscribed ? _fetch() : null);
    await _fetch();
  }

  Future<void> _fetch() async {
    try {
      final rows = await _c.from('community_messages').select('id,user_id,body,created_at,edited_at').eq('community_id', widget.id).order('created_at', ascending: false).limit(_limit);
      await _know([for (final r in rows) '${r['user_id']}']);
      if (mounted) setState(() => _messages = rows);
    } catch (_) {
      if (mounted && _messages.isEmpty) showMessage(context, 'Mesajlar yüklenemedi.', action: 'Tekrar dene', onAction: _fetch);
    }
  }

  Future<bool> _run(Future<void> Function() job, {String done = '', bool reload = false}) async {
    try {
      await job();
      if (reload) await _load();
      if (mounted && done.isNotEmpty) showMessage(context, done);
      return true;
    } catch (_) {
      if (mounted) showMessage(context, 'İşlem tamamlanamadı. Bağlantını kontrol et.');
      return false;
    }
  }

  String _who(Object? id) {
    final p = _people['$id'];
    final n = '${p?['display_name'] ?? ''}'.trim();
    return n.isNotEmpty ? n : '${p?['username'] ?? 'Üye'}';
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty || _sending) return;
    final quote = _reply == null ? '' : '↪ ${_who(_reply!['user_id'])}: ${_short(_body('${_reply!['body']}').$2)}\n';
    setState(() => _sending = true);
    try {
      await SanctionGuard(_c).ensureCanWrite();
      await _c.from('community_messages').insert({'community_id': widget.id, 'user_id': _uid, 'body': '$quote$text'});
      _text.clear();
      _reply = null;
      await _fetch();
    } catch (e) {
      if (mounted) showMessage(context, e is SanctionWriteException ? e.message : 'Mesaj gönderilemedi. Tekrar dene.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  static String _short(String s) => s.length > 70 ? '${s.substring(0, 70)}…' : s;

  /// Alıntı satırını mesajdan ayırır.
  static (String, String) _body(String raw) {
    final cut = raw.indexOf('\n');
    return raw.startsWith('↪ ') && cut > 0 ? (raw.substring(2, cut), raw.substring(cut + 1)) : ('', raw);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(appBar: PageHeader(title: 'Topluluk'), body: Center(child: CircularProgressIndicator()));
    if (_failed) return Scaffold(appBar: const PageHeader(title: 'Topluluk'), body: EmptyNote(text: 'Topluluk açılamadı. Silinmiş ya da gizli olabilir.', action: 'Tekrar dene', onAction: _load));
    final c = Theme.of(context).colorScheme;
    final waiting = _members.where((m) => m['status'] == 'pending').length;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: IconButton(tooltip: 'Geri', onPressed: () => Navigator.maybePop(context), icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 22)),
        titleSpacing: 0,
        title: InkWell(
          onTap: _about,
          child: Row(children: [
            Avatar(name: _name, url: '${_info['avatar_url'] ?? ''}', size: 38),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_name, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(22, color: c.onSurface, height: 1.05)),
                Text(['${_info['sport'] ?? 'Genel'}', if (_members.any((m) => m['status'] == 'active')) '${_members.where((m) => m['status'] == 'active').length} üye'].join(', '), maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
          ]),
        ),
        actions: [
          Badge(isLabelVisible: _manager && waiting > 0, label: Text('$waiting'), offset: const Offset(-6, 6), child: IconButton(tooltip: 'Topluluk bilgisi', onPressed: _about, icon: const Icon(Icons.more_horiz_rounded))),
          const SizedBox(width: 4),
        ],
      ),
      body: !_joined
          ? _gate()
          : Column(children: [
              TabBar(controller: _tabs, tabAlignment: TabAlignment.fill, tabs: const [Tab(text: 'Akış'), Tab(text: 'Sohbet'), Tab(text: 'Etkinlik')]),
              Expanded(
                child: TabBarView(controller: _tabs, children: [
                  CommunityFeed(id: widget.id, joined: true, manager: _manager, header: _cover()),
                  _chat(),
                  CommunityFeed(id: widget.id, joined: true, manager: _manager, kind: 'event'),
                ]),
              ),
            ]),
    );
  }

  Widget _chat() => Column(children: [
              Expanded(
                child: _messages.isEmpty
                    ? const EmptyNote(title: 'İlk sözü sen söyle', text: 'Bu topluluktaki herkes yazdıklarını görür.')
                    : ListView.builder(reverse: true, padding: const EdgeInsets.fromLTRB(12, 12, 12, 8), itemCount: _messages.length, itemBuilder: (_, i) => _bubble(i)),
              ),
              _composer(),
            ]);

  /// Kapak, tanıtım ve davet; akışın en üstünde.
  Widget _cover() {
    final about = '${_info['description'] ?? ''}'.trim(), cover = '${_info['cover_url'] ?? ''}', t = Theme.of(context).textTheme;
    final active = [for (final m in _members) if (m['status'] == 'active') m];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      CommunityCover(name: _name, sport: '${_info['sport'] ?? ''}', url: cover, height: 150),
      if (about.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 0), child: RichBody(about, collapsedLines: 3, style: t.bodyLarge)),
      if (active.isNotEmpty) InkWell(
        onTap: _about,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
          child: Row(children: [
            FaceStack([for (final m in active.take(5)) (name: _who(m['user_id']), url: '${_people['${m['user_id']}']?['avatar_url'] ?? ''}')]),
            const SizedBox(width: 10),
            Expanded(child: Text('${active.length} üye', style: t.titleSmall)),
            if (_joined) TextButton.icon(onPressed: _about, icon: const Icon(Icons.person_add_alt_rounded, size: 20), label: const Text('Davet et')),
          ]),
        ),
      ),
      const Divider(),
    ]);
  }

  /// Üye olmayanların gördüğü: açık toplulukta akış okunur, özelde yalnızca tanıtım.
  Widget _gate() {
    final private = _info['is_private'] == true, waiting = _me?['status'] == 'pending';
    final head = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _cover(),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (waiting || private) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(waiting ? 'Katılma isteğin yöneticinin onayını bekliyor.' : 'Bu topluluk özel. Paylaşımları görmek için yöneticinin onayı gerekir.', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge)),
          FilledButton(
            onPressed: () => _run(() => waiting ? ref.read(communityRepositoryProvider).leave(widget.id) : ref.read(communityRepositoryProvider).join(_info), reload: true),
            child: Text(waiting ? 'İsteğimi geri çek' : private ? 'Katılmak iste' : 'Katıl'),
          ),
        ]),
      ),
    ]);
    return private ? ListView(children: [head]) : CommunityFeed(id: widget.id, joined: false, manager: false, header: head);
  }

  Widget _bubble(int i) {
    final c = Theme.of(context).colorScheme;
    final m = _messages[i], older = i + 1 < _messages.length ? _messages[i + 1] : null;
    final mine = m['user_id'] == _uid, at = DateTime.tryParse('${m['created_at']}')?.toLocal(), before = DateTime.tryParse('${older?['created_at']}')?.toLocal();
    final newDay = at != null && (before == null || at.day != before.day || at.month != before.month);
    final first = newDay || older?['user_id'] != m['user_id'];
    final (quote, text) = _body('${m['body']}');
    final ink = mine ? c.onPrimary : c.onSurface;
    return Column(children: [
      if (newDay) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text('${at.day}.${at.month.toString().padLeft(2, '0')}.${at.year}', style: Theme.of(context).textTheme.bodySmall)),
      Padding(
        padding: EdgeInsets.only(top: first ? 8 : 3),
        child: Row(mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (!mine) SizedBox(width: 42, child: first ? Align(alignment: Alignment.topLeft, child: Avatar(name: _who(m['user_id']), url: '${_people['${m['user_id']}']?['avatar_url'] ?? ''}', size: 34, onTap: () => context.push('/user/${m['user_id']}'))) : null),
          Flexible(
            child: GestureDetector(
              onLongPress: () => _menu(m, mine, text),
              child: Container(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .76),
                padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
                decoration: BoxDecoration(color: mine ? c.primary : c.surfaceContainerLow, borderRadius: BorderRadius.circular(18)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (!mine && first) Text(_who(m['user_id']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.primary)),
                  if (quote.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      padding: const EdgeInsets.only(left: 9),
                      decoration: BoxDecoration(border: Border(left: BorderSide(color: ink.withValues(alpha: .5), width: 3))),
                      child: Text(quote, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: ink.withValues(alpha: .8))),
                    ),
                  RichBody(text, style: TextStyle(fontFamily: 'Barlow', fontSize: 16, height: 1.35, color: ink), linkColor: ink),
                  if (at != null) Text('${at.hour.toString().padLeft(2, '0')}.${at.minute.toString().padLeft(2, '0')}${m['edited_at'] == null ? '' : ', düzenlendi'}', style: TextStyle(fontSize: 12.5, color: ink.withValues(alpha: .75))),
                ]),
              ),
            ),
          ),
        ]),
      ),
    ]);
  }

  Widget _composer() => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 6, 8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (_reply != null)
              Row(children: [
                const SizedBox(width: 6),
                Expanded(child: Text('${_who(_reply!['user_id'])}: ${_body('${_reply!['body']}').$2}', maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyMedium)),
                IconButton(tooltip: 'Yanıtlamaktan vazgeç', onPressed: () => setState(() => _reply = null), icon: const Icon(Icons.close_rounded)),
              ]),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(child: TextField(controller: _text, minLines: 1, maxLines: 5, maxLength: 1800, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(hintText: 'Topluluğa yaz', counterText: ''))),
              const SizedBox(width: 4),
              IconButton.filled(tooltip: 'Gönder', onPressed: _sending ? null : _send, icon: const Icon(Icons.arrow_upward_rounded)),
            ]),
          ]),
        ),
      );

  Future<void> _menu(_Row m, bool mine, String text) async {
    HapticFeedback.selectionClick();
    final danger = Theme.of(context).colorScheme.error;
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final a in [('reply', Icons.reply_rounded, 'Yanıtla'), ('copy', Icons.copy_rounded, 'Kopyala'), if (mine) ('edit', Icons.edit_outlined, 'Düzenle'), if (!mine) ('report', Icons.flag_outlined, 'Şikâyet et')]) ListTile(leading: Icon(a.$2), title: Text(a.$3), onTap: () => Navigator.pop(sheet, a.$1)),
          if (mine || _manager) ListTile(leading: Icon(Icons.delete_outline_rounded, color: danger), title: Text('Sil', style: TextStyle(color: danger)), onTap: () => Navigator.pop(sheet, 'delete')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (!mounted) return;
    switch (v) {
      case 'reply':
        setState(() => _reply = m);
      case 'copy':
        await Clipboard.setData(ClipboardData(text: text));
      case 'report':
        await reportContent(context, target: 'Mesaj', type: 'community_message', id: '${m['id']}', snapshot: {'content': text, 'user_id': m['user_id']});
      case 'edit':
        final raw = '${m['body']}', head = raw.substring(0, raw.length - text.length);
        final next = await askText(context, title: 'Mesajı düzenle', yes: 'Kaydet', max: 1800, initial: text);
        if (next != null && next != text) await _run(() => _c.from('community_messages').update({'body': '$head$next'}).eq('id', m['id']));
        await _fetch();
      case 'delete':
        await _run(() => _c.from('community_messages').delete().eq('id', m['id']));
        await _fetch();
    }
  }

  Future<void> _about() async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => _AboutScreen(s: this)));
    if (mounted) await _load();
  }
}

/// Topluluk bilgisi, üyeler, istekler ve yönetim.
class _AboutScreen extends StatefulWidget {
  const _AboutScreen({required this.s});
  final _CommunityState s;
  @override
  State<_AboutScreen> createState() => _AboutState();
}

class _AboutState extends State<_AboutScreen> {
  _CommunityState get s => widget.s;
  CommunityRepository get _repo => s.ref.read(communityRepositoryProvider);

  Future<bool> _do(Future<void> Function() job, [String done = '']) async {
    try {
      await job();
      await s._load();
      if (!mounted) return true;
      setState(() {});
      if (done.isNotEmpty) showMessage(context, done);
      return true;
    } catch (_) {
      if (mounted) showMessage(context, 'İşlem tamamlanamadı. Bağlantını kontrol et.');
      return false;
    }
  }

  Future<void> _invite() async {
    final p = await showPeoplePicker(context, s.ref, title: 'Topluluğa davet et', hint: 'Ad ya da kullanıcı adı');
    if (p == null || !mounted) return;
    if (s._members.any((m) => m['user_id'] == p['id'] && m['status'] == 'active')) return showMessage(context, 'Bu kişi zaten üye.');
    await _do(() => s._c.from('community_invites').upsert({'community_id': s.widget.id, 'inviter_id': s._uid, 'invitee_id': p['id'], 'status': 'pending'}, onConflict: 'community_id,invitee_id'), 'Davet gönderildi.');
  }

  Future<void> _edit() async {
    final next = await Navigator.push<_Row>(context, MaterialPageRoute(builder: (_) => _EditCommunity(info: s._info)));
    if (next != null) await _do(() => s._c.from('communities').update(next).eq('id', s.widget.id), 'Topluluk güncellendi.');
  }

  Future<void> _member(_Row m) async {
    final name = s._who(m['user_id']);
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.person_outline_rounded), title: const Text('Profili gör'), onTap: () => Navigator.pop(sheet, 'profile')),
          if (s._manager && m['role'] != 'owner' && m['user_id'] != s._uid) ...[
            ListTile(leading: const Icon(Icons.shield_outlined), title: Text(m['role'] == 'member' ? 'Moderatör yap' : 'Moderatörlüğü al'), onTap: () => Navigator.pop(sheet, m['role'] == 'member' ? 'moderator' : 'member')),
            ListTile(leading: Icon(Icons.person_remove_outlined, color: Theme.of(sheet).colorScheme.error), title: Text('Topluluktan çıkar', style: TextStyle(color: Theme.of(sheet).colorScheme.error)), onTap: () => Navigator.pop(sheet, 'kick')),
          ],
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (v == null || !mounted) return;
    final q = s._c.from('community_members');
    if (v == 'profile') {
      context.push('/user/${m['user_id']}');
    } else if (v != 'kick') {
      await _do(() => q.update({'role': v}).eq('community_id', s.widget.id).eq('user_id', m['user_id']));
    } else if (await askConfirm(context, title: '$name çıkarılsın mı?', yes: 'Çıkar', danger: true)) {
      await _do(() => q.delete().eq('community_id', s.widget.id).eq('user_id', m['user_id']));
    }
  }

  Future<void> _leave(bool owner) async {
    if (!await askConfirm(context, title: owner ? '${s._name} silinsin mi?' : 'Topluluktan ayrılıyor musun?', text: owner ? 'Bütün mesajlar ve üyelikler kalıcı olarak silinir.' : '', yes: owner ? 'Topluluğu sil' : 'Ayrıl', danger: true)) return;
    try {
      await (owner ? _repo.delete(s.widget.id) : _repo.leave(s.widget.id));
      s.ref.invalidate(communitiesProvider);
      if (mounted) Navigator.of(context)..pop()..pop();
    } catch (_) {
      if (mounted) showMessage(context, 'İşlem tamamlanamadı. Bağlantını kontrol et.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final owner = s._info['created_by'] == s._uid, about = '${s._info['description'] ?? ''}'.trim();
    final waiting = [for (final m in s._members) if (m['status'] == 'pending') m];
    final active = [for (final m in s._members) if (m['status'] == 'active') m]..sort((a, b) => _roles.keys.toList().indexOf('${a['role']}').compareTo(_roles.keys.toList().indexOf('${b['role']}')));
    Widget person(_Row m, {String note = '', Widget? trailing, VoidCallback? onTap}) => ListTile(
          leading: Avatar(name: s._who(m['user_id']), url: '${s._people['${m['user_id']}']?['avatar_url'] ?? ''}', size: 46),
          title: Text(s._who(m['user_id']), maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: note.isEmpty ? null : Text(note),
          trailing: trailing,
          onTap: onTap,
        );
    return Scaffold(
      appBar: PageHeader(title: 'Topluluk bilgisi', actions: [if (s._manager) TextButton(onPressed: _edit, child: const Text('Düzenle'))]),
      body: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Column(children: [
            Avatar(name: s._name, url: '${s._info['avatar_url'] ?? ''}', size: 96),
            const SizedBox(height: 12),
            Text(s._name, textAlign: TextAlign.center, style: display(32)),
            Text('${s._info['is_private'] == true ? 'Özel' : 'Herkese açık'}, ${s._info['sport'] ?? 'Genel'}', style: Theme.of(context).textTheme.bodyMedium),
            if (about.isNotEmpty) ...[const SizedBox(height: 10), Text(about, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge)],
          ]),
        ),
        const Divider(),
        if (s._joined) SettingRow('Arkadaşını davet et', icon: Icons.person_add_alt_rounded, onTap: _invite),
        SettingRow('Bağlantıyı paylaş', icon: Icons.ios_share_rounded, onTap: () => Share.share(communityLink(s.widget.id, s._name))),
        if (s._manager && waiting.isNotEmpty) ...[
          const SectionTitle('Katılmak isteyenler'),
          for (final m in waiting)
            person(
              m,
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(tooltip: 'Geri çevir', onPressed: () => _do(() => s._c.rpc('resolve_community_request', params: {'p_community': s.widget.id, 'p_user': m['user_id'], 'p_accept': false})), icon: const Icon(Icons.close_rounded)),
                FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 16)), onPressed: () => _do(() => s._c.rpc('resolve_community_request', params: {'p_community': s.widget.id, 'p_user': m['user_id'], 'p_accept': true})), child: const Text('Al')),
              ]),
              onTap: () => context.push('/user/${m['user_id']}'),
            ),
        ],
        if (active.isNotEmpty) SectionTitle('${active.length} üye'),
        for (final m in active) person(m, note: m['role'] == 'member' ? '' : _roles[m['role']] ?? '', trailing: m['user_id'] == s._uid ? null : const Icon(Icons.more_horiz_rounded), onTap: () => _member(m)),
        const SizedBox(height: 18),
        SettingRow('Topluluğu şikâyet et', onTap: () => reportContent(context, target: 'Topluluk', type: 'community', id: s.widget.id, snapshot: {'display_name': s._name, 'content': about})),
        if (s._joined) SettingRow(owner ? 'Topluluğu sil' : 'Topluluktan ayrıl', danger: true, onTap: () => _leave(owner)),
      ]),
    );
  }
}

class _EditCommunity extends StatefulWidget {
  const _EditCommunity({required this.info});
  final _Row info;
  @override
  State<_EditCommunity> createState() => _EditState();
}

class _EditState extends State<_EditCommunity> {
  late final _name = TextEditingController(text: '${widget.info['name'] ?? ''}'), _about = TextEditingController(text: '${widget.info['description'] ?? ''}');
  late bool _private = widget.info['is_private'] == true;
  late String _avatar = '${widget.info['avatar_url'] ?? ''}', _coverUrl = '${widget.info['cover_url'] ?? ''}';
  bool _uploading = false;

  Future<void> _pick(bool cover) async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 88, maxWidth: cover ? 1600 : 640, maxHeight: cover ? 1200 : 640);
    if (f == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final ext = f.name.split('.').last.toLowerCase();
      final url = await uploadXFileToStorage(file: f, bucket: 'post-media', folder: Supabase.instance.client.auth.currentUser!.id, extension: const {'png', 'webp'}.contains(ext) ? ext : 'jpg', maxBytes: 12 * 1024 * 1024);
      if (mounted) setState(() => cover ? _coverUrl = url : _avatar = url);
    } catch (_) {
      if (mounted) showMessage(context, 'Fotoğraf yüklenemedi. Tekrar dene.');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _about.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: PageHeader(title: 'Topluluğu düzenle', close: true, actions: [
          TextButton(
            onPressed: _uploading ? null : () => _name.text.trim().length < 3 ? showMessage(context, 'Topluluk adı en az 3 harf olmalı.') : Navigator.pop(context, {'name': _name.text.trim(), 'description': _about.text.trim(), 'is_private': _private, 'avatar_url': _avatar, 'cover_url': _coverUrl}),
            child: const Text('Kaydet'),
          ),
        ]),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
          if (_uploading) const Padding(padding: EdgeInsets.only(bottom: 8), child: LinearProgressIndicator()),
          Stack(clipBehavior: Clip.none, children: [
            ClipRRect(borderRadius: BorderRadius.circular(18), child: CommunityCover(name: _name.text, sport: '${widget.info['sport'] ?? ''}', url: _coverUrl, height: 140)),
            Positioned(left: 14, bottom: -26, child: Container(padding: const EdgeInsets.all(4), decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, shape: BoxShape.circle), child: Avatar(name: _name.text, url: _avatar, size: 72))),
          ]),
          const SizedBox(height: 34),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: _uploading ? null : () => _pick(true), child: const Text('Kapağı seç', maxLines: 1))),
            const SizedBox(width: 10),
            Expanded(child: OutlinedButton(onPressed: _uploading ? null : () => _pick(false), child: const Text('Logoyu seç', maxLines: 1))),
          ]),
          const SizedBox(height: 18),
          TextField(controller: _name, maxLength: 60, decoration: const InputDecoration(labelText: 'Adı', counterText: '')),
          const SizedBox(height: 14),
          TextField(controller: _about, minLines: 3, maxLines: 6, maxLength: 400, decoration: const InputDecoration(hintText: 'Kimler için, ne konuşulur?')),
          const SizedBox(height: 10),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Özel topluluk'), subtitle: const Text('Katılmak isteyenleri sen onaylarsın.'), value: _private, onChanged: (v) => setState(() => _private = v)),
        ]),
      );
}
