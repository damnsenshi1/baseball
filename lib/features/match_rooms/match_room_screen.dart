import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/design/states.dart';
import '../../core/design/tokens.dart';
import '../../providers/user_provider.dart';
import '../gamification/gamification_providers.dart';

/// Modül 18 + 25 — Canlı maç odası / watch party.
/// Supabase Realtime broadcast kanalı üzerinden anlık sohbet, tepki ve
/// tahminler; presence ile katılımcı sayısı.
class MatchRoomScreen extends ConsumerStatefulWidget {
  const MatchRoomScreen({super.key, required this.roomId, this.title = ''});

  final String roomId;
  final String title;

  @override
  ConsumerState<MatchRoomScreen> createState() => _MatchRoomScreenState();
}

class _RoomMessage {
  const _RoomMessage({
    required this.author,
    required this.body,
    required this.kind, // chat | reaction | prediction
    required this.sentAt,
  });

  final String author;
  final String body;
  final String kind;
  final DateTime sentAt;
}

class _MatchRoomScreenState extends ConsumerState<MatchRoomScreen> {
  RealtimeChannel? _channel;
  final _messages = <_RoomMessage>[];
  final _input = TextEditingController();
  final _scroll = ScrollController();
  int _participants = 1;
  bool _connected = false;
  String? _error;

  static const _reactions = ['🔥', '⚽', '🏆', '👏', '😱', '💔'];

  @override
  void initState() {
    super.initState();
    _connect();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(gamificationProvider.notifier).track('match_rooms');
      ref.read(gamificationProvider.notifier).track('daily_match_center');
    });
  }

  void _connect() {
    try {
      final client = Supabase.instance.client;
      final channel = client.channel(
        'match_room_${widget.roomId}',
        opts: const RealtimeChannelConfig(self: true),
      );
      channel
          .onBroadcast(
            event: 'message',
            callback: (payload) {
              final msg = _RoomMessage(
                author: (payload['author'] ?? 'Taraftar').toString(),
                body: (payload['body'] ?? '').toString(),
                kind: (payload['kind'] ?? 'chat').toString(),
                sentAt: DateTime.now(),
              );
              if (!mounted) return;
              setState(() => _messages.add(msg));
              _toBottom();
            },
          )
          .onPresenceSync((_) {
            if (!mounted) return;
            final states = channel.presenceState();
            setState(() => _participants =
                states.fold<int>(0, (n, s) => n + s.presences.length));
          })
          .subscribe((status, error) async {
            if (status == RealtimeSubscribeStatus.subscribed) {
              await channel.track({
                'user': Supabase.instance.client.auth.currentUser?.id ?? 'anon',
              });
              if (mounted) setState(() => _connected = true);
            } else if (error != null && mounted) {
              setState(() => _error = error.toString());
            }
          });
      _channel = channel;
    } catch (e) {
      setState(() => _error = e.toString());
    }
  }

  Future<void> _send(String body, {String kind = 'chat'}) async {
    if (body.trim().isEmpty || _channel == null) return;
    final profile = ref.read(userProfileProvider);
    final author = profile.displayName.isEmpty
        ? (profile.username.isEmpty ? 'Taraftar' : profile.username)
        : profile.displayName;
    await _channel!.sendBroadcastMessage(
      event: 'message',
      payload: {'author': author, 'body': body.trim(), 'kind': kind},
    );
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: AppTokens.animNormal,
          curve: Curves.easeOut,
        );
      }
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
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title.isEmpty ? 'Maç Odası' : widget.title,
                style: const TextStyle(fontSize: 17)),
            Text(
              _connected
                  ? '$_participants taraftar burada'
                  : 'Bağlanıyor...',
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
        ),
      ),
      body: _error != null
          ? ErrorState(
              message: 'Odaya bağlanılamadı.',
              onRetry: () {
                setState(() => _error = null);
                _connect();
              },
            )
          : Column(
              children: [
                Expanded(
                  child: _messages.isEmpty
                      ? const EmptyState(
                          icon: Icons.stadium_outlined,
                          title: 'Oda sessiz',
                          message:
                              'İlk mesajı sen at, tribünü coştur! Buradaki mesajlar maç boyunca canlıdır.',
                        )
                      : ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.all(AppTokens.s12),
                          itemCount: _messages.length,
                          itemBuilder: (_, i) {
                            final m = _messages[i];
                            if (m.kind == 'reaction') {
                              return Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      vertical: 2),
                                  child: Text('${m.author} ${m.body}',
                                      style:
                                          const TextStyle(fontSize: 18)),
                                ),
                              );
                            }
                            return Padding(
                              padding:
                                  const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                                  CircleAvatar(
                                    radius: 15,
                                    child: Text(m.author.isEmpty
                                        ? '?'
                                        : m.author[0].toUpperCase()),
                                  ),
                                  const SizedBox(width: AppTokens.s8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(m.author,
                                            style: TextStyle(
                                                fontWeight:
                                                    FontWeight.bold,
                                                fontSize: 12,
                                                color: scheme.primary)),
                                        Text(
                                          m.kind == 'prediction'
                                              ? '🎯 Tahmin: ${m.body}'
                                              : m.body,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
                SizedBox(
                  height: 46,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding:
                        const EdgeInsets.symmetric(horizontal: AppTokens.s12),
                    children: [
                      for (final r in _reactions)
                        Padding(
                          padding: const EdgeInsets.only(right: AppTokens.s8),
                          child: ActionChip(
                            label: Text(r,
                                style: const TextStyle(fontSize: 18)),
                            onPressed: () => _send(r, kind: 'reaction'),
                          ),
                        ),
                      ActionChip(
                        avatar: const Icon(Icons.online_prediction, size: 18),
                        label: const Text('Tahmin'),
                        onPressed: _showPredictionSheet,
                      ),
                    ],
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(AppTokens.s8),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _input,
                            decoration: const InputDecoration(
                                hintText: 'Tribüne yaz...'),
                            onSubmitted: (v) {
                              _send(v);
                              _input.clear();
                            },
                          ),
                        ),
                        const SizedBox(width: AppTokens.s8),
                        IconButton.filled(
                          onPressed: () {
                            _send(_input.text);
                            _input.clear();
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

  void _showPredictionSheet() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
                title: Text('Tahminin ne?',
                    style: TextStyle(fontWeight: FontWeight.bold))),
            for (final p in const [
              'Ev sahibi kazanır',
              'Beraberlik',
              'Deplasman kazanır'
            ])
              ListTile(
                leading: const Icon(Icons.sports_score),
                title: Text(p),
                onTap: () {
                  _send(p, kind: 'prediction');
                  ref
                      .read(gamificationProvider.notifier)
                      .track('daily_predictions');
                  Navigator.of(ctx).pop();
                },
              ),
          ],
        ),
      ),
    );
  }
}
