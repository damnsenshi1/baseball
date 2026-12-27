import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/design/bb.dart';
import '../../providers/user_provider.dart';
import '../gamification/gamification_providers.dart';
import '../moderation/sanction_guard.dart';

/// Bir maç için açılan canlı sohbet. Mesajlar kaydedilmez, oradakiler görür.
class MatchRoomScreen extends ConsumerWidget {
  const MatchRoomScreen({super.key, required this.roomId, this.title = ''});
  final String roomId, title;
  @override
  Widget build(BuildContext context, WidgetRef ref) => LiveRoom(channel: 'match_room_$roomId', title: title.isEmpty ? 'Maç sohbeti' : title, predictions: true);
}

typedef _Msg = ({String id, String name, String avatar, String body, String kind});

class LiveRoom extends ConsumerStatefulWidget {
  const LiveRoom({super.key, required this.channel, required this.title, this.predictions = false, this.code = '', this.stream = '', this.host = false});
  final String channel, title, code, stream;
  final bool predictions, host;
  @override
  ConsumerState<LiveRoom> createState() => _LiveRoomState();
}

class _LiveRoomState extends ConsumerState<LiveRoom> {
  static const _reactions = ['🔥', '👏', '⚽', '🏀', '🏆', '😱', '💔'];
  final _text = TextEditingController();
  final _messages = <_Msg>[];
  RealtimeChannel? _channel;
  bool _on = false, _failed = false;
  int _people = 1;
  late String _stream = widget.stream, _title = widget.title;
  String get _uid => Supabase.instance.client.auth.currentUser?.id ?? '';

  @override
  void initState() {
    super.initState();
    _connect();
    if (widget.predictions) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(gamificationProvider.notifier)
          ..track('match_rooms')
          ..track('daily_match_center');
      });
    }
  }

  @override
  void dispose() {
    _channel?.unsubscribe();
    _text.dispose();
    super.dispose();
  }

  void _connect() {
    _channel?.unsubscribe();
    final ch = Supabase.instance.client.channel(widget.channel, opts: const RealtimeChannelConfig(self: true));
    _channel = ch;
    ch.onBroadcast(
      event: 'message',
      callback: (p) {
        final body = '${p['body'] ?? ''}'.trim();
        if (!mounted || body.isEmpty) return;
        setState(() {
          _messages.insert(0, (id: '${p['user_id'] ?? ''}', name: '${p['author'] ?? 'Sporsever'}', avatar: '${p['avatar'] ?? ''}', body: body.length > 500 ? body.substring(0, 500) : body, kind: '${p['kind'] ?? 'chat'}'));
          if (_messages.length > 300) _messages.removeLast();
        });
      },
    ).onPresenceSync((_) {
      if (!mounted) return;
      final all = [for (final s in ch.presenceState()) ...s.presences];
      setState(() {
        _people = max(1, all.length);
        for (final x in all) {
          final s = '${x.payload['stream_url'] ?? ''}', t = '${x.payload['title'] ?? ''}';
          if (s.isNotEmpty) _stream = s;
          if (t.isNotEmpty) _title = t;
        }
      });
    }).subscribe((status, _) async {
      if (!mounted) return;
      if (status == RealtimeSubscribeStatus.subscribed) {
        setState(() {
          _on = true;
          _failed = false;
        });
        await ch.track({'user_id': _uid, if (widget.host) 'title': widget.title, if (widget.host) 'stream_url': widget.stream});
      } else if (status != RealtimeSubscribeStatus.closed) {
        setState(() {
          _on = false;
          _failed = true;
        });
      }
    });
  }

  Future<void> _send(String body, [String kind = 'chat']) async {
    final text = body.trim();
    if (text.isEmpty || !_on) return;
    final me = ref.read(userProfileProvider);
    try {
      await SanctionGuard().ensureCanWrite();
      await _channel!.sendBroadcastMessage(event: 'message', payload: {'user_id': _uid, 'author': me.displayName.isEmpty ? me.username : me.displayName, 'avatar': me.avatarUrl, 'body': text, 'kind': kind});
      if (kind == 'chat') _text.clear();
    } catch (e) {
      if (mounted) showMessage(context, e is SanctionWriteException ? e.message : 'Mesaj gönderilemedi. Tekrar dene.');
    }
  }

  Future<void> _predict() async {
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Kim kazanır?', style: Theme.of(sheet).textTheme.titleLarge),
          const SizedBox(height: 8),
          for (final p in const ['Ev sahibi kazanır', 'Berabere biter', 'Konuk takım kazanır']) ListTile(title: Text(p), onTap: () => Navigator.pop(sheet, p)),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (v == null) return;
    await _send(v, 'prediction');
    if (mounted) ref.read(gamificationProvider.notifier).track('daily_predictions');
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final link = Uri.tryParse(_stream);
    return Scaffold(
      appBar: PageHeader(title: _title.isEmpty ? 'Yayın odası' : _title, actions: [
        if (widget.code.isNotEmpty) IconButton(tooltip: 'Oda kodunu paylaş', onPressed: () => Share.share('BASEBALL yayın odama gel. Oda kodu: ${widget.code}'), icon: const Icon(Icons.ios_share_rounded)),
      ]),
      body: Column(children: [
        Container(
          width: double.infinity,
          color: c.surfaceContainerLow,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(children: [
            Expanded(child: Text(_failed ? 'Bağlantı koptu' : !_on ? 'Bağlanıyor' : widget.code.isEmpty ? '$_people kişi burada' : 'Oda kodu ${widget.code}, $_people kişi', style: Theme.of(context).textTheme.labelLarge)),
            if (_failed) TextButton(onPressed: _connect, child: const Text('Yeniden bağlan')),
            if (link != null && link.scheme.startsWith('http')) TextButton(onPressed: () => launchUrl(link, mode: LaunchMode.externalApplication), child: const Text('Yayını aç')),
          ]),
        ),
        Expanded(
          child: _messages.isEmpty
              ? const EmptyNote(title: 'Sohbeti sen başlat', text: 'Yazılanlar yalnızca o an burada olanlara görünür ve saklanmaz.')
              : ListView.builder(reverse: true, padding: const EdgeInsets.fromLTRB(14, 10, 14, 10), itemCount: _messages.length, itemBuilder: (_, i) => _row(_messages[i], c)),
        ),
        SizedBox(
          height: 48,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 10), children: [
            if (widget.predictions) Padding(padding: const EdgeInsets.only(right: 6), child: ActionChip(label: const Text('Tahmin et'), onPressed: _on ? _predict : null)),
            for (final r in _reactions) IconButton(tooltip: 'Tepki gönder', onPressed: _on ? () => _send(r, 'reaction') : null, icon: Text(r, style: const TextStyle(fontSize: 23))),
          ]),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 6, 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(child: TextField(controller: _text, minLines: 1, maxLines: 4, maxLength: 400, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(hintText: 'Sohbete yaz', counterText: ''))),
              const SizedBox(width: 4),
              IconButton.filled(tooltip: 'Gönder', onPressed: _on ? () => _send(_text.text) : null, icon: const Icon(Icons.arrow_upward_rounded)),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _row(_Msg m, ColorScheme c) {
    if (m.kind == 'reaction') return Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text('${m.name} ${m.body}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 17)));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Avatar(name: m.name, url: m.avatar, size: 36, onTap: m.id.isEmpty ? null : () => context.push('/user/${m.id}')),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(m.name, style: Theme.of(context).textTheme.titleSmall),
            if (m.kind == 'prediction')
              Container(margin: const EdgeInsets.only(top: 3), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7), decoration: BoxDecoration(color: c.tertiaryContainer, borderRadius: BorderRadius.circular(12)), child: Text('Tahmini: ${m.body}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.onTertiaryContainer)))
            else
              Text(m.body, style: Theme.of(context).textTheme.bodyLarge),
          ]),
        ),
      ]),
    );
  }
}

