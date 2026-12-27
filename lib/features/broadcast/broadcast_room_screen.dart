import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../providers/user_provider.dart';

/// Yayın Odası: kullanıcıların aynı canlı yayın/watch-party etrafında
/// Supabase Realtime ile sohbet edip tepki verebildiği hafif oda sistemi.
/// Video dağıtımı BASEBALL sunucusuna yüklenmez; host isterse bir yayın URL'si
/// paylaşır, katılımcılar aynı odadan bu bağlantıyı açar.
class BroadcastRoomHubScreen extends ConsumerStatefulWidget {
  const BroadcastRoomHubScreen({super.key});

  @override
  ConsumerState<BroadcastRoomHubScreen> createState() => _BroadcastRoomHubScreenState();
}

class _BroadcastRoomHubScreenState extends ConsumerState<BroadcastRoomHubScreen> {
  final _code = TextEditingController();
  final _title = TextEditingController();
  final _stream = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    _title.dispose();
    _stream.dispose();
    super.dispose();
  }

  String _newCode() {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = Random.secure();
    return List.generate(6, (_) => alphabet[random.nextInt(alphabet.length)]).join();
  }

  String _normalizeCode(String value) {
    final clean = value.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    return clean.length <= 12 ? clean : clean.substring(0, 12);
  }

  Future<void> _open({required bool host}) async {
    final raw = host ? (_code.text.trim().isEmpty ? _newCode() : _code.text) : _code.text;
    final code = _normalizeCode(raw);
    if (code.length < 4) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Oda kodu en az 4 karakter olmalı.')),
      );
      return;
    }
    if (host) _code.text = code;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => BroadcastRoomScreen(
          roomId: code,
          title: _title.text.trim(),
          initialStreamUrl: host ? _stream.text.trim() : '',
          host: host,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Yayın Odası', style: TextStyle(fontWeight: FontWeight.w900))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: LinearGradient(
                    colors: [cs.primaryContainer, cs.surfaceContainerHigh],
                  ),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.live_tv_rounded, size: 38),
                    SizedBox(height: 10),
                    Text('Canlı yayını birlikte izle', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
                    SizedBox(height: 6),
                    Text('Oda kodunu paylaş; izleyiciler aynı yayın bağlantısına, canlı sohbete ve tepkilere tek yerden ulaşsın.'),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              TextField(
                controller: _code,
                textCapitalization: TextCapitalization.characters,
                maxLength: 12,
                decoration: InputDecoration(
                  labelText: 'Oda kodu',
                  hintText: 'Örn. DERBI24',
                  prefixIcon: const Icon(Icons.key_rounded),
                  suffixIcon: IconButton(
                    tooltip: 'Yeni kod üret',
                    onPressed: () => setState(() => _code.text = _newCode()),
                    icon: const Icon(Icons.casino_outlined),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _title,
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: 'Oda başlığı (host için)',
                  hintText: 'Derbi Yayın Odası',
                  prefixIcon: Icon(Icons.title_rounded),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _stream,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Yayın bağlantısı (isteğe bağlı)',
                  hintText: 'https://…',
                  prefixIcon: Icon(Icons.link_rounded),
                  helperText: 'BASEBALL videoyu yeniden yayınlamaz; yalnızca oda içinde bağlantıyı paylaşır.',
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _open(host: false),
                      icon: const Icon(Icons.login_rounded),
                      label: const Text('Odaya katıl'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _open(host: true),
                      icon: const Icon(Icons.add_to_queue_rounded),
                      label: const Text('Oda oluştur'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BroadcastMessage {
  const _BroadcastMessage(this.author, this.body, this.kind);
  final String author;
  final String body;
  final String kind;
}

class BroadcastRoomScreen extends ConsumerStatefulWidget {
  const BroadcastRoomScreen({
    super.key,
    required this.roomId,
    this.title = '',
    this.initialStreamUrl = '',
    this.host = false,
  });

  final String roomId;
  final String title;
  final String initialStreamUrl;
  final bool host;

  @override
  ConsumerState<BroadcastRoomScreen> createState() => _BroadcastRoomScreenState();
}

class _BroadcastRoomScreenState extends ConsumerState<BroadcastRoomScreen> {
  RealtimeChannel? _channel;
  final _messages = <_BroadcastMessage>[];
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _connected = false;
  String _streamUrl = '';
  String _roomTitle = '';
  int _participants = 1;
  String? _error;

  static const reactions = ['🔥', '👏', '😱', '🏆', '⚽', '❤️'];

  @override
  void initState() {
    super.initState();
    _streamUrl = widget.initialStreamUrl;
    _roomTitle = widget.title;
    _connect();
  }

  void _connect() {
    final client = Supabase.instance.client;
    final channel = client.channel(
      'broadcast_room_${widget.roomId}',
      opts: const RealtimeChannelConfig(self: true),
    );
    channel
        .onBroadcast(
          event: 'message',
          callback: (payload) {
            if (!mounted) return;
            setState(() {
              _messages.add(_BroadcastMessage(
                (payload['author'] ?? 'Taraftar').toString(),
                (payload['body'] ?? '').toString(),
                (payload['kind'] ?? 'chat').toString(),
              ));
            });
            _toBottom();
          },
        )
        .onPresenceSync((_) {
          if (!mounted) return;
          final states = channel.presenceState();
          var participants = 0;
          String stream = _streamUrl;
          String title = _roomTitle;
          for (final state in states) {
            participants += state.presences.length;
            for (final presence in state.presences) {
              final payload = presence.payload;
              final candidate = (payload['stream_url'] ?? '').toString();
              final candidateTitle = (payload['title'] ?? '').toString();
              if (candidate.isNotEmpty) stream = candidate;
              if (candidateTitle.isNotEmpty) title = candidateTitle;
            }
          }
          setState(() {
            _participants = participants == 0 ? 1 : participants;
            _streamUrl = stream;
            _roomTitle = title;
          });
        })
        .subscribe((status, error) async {
          if (status == RealtimeSubscribeStatus.subscribed) {
            final profile = ref.read(userProfileProvider);
            await channel.track({
              'user_id': client.auth.currentUser?.id ?? 'anon',
              'name': profile.displayName.isEmpty ? profile.username : profile.displayName,
              'host': widget.host,
              'title': widget.host ? widget.title : '',
              'stream_url': widget.host ? widget.initialStreamUrl : '',
            });
            if (mounted) setState(() => _connected = true);
          } else if (error != null && mounted) {
            setState(() => _error = error.toString());
          }
        });
    _channel = channel;
  }

  Future<void> _send(String value, {String kind = 'chat'}) async {
    final text = value.trim();
    if (text.isEmpty || _channel == null) return;
    final profile = ref.read(userProfileProvider);
    final author = profile.displayName.isEmpty
        ? (profile.username.isEmpty ? 'Taraftar' : profile.username)
        : profile.displayName;
    await _channel!.sendBroadcastMessage(
      event: 'message',
      payload: {'author': author, 'body': text, 'kind': kind},
    );
    if (kind == 'chat') _input.clear();
  }

  Future<void> _openStream() async {
    final uri = Uri.tryParse(_streamUrl);
    if (uri == null || !uri.hasScheme) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Geçerli yayın bağlantısı yok.')));
      }
      return;
    }
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  void dispose() {
    _channel?.unsubscribe();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_roomTitle.isEmpty ? 'Yayın Odası • ${widget.roomId}' : _roomTitle, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
            Text(_connected ? '$_participants kişi • ${widget.roomId}' : 'Bağlanıyor…', style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
      ),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Yayın odasına bağlanılamadı: $_error', textAlign: TextAlign.center)))
          : Column(
              children: [
                if (_streamUrl.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                    child: Material(
                      color: cs.primaryContainer,
                      borderRadius: BorderRadius.circular(18),
                      child: ListTile(
                        leading: const Icon(Icons.live_tv_rounded),
                        title: const Text('Yayın bağlantısı', style: TextStyle(fontWeight: FontWeight.w900)),
                        subtitle: Text(_streamUrl, maxLines: 1, overflow: TextOverflow.ellipsis),
                        trailing: FilledButton.tonal(onPressed: _openStream, child: const Text('Aç')),
                      ),
                    ),
                  ),
                Expanded(
                  child: _messages.isEmpty
                      ? const Center(child: Text('Oda hazır. İlk mesajı sen gönder 👋'))
                      : ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.all(12),
                          itemCount: _messages.length,
                          itemBuilder: (_, i) {
                            final m = _messages[i];
                            if (m.kind == 'reaction') {
                              return Center(child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text('${m.author} ${m.body}', style: const TextStyle(fontSize: 18))));
                            }
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  CircleAvatar(radius: 16, child: Text(m.author.isEmpty ? '?' : m.author[0].toUpperCase())),
                                  const SizedBox(width: 8),
                                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text(m.author, style: TextStyle(color: cs.primary, fontSize: 12, fontWeight: FontWeight.w900)),
                                    Text(m.body),
                                  ])),
                                ],
                              ),
                            );
                          },
                        ),
                ),
                SizedBox(
                  height: 48,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    children: [
                      for (final emoji in reactions)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ActionChip(label: Text(emoji, style: const TextStyle(fontSize: 18)), onPressed: () => _send(emoji, kind: 'reaction')),
                        ),
                    ],
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _input,
                            minLines: 1,
                            maxLines: 4,
                            onSubmitted: _send,
                            decoration: const InputDecoration(hintText: 'Yayın odasına mesaj yaz…'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(onPressed: () => _send(_input.text), icon: const Icon(Icons.send_rounded)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
