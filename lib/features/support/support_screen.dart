import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/design/bb.dart';
import '../../core/media/post_media_view.dart';
import '../auth/data/account_switcher.dart';

class SupportTicket {
  const SupportTicket({
    required this.id,
    required this.category,
    required this.subject,
    required this.body,
    required this.status,
    required this.createdAt,
    this.userId = '',
    this.reportId = '',
  });

  final String id;
  final String category;
  final String subject;
  final String body;
  final String status;
  final String userId;
  final String reportId;
  final DateTime createdAt;

  factory SupportTicket.from(Map<String, dynamic> json) => SupportTicket(
        id: json['id'].toString(),
        userId: (json['user_id'] ?? '').toString(),
        category: (json['category'] ?? 'Diğer').toString(),
        subject: (json['subject'] ?? '').toString(),
        body: (json['body'] ?? '').toString(),
        status: (json['status'] ?? 'open').toString(),
        reportId: (json['report_id'] ?? '').toString(),
        createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
            DateTime.now(),
      );
}

class SupportRepository {
  final SupabaseClient _client = Supabase.instance.client;
  String get uid => _client.auth.currentUser?.id ?? '';

  Future<List<SupportTicket>> list({bool staff = false}) async {
    var query = _client.from('support_tickets').select();
    if (!staff) {
      query = query.eq('user_id', uid);
    }
    query = query.neq('status', 'deleted');
    if (staff) {
      query = query.neq('status', 'withdrawn');
    }

    var rows = List<Map<String, dynamic>>.from(
      await query.order('last_message_at', ascending: false).limit(200),
    );

    try {
      var tombstoneQuery = _client
          .from('moderation_panel_tombstones')
          .select('entity_id')
          .eq('entity_type', 'ticket');
      if (!staff) {
        tombstoneQuery = tombstoneQuery.eq('deleted_by', uid);
      }
      final hiddenRows = await tombstoneQuery;
      final hidden = hiddenRows
          .map((row) => (row['entity_id'] ?? '').toString())
          .toSet();
      if (staff) {
        rows = rows
            .where((row) => !hidden.contains((row['id'] ?? '').toString()))
            .toList();
      } else {
        // Legacy support status constraints may reject `withdrawn`. The
        // tombstone is authoritative, so the owner still sees the correct
        // withdrawn state instead of a ticket that appears active again.
        rows = rows.map((row) {
          final copy = Map<String, dynamic>.from(row);
          if (hidden.contains((copy['id'] ?? '').toString())) {
            copy['status'] = 'withdrawn';
          }
          return copy;
        }).toList();
      }
    } catch (_) {
      // Legacy backend without tombstones: status remains the fallback source.
    }

    return rows.map(SupportTicket.from).toList();
  }

  Future<void> create(String category, String subject, String body) async {
    final row = await _client
        .from('support_tickets')
        .insert({
          'user_id': uid,
          'category': category,
          'subject': subject,
          'body': body,
          'status': 'waiting_staff',
          'last_message_at': DateTime.now().toIso8601String(),
        })
        .select('id')
        .single();
    await send(row['id'].toString(), body, first: true);
  }

  Future<List<Map<String, dynamic>>> messages(String id) async =>
      List<Map<String, dynamic>>.from(
        await _client
            .from('support_ticket_messages')
            .select('id,sender_id,body,attachment_url,created_at')
            .eq('ticket_id', id)
            .order('created_at'),
      );

  Future<void> send(
    String ticket,
    String body, {
    bool first = false,
    bool staff = false,
  }) async {
    final clean = body.trim();
    if (clean.isEmpty) {
      return;
    }

    if (!first) {
      await _client.from('support_ticket_messages').insert({
        'ticket_id': ticket,
        'sender_id': uid,
        'body': clean,
      });
    }
    await _client.from('support_tickets').update({
      'status': staff ? 'waiting_user' : 'waiting_staff',
      'last_message_at': DateTime.now().toIso8601String(),
    }).eq('id', ticket);
  }

  Future<void> updateTicket(
    String id, {
    required String subject,
    required String body,
  }) =>
      _client
          .from('support_tickets')
          .update({
            'subject': subject.trim(),
            'body': body.trim(),
            'updated_at': DateTime.now().toIso8601String(),
          })
          .eq('id', id)
          .eq('user_id', uid);

