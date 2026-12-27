import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/design/modern_widgets.dart';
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
        '${remaining.length} ticket kalıcı olarak gizlenemedi. '
        'FINAL backend SQL dosyasını uygula.',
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
        'Ticket silme kalıcı olmadı. FINAL backend SQL dosyasını uygula.',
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
      'waiting_user': 'Yanıtınız bekleniyor',
      'reviewing': 'İnceleniyor',
      'resolved': 'Çözüldü',
      'dismissed': 'Reddedildi',
      'withdrawn': 'Geri çekildi',
    }[status] ??
    status;

class SupportCenterScreen extends ConsumerWidget {
  const SupportCenterScreen({super.key});

  static const cats = [
    'Hesap',
    'Hata bildirimi',
    'Öneri',
    'Gizlilik',
    'Moderasyon',
    'Diğer',
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tickets = ref.watch(supportTicketsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Destek & Taleplerim')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _new(context, ref),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Yeni talep'),
      ),
      body: tickets.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('$error')),
        data: (items) {
          if (items.isEmpty) {
            return const Center(child: Text('Henüz destek talebin yok.'));
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(supportTicketsProvider),
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, index) {
                final ticket = items[index];
                return ModernCard(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => TicketChatScreen(ticket: ticket),
                    ),
                  ).then((_) => ref.invalidate(supportTicketsProvider)),
                  child: Row(
                    children: [
                      CircleAvatar(
                        child: Icon(
                          ticket.reportId.isEmpty
                              ? Icons.support_agent_rounded
                              : Icons.flag_rounded,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ticket.subject,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w900),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${ticket.category} • ${ticketStatus(ticket.status)}',
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              ticket.body,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded),
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Future<void> _new(BuildContext context, WidgetRef ref) async {
    final subject = TextEditingController();
    final body = TextEditingController();
    String category = cats.first;
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialog) => StatefulBuilder(
          builder: (dialog, setDialogState) => AlertDialog(
            title: const Text('Yeni destek talebi'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: category,
                    items: [
                      for (final item in cats)
                        DropdownMenuItem(value: item, child: Text(item)),
                    ],
                    onChanged: (value) =>
                        setDialogState(() => category = value ?? category),
                    decoration: const InputDecoration(labelText: 'Kategori'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: subject,
                    decoration: const InputDecoration(labelText: 'Konu'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: body,
                    minLines: 4,
                    maxLines: 7,
                    decoration: const InputDecoration(
                      labelText: 'Detay',
                      hintText: 'Sorunu veya talebini ayrıntılı anlat…',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('Vazgeç'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('Gönder'),
              ),
            ],
          ),
        ),
      );
      if (ok != true ||
          subject.text.trim().isEmpty ||
          body.text.trim().isEmpty) {
        return;
      }
      await ref
          .read(supportRepositoryProvider)
          .create(category, subject.text, body.text);
      ref.invalidate(supportTicketsProvider);
    } finally {
      subject.dispose();
      body.dispose();
    }
  }
}

class TicketChatScreen extends StatefulWidget {
  const TicketChatScreen({
    super.key,
    required this.ticket,
    this.staff = false,
  });

  final SupportTicket ticket;
  final bool staff;

  @override
  State<TicketChatScreen> createState() => _TicketChatState();
}

class _TicketChatState extends State<TicketChatScreen> {
  final repo = SupportRepository();
  final ctrl = TextEditingController();
  late Future<List<Map<String, dynamic>>> future;
  late Future<Map<String, dynamic>> reportFuture;

  @override
  void initState() {
    super.initState();
    future = repo.messages(widget.ticket.id);
    reportFuture = repo.reportDetails(widget.ticket.reportId);
  }

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  void reload() {
    if (!mounted) {
      return;
    }
    setState(() => future = repo.messages(widget.ticket.id));
  }

  Widget _contextCard(BuildContext context, Map<String, dynamic> report) {
    final rawSnapshot = report['target_snapshot'];
    final snapshot = rawSnapshot is Map
        ? Map<String, dynamic>.from(rawSnapshot)
        : <String, dynamic>{};
    final media = (snapshot['media_url'] ??
            snapshot['avatar_url'] ??
            report['evidence_url'] ??
            '')
        .toString();
    final targetText =
        (snapshot['content'] ?? snapshot['caption'] ?? snapshot['bio'] ?? '')
            .toString();
    final targetName =
        (snapshot['display_name'] ?? snapshot['username'] ?? '').toString();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.receipt_long_rounded),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.ticket.reportId.isEmpty
                        ? 'Talep ayrıntıları'
                        : 'Şikâyet dosyası',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text('Kategori: ${widget.ticket.category}'),
            Text('Açıklama: ${widget.ticket.body}'),
            if (report.isNotEmpty) ...[
              const Divider(height: 24),
              Text(
                'Şikâyet: ${report['reason'] ?? 'Belirtilmedi'}',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              if ((report['details'] ?? '').toString().isNotEmpty)
                Text('Ek bilgi: ${report['details']}'),
              Text(
                'Hedef: ${report['target_type'] ?? 'içerik'} • '
                '${report['target_id'] ?? ''}',
              ),
              if (targetName.isNotEmpty) Text('Hesap: $targetName'),
              if (targetText.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(targetText),
                ),
              ],
              if (media.isNotEmpty) ...[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    height: 180,
                    width: double.infinity,
                    child: PostMediaView(
                      url: media,
                      mediaType: (snapshot['media_type'] ?? 'auto').toString(),
                    ),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Future<bool> _confirmDelete(
    BuildContext context, {
    required String title,
    required String body,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Sil'),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final me = Supabase.instance.client.auth.currentUser?.id;
    final locked = !widget.staff && widget.ticket.status == 'waiting_staff';

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.ticket.subject),
            Text(
              ticketStatus(widget.ticket.status),
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
        ),
        actions: [
          if (!widget.staff)
            PopupMenuButton<String>(
              tooltip: 'Talep işlemleri',
              onSelected: (value) async {
                if (value == 'withdraw') {
                  await repo.withdraw(widget.ticket.id);
                  if (!context.mounted) {
                    return;
                  }
                  Navigator.pop(context, true);
                  return;
                }
                if (value != 'delete') {
                  return;
                }

                final ok = await _confirmDelete(
                  context,
                  title: 'Talep silinsin mi?',
                  body: 'Bu talep ve mesajları silinecek.',
                );
                if (!context.mounted || !ok) {
                  return;
                }
                await repo.deleteTicket(widget.ticket.id);
                if (context.mounted) {
                  Navigator.pop(context, true);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'withdraw',
                  child: Text('Talebi geri çek'),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Text('Talebi sil'),
                ),
              ],
            ),
          if (widget.staff)
            PopupMenuButton<String>(
              tooltip: 'Ticket işlemleri',
              onSelected: (value) async {
                if (value == 'resolved' || value == 'dismissed') {
                  await repo.setStatus(widget.ticket.id, value);
                  if (mounted) setState(() {});
                  return;
                }
                if (value != 'delete') {
                  return;
                }

                final ok = await _confirmDelete(
                  context,
                  title: 'Ticket silinsin mi?',
                  body: 'Ticket ve tüm mesajları kalıcı olarak silinecek.',
                );
                if (!context.mounted || !ok) {
                  return;
                }
                await repo.deleteTicket(widget.ticket.id);
                if (context.mounted) {
                  Navigator.pop(context, true);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'resolved',
                  child: Text('Çözüldü olarak kapat'),
                ),
                PopupMenuItem(
                  value: 'dismissed',
                  child: Text('Reddet / kapat'),
                ),
                PopupMenuDivider(),
                PopupMenuItem(
                  value: 'delete',
                  child: Text('Ticketı sil'),
                ),
              ],
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: future,
              builder: (context, snapshot) {
                final list = snapshot.data ?? [];
                return ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: list.length + 1,
                  itemBuilder: (_, index) {
                    if (index == 0) {
                      return FutureBuilder<Map<String, dynamic>>(
                        future: reportFuture,
                        builder: (_, report) => Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: _contextCard(context, report.data ?? {}),
                        ),
                      );
                    }
                    final message = list[index - 1];
                    final mine = message['sender_id'].toString() == me;
                    return Align(
                      alignment: mine
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 520),
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: mine
                              ? Theme.of(context).colorScheme.primaryContainer
                              : Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              mine
                                  ? (widget.staff ? 'Yetkili • Sen' : 'Sen')
                                  : (widget.staff
                                      ? 'Kullanıcı'
                                      : 'Destek Ekibi'),
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 3),
                            Text((message['body'] ?? '').toString()),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          if (locked)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'Mesajın ekibe ulaştı. Yanıt gelince tekrar yazabilirsin.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            )
          else
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: ctrl,
                        decoration:
                            const InputDecoration(hintText: 'Mesaj yaz…'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: () async {
                        final text = ctrl.text;
                        ctrl.clear();
                        await repo.send(
                          widget.ticket.id,
                          text,
                          staff: widget.staff,
                        );
                        reload();
                      },
                      icon: const Icon(Icons.send_rounded),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