/// Aynı yayını birlikte izlemek için kodlu sohbet odası.
class BroadcastRoomHubScreen extends StatefulWidget {
  const BroadcastRoomHubScreen({super.key});
  @override
  State<BroadcastRoomHubScreen> createState() => _HubState();
}

class _HubState extends State<BroadcastRoomHubScreen> {
  final _code = TextEditingController(), _title = TextEditingController(), _link = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    _title.dispose();
    _link.dispose();
    super.dispose();
  }

  void _open(String code, {bool host = false}) => Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => LiveRoom(channel: 'broadcast_room_$code', code: code, title: host ? (_title.text.trim().isEmpty ? 'Yayın odası' : _title.text.trim()) : '', stream: host ? _link.text.trim() : '', host: host)),
      );

  void _join() {
    final code = _code.text.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    code.length < 4 ? showMessage(context, 'Arkadaşının verdiği oda kodunu yaz.') : _open(code);
  }

  void _host() {
    final link = _link.text.trim();
    if (link.isNotEmpty && !(Uri.tryParse(link)?.scheme.startsWith('http') ?? false)) return showMessage(context, 'Yayın bağlantısı https:// ile başlamalı.');
    const letters = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = Random.secure();
    _open([for (var i = 0; i < 6; i++) letters[r.nextInt(letters.length)]].join(), host: true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const PageHeader(title: 'Yayın odası'),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 28), children: [
          Text('Aynı maçı farklı yerlerde izlerken birlikte konuşun.', style: Theme.of(context).textTheme.bodyLarge),
          const SectionTitle('Odaya gir', padding: EdgeInsets.fromLTRB(0, 20, 0, 10)),
          Row(children: [
            Expanded(child: TextField(controller: _code, maxLength: 12, textCapitalization: TextCapitalization.characters, inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]'))], decoration: const InputDecoration(hintText: 'Oda kodu', counterText: ''), onSubmitted: (_) => _join())),
            const SizedBox(width: 10),
            FilledButton(onPressed: _join, child: const Text('Gir')),
          ]),
          const SectionTitle('Oda aç', padding: EdgeInsets.fromLTRB(0, 28, 0, 10)),
          TextField(controller: _title, maxLength: 60, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Oda adı', counterText: '')),
          const SizedBox(height: 14),
          TextField(controller: _link, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'Yayın bağlantısı', helperText: 'İstersen boş bırak. Uygulama yayını göstermez, bağlantıyı odadakilere açar.')),
          const SizedBox(height: 16),
          FilledButton(onPressed: _host, child: const Text('Oda aç')),
        ]),
      );
}