  /// Kullanıcının kendi talebini/şikâyetini geri çekmesi staff paneline de
  /// yansır. V24.5 RPC support ticket + bağlı report + tombstone işlemlerini
  /// tek transaction içinde yapar. Legacy backend için güvenli fallback kalır.
  Future<void> withdraw(String id) async {
    if (id.isEmpty) {
      return;
    }

    try {
      final result = await _client.rpc(
        'withdraw_own_support_ticket',
        params: {'p_ticket_id': id},
      );
      if (result == true || result?.toString() == 'true') {
        return;
      }
    } catch (_) {
      // Legacy fallback below.
    }

    await _client
        .from('support_tickets')
        .update({
          'status': 'withdrawn',
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', id)
        .eq('user_id', uid);

    final ticket = await _client
        .from('support_tickets')
        .select('report_id')
        .eq('id', id)
        .eq('user_id', uid)
        .maybeSingle();
    final reportId = (ticket?['report_id'] ?? '').toString();
    if (reportId.isEmpty) {
      return;
    }

    try {
      await _client
          .from('reports')
          .update({'status': 'withdrawn'})
          .eq('id', reportId)
          .eq('reporter_id', uid);
    } catch (_) {
      // Bazı legacy reports_status_check şemalarında "withdrawn" yoktur.
      // Yeni RPC bu durumda tombstone yazar; eski backend yalnız ticketı gizler.
    }
  }

  Future<void> setStatus(String id, String status) => _client
      .from('support_tickets')
      .update({
        'status': status,
        'updated_at': DateTime.now().toIso8601String(),
      })
      .eq('id', id);

  Future<void> bulkStatus(List<String> ids, String status) => _client.rpc(
        'bulk_ticket_status',
        params: {'p_ids': ids, 'p_status': status},
      );

  Future<void> bulkDelete(List<String> ids) async {
    final clean = ids.where((id) => id.isNotEmpty).toSet().toList();
    if (clean.isEmpty) {
      return;
    }

    try {
      await _client.rpc('bulk_delete_tickets', params: {'p_ids': clean});
    } catch (_) {
      // Verify below and fall back one by one.
    }

    var remaining = await _visibleTicketRows(clean);
    for (final row in remaining) {
      await deleteTicket((row['id'] ?? '').toString());
    }

    remaining = await _visibleTicketRows(clean);
    if (remaining.isNotEmpty) {
      throw StateError(
        '${remaining.length} görüşme silinemedi. '
        'Birazdan tekrar dene.',
      );
    }
  }

  Future<List<Map<String, dynamic>>> _visibleTicketRows(List<String> ids) async {
    Set<String> hidden = {};
    try {
      final tombstones = await _client
          .from('moderation_panel_tombstones')
          .select('entity_id')
          .eq('entity_type', 'ticket')
          .inFilter('entity_id', ids);
      hidden = tombstones
          .map((row) => (row['entity_id'] ?? '').toString())
          .toSet();
    } catch (_) {}

    final rows = await _client
        .from('support_tickets')
        .select('id,status')
        .inFilter('id', ids);
    return List<Map<String, dynamic>>.from(rows)
        .where((row) =>
            (row['status'] ?? '').toString() != 'deleted' &&
            (row['status'] ?? '').toString() != 'withdrawn' &&
            !hidden.contains((row['id'] ?? '').toString()))
        .toList();
  }

  Future<void> deleteTicket(String id) async {
    if (id.isEmpty) {
      return;
    }

    try {
      await _client.rpc(
        'delete_support_ticket',
        params: {'p_ticket_id': id},
      );
    } catch (_) {
      // Verify and use legacy fallbacks below.
    }

    var row = await _client
        .from('support_tickets')
        .select('id,status')
        .eq('id', id)
        .maybeSingle();
    var tombstoned = false;
    try {
      tombstoned = await _client
              .from('moderation_panel_tombstones')
              .select('entity_id')
              .eq('entity_type', 'ticket')
              .eq('entity_id', id)
              .maybeSingle() !=
          null;
    } catch (_) {}

    if (row == null ||
        (row['status'] ?? '').toString() == 'deleted' ||
        tombstoned) {
      return;
    }

    try {
      await _client.from('support_tickets').update({
        'status': 'deleted',
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', id);
    } catch (_) {}

    row = await _client
        .from('support_tickets')
        .select('id,status')
        .eq('id', id)
        .maybeSingle();
    if (row == null || (row['status'] ?? '').toString() == 'deleted') {
      return;
    }

    try {
      await _client
          .from('support_ticket_messages')
          .delete()
          .eq('ticket_id', id);
      await _client.from('support_tickets').delete().eq('id', id);
    } catch (_) {}

    row = await _client
        .from('support_tickets')
        .select('id,status')
        .eq('id', id)
        .maybeSingle();
    if (row != null && (row['status'] ?? '').toString() != 'deleted') {
      throw StateError(
        'Görüşme silinemedi.',
      );
    }
  }

  Future<Map<String, dynamic>> reportDetails(String id) async {
    if (id.isEmpty) return {};

    Map<String, dynamic> report = {};
    try {
      report = Map<String, dynamic>.from(
        await _client.from('reports').select().eq('id', id).maybeSingle() ?? {},
      );
    } catch (_) {
      try {
        report = Map<String, dynamic>.from(
          await _client
                  .from('reports')
                  .select(
                    'id,target_type,target_id,reason,status,created_at,reporter_id',
                  )
                  .eq('id', id)
                  .maybeSingle() ??
              {},
        );
      } catch (_) {
        return {};
      }
    }
    if (report.isEmpty) {
      return report;
    }

    final rawSnapshot = report['target_snapshot'];
    final snapshot = rawSnapshot is Map
        ? Map<String, dynamic>.from(rawSnapshot)
        : <String, dynamic>{};
    if (snapshot.isNotEmpty) {
      return report;
    }

    final type = (report['target_type'] ?? '').toString();
    final target = (report['target_id'] ?? '').toString();
    try {
      Map<String, dynamic>? row;
      if (type == 'post' || type == 'reel') {
        row = await _client
            .from('posts')
            .select('id,user_id,content,media_url,media_type')
            .eq('id', target)
            .maybeSingle();
      } else if (type == 'story') {
        row = await _client
            .from('stories')
            .select('id,user_id,caption,media_url,media_type')
            .eq('id', target)
            .maybeSingle();
      } else if (type == 'comment' || type == 'reply') {
        row = await _client
            .from('comments')
            .select('id,user_id,content,post_id')
            .eq('id', target)
            .maybeSingle();
      } else if (type == 'user' || type == 'profile') {
        row = await _client
            .from('profiles')
            .select('id,display_name,username,bio,avatar_url')
            .eq('id', target)
            .maybeSingle();
      }
      if (row != null) {
        report['target_snapshot'] = row;
      }
    } catch (_) {}
    return report;
  }
}

final supportRepositoryProvider = Provider((ref) => SupportRepository());
final supportTicketsProvider = FutureProvider.autoDispose<List<SupportTicket>>(
  (ref) {
    ref.watch(authScopeProvider);
    return ref.read(supportRepositoryProvider).list();
  },
);

String ticketStatus(String status) => {
      'open': 'Açık',
      'waiting_staff': 'Ekibin yanıtı bekleniyor',
      'waiting_user': 'Yanıtın bekleniyor',
      'reviewing': 'İnceleniyor',
      'resolved': 'Çözüldü',
      'dismissed': 'Reddedildi',
      'withdrawn': 'Geri çekildi',
    }[status] ??
    status;

class SupportCenterScreen extends ConsumerWidget {
  const SupportCenterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(authScopeProvider);
    if (Supabase.instance.client.auth.currentUser == null) {
      return Scaffold(
        appBar: const PageHeader(title: 'Yardım ve destek'),
        body: EmptyNote(title: 'Önce giriş yap', text: 'Destek ekibine yazmak için hesabına girmen gerekiyor. Şifreni unuttuysan giriş ekranından yenileyebilirsin.', action: 'Girişe dön', onAction: () => context.go('/auth')),
      );
    }
    Future<void> add() async {
      final sent = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const _NewTicket()));
      if (sent != true) return;
      ref.invalidate(supportTicketsProvider);
      if (context.mounted) showMessage(context, 'Mesajın ekibe ulaştı. Yanıt gelince burada göreceksin.');
    }

    return Scaffold(
      appBar: const PageHeader(title: 'Yardım ve destek'),
      body: ref.watch(supportTicketsProvider).when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, __) => EmptyNote(text: 'Mesajların yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(supportTicketsProvider)),
            data: (items) => items.isEmpty
                ? EmptyNote(title: 'Sana yardım edelim', text: 'Bir sorun mu var, önerin mi? Yaz, ekibimiz buradan yanıtlasın.', action: 'Mesaj yaz', onAction: add)
                : RefreshIndicator(
                    onRefresh: () async => ref.invalidate(supportTicketsProvider),
                    child: ListView(children: [
                      Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 10), child: FilledButton(onPressed: add, child: const Text('Yeni mesaj yaz'))),
                      for (final t in items) SettingRow(t.subject, note: '${ticketStatus(t.status)}, ${shortAgo(t.createdAt)}', onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => TicketChatScreen(ticket: t))).then((_) => ref.invalidate(supportTicketsProvider))),
                    ]),
                  ),
          ),
    );
  }
}

class _NewTicket extends ConsumerStatefulWidget {
  const _NewTicket();
  @override
  ConsumerState<_NewTicket> createState() => _NewTicketState();
}

class _NewTicketState extends ConsumerState<_NewTicket> {
  static const _kinds = ['Hata bildirimi', 'Hesap', 'Öneri', 'Gizlilik', 'Moderasyon', 'Diğer'];
  String _kind = _kinds.first;
  final _subject = TextEditingController(), _body = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _subject.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_subject.text.trim().isEmpty || _body.text.trim().length < 5) return showMessage(context, 'Konuyu ve ne olduğunu yaz.');
    setState(() => _busy = true);
    try {
      await ref.read(supportRepositoryProvider).create(_kind, _subject.text.trim(), _body.text.trim());
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, 'Gönderilemedi. Bağlantını kontrol edip tekrar dene.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const PageHeader(title: 'Destek ekibine yaz', close: true),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
          Wrap(spacing: 8, runSpacing: 8, children: [for (final k in _kinds) ChoiceChip(label: Text(k == 'Moderasyon' ? 'Karara itiraz' : k), selected: k == _kind, onSelected: (_) => setState(() => _kind = k))]),
          const SizedBox(height: 18),
          TextField(controller: _subject, maxLength: 80, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Konu', counterText: '')),
          const SizedBox(height: 14),
          TextField(controller: _body, minLines: 6, maxLines: 14, maxLength: 2000, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(hintText: 'Ne oldu, hangi ekrandaydın?', alignLabelWithHint: true)),
          const SizedBox(height: 14),
          FilledButton(onPressed: _busy ? null : _send, child: Text(_busy ? 'Gönderiliyor' : 'Gönder')),
        ]),
      );
}

class TicketChatScreen extends StatefulWidget {
  const TicketChatScreen({super.key, required this.ticket, this.staff = false});
  final SupportTicket ticket;
  final bool staff;
  @override
  State<TicketChatScreen> createState() => _TicketChatState();
}

class _TicketChatState extends State<TicketChatScreen> {
  final _repo = SupportRepository(), _text = TextEditingController();
  late String _status = widget.ticket.status;
  late var _messages = _repo.messages(widget.ticket.id);
  late final _report = _repo.reportDetails(widget.ticket.reportId);
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<bool> _run(Future<void> Function() job) async {
    setState(() => _busy = true);
    try {
      await job();
      return true;
    } catch (_) {
      if (mounted) showMessage(context, 'İşlem tamamlanamadı. Bağlantını kontrol et.');
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty || !await _run(() => _repo.send(widget.ticket.id, text, staff: widget.staff)) || !mounted) return;
    _text.clear();
    setState(() {
      _status = widget.staff ? 'waiting_user' : 'waiting_staff';
      _messages = _repo.messages(widget.ticket.id);
    });
  }

  Future<void> _menu(String v) async {
    if (v == 'resolved' || v == 'dismissed') {
      if (await _run(() => _repo.setStatus(widget.ticket.id, v)) && mounted) setState(() => _status = v);
      return;
    }
    final delete = v == 'delete';
    if (!await askConfirm(context, title: delete ? 'Görüşme silinsin mi?' : 'Talebini geri çekiyor musun?', text: delete ? 'Bütün mesajlar silinir.' : 'Ekibimiz bu konuyla ilgilenmeyi bırakır.', yes: delete ? 'Sil' : 'Geri çek', danger: delete)) return;
    if (await _run(() => delete ? _repo.deleteTicket(widget.ticket.id) : _repo.withdraw(widget.ticket.id)) && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme, t = Theme.of(context).textTheme;
    final me = Supabase.instance.client.auth.currentUser?.id;
    final locked = !widget.staff && _status == 'waiting_staff';
    return Scaffold(
      appBar: PageHeader(title: widget.ticket.subject, actions: [
        PopupMenuButton<String>(
          tooltip: 'Seçenekler',
          icon: const Icon(Icons.more_horiz_rounded),
          onSelected: _menu,
          itemBuilder: (_) => [
            if (widget.staff) ...const [PopupMenuItem(value: 'resolved', child: Text('Çözüldü olarak kapat')), PopupMenuItem(value: 'dismissed', child: Text('Reddet ve kapat'))] else const PopupMenuItem(value: 'withdraw', child: Text('Talebi geri çek')),
            const PopupMenuItem(value: 'delete', child: Text('Görüşmeyi sil')),
          ],
        ),
      ]),
      body: Column(children: [
        if (_busy) const LinearProgressIndicator(),
        Container(width: double.infinity, color: c.surfaceContainerLow, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10), child: Text('${widget.ticket.category}: ${ticketStatus(_status)}', style: t.labelLarge)),
        Expanded(
          child: FutureBuilder(
            future: _messages,
            builder: (_, s) {
              if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
              if (s.hasError) return EmptyNote(text: 'Mesajlar yüklenemedi.', action: 'Tekrar dene', onAction: () => setState(() {_messages = _repo.messages(widget.ticket.id);}));
              Widget bubble(String text, bool mine) => Align(
                    alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .8),
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
                      decoration: BoxDecoration(color: mine ? c.primary : c.surfaceContainerLow, borderRadius: BorderRadius.circular(18)),
                      child: Text(text, style: TextStyle(fontSize: 16, height: 1.35, color: mine ? c.onPrimary : c.onSurface)),
                    ),
                  );
              return ListView(reverse: true, padding: const EdgeInsets.all(16), children: [
                for (final m in s.data!.reversed) bubble('${m['body'] ?? ''}', m['sender_id'] == me),
                bubble(widget.ticket.body, !widget.staff),
                if (widget.ticket.reportId.isNotEmpty) FutureBuilder(future: _report, builder: (_, r) => _reportCard(r.data ?? const {})),
              ]);
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 10),
            child: locked
                ? Text('Mesajın ekipte. Yanıt gelince buradan devam edebilirsin.', textAlign: TextAlign.center, style: t.bodyMedium?.copyWith(color: c.onSurfaceVariant))
                : Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Expanded(child: TextField(controller: _text, minLines: 1, maxLines: 5, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(hintText: 'Mesaj yaz'))),
                    const SizedBox(width: 4),
                    IconButton.filled(tooltip: 'Gönder', onPressed: _busy ? null : _send, icon: const Icon(Icons.arrow_upward_rounded)),
                  ]),
          ),
        ),
      ]),
    );
  }

  Widget _reportCard(Map<String, dynamic> r) {
    if (r.isEmpty) return const SizedBox.shrink();
    final x = r['target_snapshot'] is Map ? r['target_snapshot'] as Map : const {};
    String v(Object? o) => '${o ?? ''}'.trim();
    final media = [v(x['media_url']), v(x['avatar_url']), v(r['evidence_url'])].firstWhere((e) => e.isNotEmpty, orElse: () => '');
    final text = [v(x['content']), v(x['caption']), v(x['bio'])].firstWhere((e) => e.isNotEmpty, orElse: () => '');
    final name = v(x['display_name']).isEmpty ? v(x['username']) : v(x['display_name']);
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(border: Border.all(color: Theme.of(context).colorScheme.outlineVariant), borderRadius: BorderRadius.circular(18)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Şikâyet: ${v(r['reason']).isEmpty ? 'neden belirtilmedi' : v(r['reason'])}', style: Theme.of(context).textTheme.titleSmall),
        if (v(r['details']).isNotEmpty) Text(v(r['details'])),
        if (name.isNotEmpty) Text('Hesap: $name'),
        if (text.isNotEmpty) ...[const SizedBox(height: 8), Text(text)],
        if (media.isNotEmpty) ...[const SizedBox(height: 10), ClipRRect(borderRadius: BorderRadius.circular(14), child: SizedBox(height: 180, width: double.infinity, child: PostMediaView(url: media, mediaType: v(x['media_type']).isEmpty ? 'auto' : v(x['media_type']))))],
      ]),
    );
  }
}
