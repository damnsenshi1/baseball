import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../features/stories/story_widgets.dart';
import '../core/design/bb.dart';
import '../core/media/post_media_view.dart' show showPostMediaViewer;
import '../core/media/video_prepare.dart';
import '../core/social/people_picker.dart';
import '../core/social/rich_body.dart';
import '../core/social/share_sheet.dart' show splitSharedPost;
import '../features/feed/providers/feed_providers.dart';
import '../features/feed/widgets/post_actions.dart' show cleanPostText;
import '../features/feed/widgets/post_media.dart' show showPhotoViewer;
import '../features/live_scores/match_data.dart' show months;
import '../features/privacy/privacy_settings.dart';
import '../features/profile/data/profile_repository.dart';
import '../features/social/data/messages_repository.dart';
import '../features/social/data/social_repository.dart' show socialRepositoryProvider;

/// Sohbet listesi.
class MessagesScreen extends ConsumerStatefulWidget {
  const MessagesScreen({super.key});
  @override
  ConsumerState<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends ConsumerState<MessagesScreen> {
  String _q = '';
  bool _archive = false, _requests = false;

  Future<void> _new() async {
    final p = await showPeoplePicker(context, ref, title: 'Yeni mesaj');
    if (p != null && mounted) context.push('/messages/${p['id']}');
  }

  Future<void> _menu(ConversationPreview m, bool archived) async {
    final red = Theme.of(context).colorScheme.error;
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.person_outline_rounded), title: const Text('Profili gör'), onTap: () => Navigator.pop(s, 'profile')),
          ListTile(leading: const Icon(Icons.archive_outlined), title: Text(archived ? 'Arşivden çıkar' : 'Arşivle'), onTap: () => Navigator.pop(s, 'archive')),
          ListTile(leading: Icon(Icons.delete_outline_rounded, color: red), title: Text('Sohbeti sil', style: TextStyle(color: red)), onTap: () => Navigator.pop(s, 'delete')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (v == null || !mounted) return;
    final repo = ref.read(messagesRepositoryProvider);
    if (v == 'profile') {
      context.push('/user/${m.userId}');
    } else if (v == 'archive') {
      await repo.setArchived(m.userId, !archived);
      ref.invalidate(archivedConversationsProvider);
    } else if (await confirmClearChat(context, m.displayName)) {
      await repo.clearConversation(m.userId);
      ref.invalidate(conversationsProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final chats = ref.watch(conversationsProvider);
    final archived = ref.watch(archivedConversationsProvider).valueOrNull ?? const <String>{};
    final all = chats.valueOrNull ?? const <ConversationPreview>[];
    final waiting = ref.watch(dmRequestsProvider).valueOrNull ?? const <String>{};
    final hidden = all.where((m) => archived.contains(m.userId) && !waiting.contains(m.userId)).length;
    final asking = all.where((m) => waiting.contains(m.userId)).length;
    final q = _q.trim().toLowerCase();
    final list = [
      for (final m in all)
        if (waiting.contains(m.userId) == _requests && (_requests || archived.contains(m.userId) == _archive) && (q.isEmpty || '${m.displayName} ${m.username} ${m.lastMessage}'.toLowerCase().contains(q))) m,
    ];
    final t = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_archive && !_requests,
      onPopInvokedWithResult: (did, _) {
        if (!did) setState(() => _archive = _requests = false);
      },
      child: Scaffold(
        appBar: PageHeader(title: _requests ? 'Mesaj istekleri' : _archive ? 'Arşiv' : 'Mesajlar', actions: [IconButton(tooltip: 'Yeni mesaj', onPressed: _new, icon: const Icon(Icons.edit_outlined))]),
        body: chats.when(
          skipLoadingOnReload: true,
          skipLoadingOnRefresh: true,
          skipError: chats.hasValue,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => EmptyNote(text: 'Mesajlar yüklenemedi. Bağlantını kontrol et.', action: 'Tekrar dene', onAction: () => ref.invalidate(conversationsProvider)),
          data: (_) => all.isEmpty
              ? EmptyNote(title: 'Henüz mesajın yok', text: 'Takım arkadaşını ya da takip ettiğin birini bul, yaz.', action: 'Mesaj yaz', onAction: _new)
              : RefreshIndicator(
                  onRefresh: () async => ref.invalidate(conversationsProvider),
                  child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.only(bottom: 24), children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: TextField(onChanged: (v) => setState(() => _q = v), decoration: const InputDecoration(hintText: 'Sohbetlerde ara', prefixIcon: Icon(Icons.search_rounded))),
                    ),
                    if (!_archive && !_requests && asking > 0 && q.isEmpty) ListTile(leading: const Icon(Icons.mark_email_unread_outlined), title: const Text('Mesaj istekleri'), trailing: Badge(label: Text('$asking')), onTap: () => setState(() => _requests = true)),
                    if (_requests) Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: Text('Bu kişileri takip etmiyorsun. Kabul edene kadar mesajını gördüğünü bilmezler.', style: t.bodyMedium)),
                    if (!_archive && !_requests && hidden > 0 && q.isEmpty) ListTile(leading: const Icon(Icons.archive_outlined), title: const Text('Arşiv'), trailing: Text('$hidden', style: t.bodyMedium), onTap: () => setState(() => _archive = true)),
                    if (list.isEmpty) Padding(padding: const EdgeInsets.all(36), child: Text(q.isEmpty ? 'Burada sohbet yok.' : 'Aramana uyan sohbet yok.', textAlign: TextAlign.center)),
                    for (final m in list)
                      InkWell(
                        onTap: () => context.push('/messages/${m.userId}'),
                        onLongPress: () => _menu(m, _archive),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                          child: Row(children: [
                            StoryAvatar(userId: m.userId, name: m.displayName, url: m.avatarUrl, size: 56),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(m.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium?.copyWith(height: 1.25)),
                                const SizedBox(height: 2),
                                Text(m.lastMessage, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyMedium?.copyWith(color: m.unread > 0 ? c.onSurface : c.onSurfaceVariant, fontWeight: m.unread > 0 ? FontWeight.w600 : FontWeight.w400)),
                              ]),
                            ),
                            const SizedBox(width: 10),
                            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                              Text(shortAgo(m.updatedAt), style: t.bodySmall),
                              const SizedBox(height: 5),
                              if (m.unread > 0) Badge(label: Text(m.unread > 99 ? '99+' : '${m.unread}', semanticsLabel: '${m.unread} okunmamış')) else const SizedBox(height: 16),
                            ]),
                          ]),
                        ),
                      ),
                  ]),
                ),
        ),
      ),
    );
  }
}

Future<bool> confirmClearChat(BuildContext context, String name) async =>
    await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Sohbet silinsin mi?'),
        content: Text('$name ile mesajların yalnızca senin için silinir. O yine görebilir.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Vazgeç')),
          TextButton(style: TextButton.styleFrom(foregroundColor: Theme.of(d).colorScheme.error), onPressed: () => Navigator.pop(d, true), child: const Text('Sil')),
        ],
      ),
    ) ??
    false;

/// Gönderilmekte olan mesaj; sunucu onaylayınca gerçek mesajla yer değiştirir.
class _Pending {
  _Pending(this.text, {this.bytes, this.ext = 'jpg', this.type = 'text', this.ms = 0, this.replyTo = '', this.video});
  final String text, ext, type, replyTo;
  final Uint8List? bytes;
  final XFile? video;
  final int ms;
  bool failed = false;
}

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.userId});
  final String userId;
  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _text = TextEditingController(), _focus = FocusNode(), _scroll = ScrollController();
  final _recorder = AudioRecorder();
  final _voice = BytesBuilder(copy: false);
  final _pending = <_Pending>[];
  List<DirectMessage> _messages = [];
  Map<String, List<MessageReaction>> _reactions = {};
  Map<String, dynamic> _person = {};
  DirectMessage? _reply;
  RealtimeChannel? _presence;
  StreamSubscription<Uint8List>? _voiceSub;
  Timer? _typingOff, _typingWait, _voiceTick;
  DateTime? _voiceAt;
  bool _asking = false, _accepted = false;
  bool _loading = true, _failed = false, _online = false, _typing = false, _again = false, _busy = false;

  String get _me => Supabase.instance.client.auth.currentUser?.id ?? '';
  MessagesRepository get _repo => ref.read(messagesRepositoryProvider);
  String get _name => '${_person['display_name'] ?? ''}'.trim().isEmpty ? '${_person['username'] ?? 'Sohbet'}' : '${_person['display_name']}';

  @override
  void initState() {
    super.initState();
    _load();
    _joinPresence();
    _text.addListener(_typed);
  }

  @override
  void dispose() {
    _typingOff?.cancel();
    _typingWait?.cancel();
    _voiceTick?.cancel();
    _voiceSub?.cancel();
    _recorder.dispose();
    if (_presence != null) Supabase.instance.client.removeChannel(_presence!);
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    // Üst üste gelen canlı olaylarda tek istek, en son hâliyle.
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      final asking = !_accepted && (await _repo.requests()).contains(widget.userId);
      final r = await Future.wait<Object?>([_repo.thread(widget.userId, markRead: !asking), if (_person.isEmpty) ref.read(profileRepositoryProvider).getProfileById(widget.userId)]);
      if (!mounted) return;
      final d = r[0]! as ThreadData;
      setState(() {
        _messages = d.messages.reversed.toList();
        _reactions = d.reactions;
        _asking = asking;
        if (r.length > 1) _person = (r[1] as Map<String, dynamic>?) ?? {};
        _loading = _failed = false;
      });
      ref.invalidate(unreadMessagesProvider);
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = _messages.isEmpty;
        });
      }
    } finally {
      _busy = false;
      if (_again && mounted) {
        _again = false;
        unawaited(_load());
      }
    }
  }

  void _joinPresence() {
    if (_me.isEmpty) return;
    final pair = [_me, widget.userId]..sort();
    final show = ref.read(privacySettingsProvider).showOnlineStatus;
    final ch = _presence = Supabase.instance.client.channel('dm_${pair.join('_')}', opts: const RealtimeChannelConfig(self: false));
    ch
        .onPresenceSync((_) {
          final on = ch.presenceState().any((s) => s.presences.any((x) => x.payload['user_id'] == widget.userId));
          if (mounted) setState(() => _online = on);
        })
        .onBroadcast(
          event: 'typing',
          callback: (p) {
            if (p['user_id'] != widget.userId || !mounted) return;
            setState(() => _typing = true);
            _typingOff?.cancel();
            _typingOff = Timer(const Duration(seconds: 4), () => mounted ? setState(() => _typing = false) : null);
          },
        )
        .subscribe((status, _) async {
          if (status == RealtimeSubscribeStatus.subscribed && show) await ch.track({'user_id': _me});
        });
  }

  void _typed() {
    setState(() {});
    if (_text.text.isEmpty || (_typingWait?.isActive ?? false)) return;
    _typingWait = Timer(const Duration(seconds: 3), () {});
    _presence?.sendBroadcastMessage(event: 'typing', payload: {'user_id': _me});
  }

  Future<void> _deliver(_Pending p) async {
    setState(() {
      p.failed = false;
      if (!_pending.contains(p)) _pending.insert(0, p);
    });
    try {
      var bytes = p.bytes;
      if (p.video != null) bytes = await (await prepareVideo(p.video!)).file.readAsBytes();
      await _repo.send(widget.userId, p.text, media: bytes, ext: p.ext, mediaType: p.type, durationMs: p.ms, replyToId: p.replyTo);
      await _load();
      if (mounted) setState(() => _pending.remove(p));
    } catch (e) {
      if (!mounted) return;
      setState(() => p.failed = true);
      final closed = e is PostgrestException && e.code == '42501';
      showMessage(context, e is VideoTooLarge ? '$e' : closed ? 'Bu kişi mesaj kabul etmiyor.' : 'Mesaj gitmedi. Tekrar göndermek için üstüne dokun.');
    }
  }

  void _sendText() {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    HapticFeedback.lightImpact();
    final reply = _reply?.id ?? '';
    _text.clear();
    setState(() => _reply = null);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _deliver(_Pending(t, replyTo: reply));
  }

  Future<void> _attach() async {
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Fotoğraf seç'), onTap: () => Navigator.pop(s, 'photo')),
          ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Fotoğraf çek'), onTap: () => Navigator.pop(s, 'camera')),
          ListTile(leading: const Icon(Icons.videocam_outlined), title: const Text('Video seç'), onTap: () => Navigator.pop(s, 'video')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (v == null) return;
    final reply = _reply?.id ?? '';
    final picker = ImagePicker();
    if (v == 'video') {
      final f = await picker.pickVideo(source: ImageSource.gallery, maxDuration: const Duration(minutes: 2));
      if (f == null || !mounted) return;
      setState(() => _reply = null);
      return _deliver(_Pending('', video: f, ext: 'mp4', type: 'video', replyTo: reply));
    }
    final f = await picker.pickImage(source: v == 'camera' ? ImageSource.camera : ImageSource.gallery, imageQuality: 84, maxWidth: 1600);
    if (f == null) return;
    final b = await f.readAsBytes();
    if (!mounted) return;
    setState(() => _reply = null);
    await _deliver(_Pending('', bytes: b, ext: f.name.contains('.') ? f.name.split('.').last : 'jpg', type: 'image', replyTo: reply));
  }

  Future<void> _record() async {
    if (!await _recorder.hasPermission()) {
      if (mounted) showMessage(context, 'Sesli mesaj için mikrofon izni gerekli. Telefonunun ayarlarından açabilirsin.');
      return;
    }
    _voice.clear();
    final stream = await _recorder.startStream(const RecordConfig(encoder: AudioEncoder.pcm16bits, sampleRate: 16000, numChannels: 1));
    _voiceSub = stream.listen(_voice.add);
    HapticFeedback.mediumImpact();
    setState(() => _voiceAt = DateTime.now());
    _voiceTick = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted) return;
      setState(() {});
      if (DateTime.now().difference(_voiceAt!) > const Duration(minutes: 3)) _finishVoice(true);
    });
  }

  Future<void> _finishVoice(bool send) async {
    final at = _voiceAt;
    if (at == null) return;
    _voiceTick?.cancel();
    final ms = DateTime.now().difference(at).inMilliseconds;
    setState(() => _voiceAt = null);
    await _recorder.stop();
    await _voiceSub?.cancel();
    final pcm = _voice.takeBytes();
    if (!send || !mounted) return;
    if (ms < 700 || pcm.isEmpty) return showMessage(context, 'Kayıt çok kısa.');
    final reply = _reply?.id ?? '';
    setState(() => _reply = null);
    await _deliver(_Pending('', bytes: wavFromPcm(pcm, 16000), ext: 'wav', type: 'audio', ms: ms, replyTo: reply));
  }

  Future<void> _menu(DirectMessage m) async {
    HapticFeedback.mediumImpact();
    final mine = m.senderId == _me;
    final red = Theme.of(context).colorScheme.error;
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(children: [
              for (final e in const ['❤️', '😂', '👍', '🔥', '😮', '😢']) Expanded(child: InkWell(borderRadius: BorderRadius.circular(24), onTap: () => Navigator.pop(s, 'r:$e'), child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(e, textAlign: TextAlign.center, style: const TextStyle(fontSize: 30))))),
            ]),
          ),
          ListTile(leading: const Icon(Icons.reply_rounded), title: const Text('Yanıtla'), onTap: () => Navigator.pop(s, 'reply')),
          if (m.body.isNotEmpty) ListTile(leading: const Icon(Icons.copy_rounded), title: const Text('Kopyala'), onTap: () => Navigator.pop(s, 'copy')),
          if (mine && m.body.isNotEmpty && splitSharedPost(m.body).postId.isEmpty) ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Düzenle'), onTap: () => Navigator.pop(s, 'edit')),
          if (mine) ListTile(leading: Icon(Icons.delete_outline_rounded, color: red), title: Text('Herkesten sil', style: TextStyle(color: red)), onTap: () => Navigator.pop(s, 'delete')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (v == null || !mounted) return;
    try {
      if (v.startsWith('r:')) {
        await _react(m, v.substring(2));
      } else if (v == 'reply') {
        setState(() => _reply = m);
        _focus.requestFocus();
      } else if (v == 'copy') {
        await Clipboard.setData(ClipboardData(text: m.body));
        if (mounted) showMessage(context, 'Kopyalandı.');
      } else if (v == 'edit') {
        var draft = m.body;
        final value = await showDialog<String>(
          context: context,
          builder: (d) => AlertDialog(
            title: const Text('Mesajı düzenle'),
            content: TextFormField(initialValue: m.body, autofocus: true, minLines: 1, maxLines: 6, maxLength: 2000, onChanged: (x) => draft = x),
            actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Vazgeç')), TextButton(onPressed: () => Navigator.pop(d, draft.trim()), child: const Text('Kaydet'))],
          ),
        );
        if (value == null || value.isEmpty || value == m.body) return;
        await _repo.editMessage(m.id, value, replyToId: m.replyToId);
        await _load();
      } else {
        setState(() => _messages.removeWhere((x) => x.id == m.id));
        await _repo.deleteMessage(m.id);
      }
    } catch (_) {
      if (mounted) showMessage(context, 'İşlem tamamlanamadı. Bağlantını kontrol et.');
      await _load();
    }
  }

  Future<void> _react(DirectMessage m, String emoji) async {
    final own = [for (final x in _reactions[m.id] ?? const <MessageReaction>[]) if (x.senderId == _me) x];
    for (final x in own) {
      await _repo.removeReaction(x.rowId);
    }
    if (own.isEmpty || own.first.emoji != emoji) await _repo.react(widget.userId, m.id, emoji);
    await _load();
  }

  Future<void> _chatMenu() async {
    final red = Theme.of(context).colorScheme.error;
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (s) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.person_outline_rounded), title: const Text('Profili gör'), onTap: () => Navigator.pop(s, 'profile')),
          ListTile(leading: const Icon(Icons.archive_outlined), title: const Text('Sohbeti arşivle'), onTap: () => Navigator.pop(s, 'archive')),
          ListTile(leading: Icon(Icons.delete_outline_rounded, color: red), title: Text('Sohbeti sil', style: TextStyle(color: red)), onTap: () => Navigator.pop(s, 'delete')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (v == null || !mounted) return;
    if (v == 'profile') {
      context.push('/user/${widget.userId}');
      return;
    }
    if (v == 'delete' && !await confirmClearChat(context, _name)) return;
    v == 'archive' ? await _repo.setArchived(widget.userId, true) : await _repo.clearConversation(widget.userId);
    ref.invalidate(archivedConversationsProvider);
    ref.invalidate(conversationsProvider);
    if (mounted) context.canPop() ? context.pop() : context.go('/home');
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(dmChangesProvider, (_, __) => _load());
    final c = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final status = _typing ? 'yazıyor' : _online ? 'Çevrimiçi' : '${_person['username'] ?? ''}'.isEmpty ? '' : '@${_person['username']}';
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        titleSpacing: 0,
        leading: IconButton(tooltip: 'Geri', onPressed: () => context.canPop() ? context.pop() : context.go('/home'), icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 22)),
        title: InkWell(
          onTap: () => context.push('/user/${widget.userId}'),
          child: Row(children: [
            StoryAvatar(userId: widget.userId, name: _name, url: '${_person['avatar_url'] ?? ''}', size: 42),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_loading ? '' : _name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium?.copyWith(height: 1.2)),
                if (status.isNotEmpty) Text(status, maxLines: 1, style: t.bodySmall?.copyWith(height: 1.2, color: _typing || _online ? const Color(0xFF1F7A3D) : null)),
              ]),
            ),
          ]),
        ),
        actions: [IconButton(tooltip: 'Sohbet seçenekleri', onPressed: _chatMenu, icon: const Icon(Icons.more_horiz_rounded)), const SizedBox(width: 4)],
        bottom: PreferredSize(preferredSize: const Size.fromHeight(1), child: Divider(color: c.outlineVariant)),
      ),
      body: Column(children: [
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _failed
                  ? EmptyNote(
                      text: 'Sohbet yüklenemedi. Bağlantını kontrol et.',
                      action: 'Tekrar dene',
                      onAction: () {
                        setState(() => _loading = true);
                        _load();
                      },
                    )
                  : _messages.isEmpty && _pending.isEmpty
                      ? Center(child: Padding(padding: const EdgeInsets.all(32), child: Text('$_name ile sohbetin burada başlayacak.', textAlign: TextAlign.center, style: t.bodyLarge)))
                      : ListView.builder(
                          controller: _scroll,
                          reverse: true,
                          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
                          itemCount: _pending.length + _messages.length,
                          itemBuilder: (_, i) => i < _pending.length ? _pendingBubble(_pending[i], c) : _row(i - _pending.length, c, t),
                        ),
        ),
        if (_asking) _request(c, t) else _composer(c, t),
      ]),
    );
  }

  Widget _request(ColorScheme c, TextTheme t) => Container(
        decoration: BoxDecoration(color: c.surface, border: Border(top: BorderSide(color: c.outlineVariant))),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('$_name sana yazmak istiyor', textAlign: TextAlign.center, style: t.titleMedium),
              const SizedBox(height: 4),
              Text('Kabul edene kadar mesajını gördüğünü bilmez.', textAlign: TextAlign.center, style: t.bodyMedium),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(child: OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: c.error), onPressed: () => _answer('block'), child: const FittedBox(child: Text('Engelle')))),
                const SizedBox(width: 8),
                Expanded(child: OutlinedButton(onPressed: () => _answer('delete'), child: const FittedBox(child: Text('Sil')))),
                const SizedBox(width: 8),
                Expanded(child: FilledButton(onPressed: () => _answer('accept'), child: const FittedBox(child: Text('Kabul et')))),
              ]),
            ]),
          ),
        ),
      );

  Future<void> _answer(String v) async {
    if (v == 'block' && !await askConfirm(context, title: '$_name engellensin mi?', text: 'Sana yazamaz, profilini göremez.', yes: 'Engelle', danger: true)) return;
    try {
      if (v == 'accept') {
        await PeopleList.of(ref).set(PeopleList.restricted, widget.userId, false);
        await _repo.accept(widget.userId);
        _accepted = true;
        await _load();
      } else {
        if (v == 'block') await ref.read(socialRepositoryProvider).blockUser(widget.userId);
        await _repo.clearConversation(widget.userId);
        if (mounted) context.canPop() ? context.pop() : context.go('/home');
      }
      ref.invalidate(dmRequestsProvider);
      ref.invalidate(conversationsProvider);
    } catch (_) {
      if (mounted) showMessage(context, 'İşlem tamamlanamadı. Bağlantını kontrol et.');
    }
  }

  Widget _pendingBubble(_Pending p, ColorScheme c) => Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: GestureDetector(
            onTap: p.failed ? () => _deliver(p) : null,
            onLongPress: p.failed ? () => setState(() => _pending.remove(p)) : null,
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Opacity(
                opacity: .7,
                child: p.type == 'image'
                    ? ClipRRect(borderRadius: BorderRadius.circular(18), child: Image.memory(p.bytes!, width: 210, fit: BoxFit.cover))
                    : _Bubble(mine: true, child: Text(p.type == 'audio' ? 'Sesli mesaj' : p.type == 'video' ? 'Video' : p.text, style: TextStyle(fontSize: 16, color: c.onPrimary))),
              ),
              Padding(padding: const EdgeInsets.only(top: 3, right: 4), child: Text(p.failed ? 'Gitmedi, tekrar göndermek için dokun' : 'Gönderiliyor', style: TextStyle(fontSize: 13, color: p.failed ? c.error : c.onSurfaceVariant))),
            ]),
          ),
        ),
      );

  Widget _row(int i, ColorScheme c, TextTheme t) {
    final m = _messages[i];
    final mine = m.senderId == _me;
    final older = i + 1 < _messages.length ? _messages[i + 1] : null;
    final newer = i > 0 ? _messages[i - 1] : null;
    bool sameDay(DateTime? a, DateTime? b) => a != null && b != null && a.toLocal().day == b.toLocal().day && a.toLocal().month == b.toLocal().month && a.toLocal().year == b.toLocal().year;
    final gap = older == null || m.createdAt == null || older.createdAt == null || m.createdAt!.difference(older.createdAt!).inMinutes > 60 || !sameDay(m.createdAt, older.createdAt);
    final lastOfGroup = newer == null || newer.senderId != m.senderId;
    final reacts = _reactions[m.id] ?? const <MessageReaction>[];
    final shared = splitSharedPost(m.body);
    final ink = mine ? c.onPrimary : c.onSurface;
    final emojiOnly = m.mediaUrl.isEmpty && m.replyToId.isEmpty && RegExp(r'^(?:\p{Extended_Pictographic}|\u200d|\ufe0f|[\u{1F3FB}-\u{1F3FF}]|\s){1,12}$', unicode: true).hasMatch(m.body);
    final quoted = m.replyToId.isEmpty ? null : _messages.where((x) => x.id == m.replyToId).firstOrNull;

    final parts = <Widget>[
      if (m.replyToId.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: _Bubble(mine: mine, quote: true, child: Text(quoted == null ? 'Silinmiş mesaj' : quoted.body.isEmpty ? (quoted.mediaType == 'audio' ? 'Sesli mesaj' : quoted.mediaType == 'video' ? 'Video' : 'Fotoğraf') : quoted.body, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodySmall)),
        ),
      if (shared.postId.isNotEmpty) SharedPostCard(postId: shared.postId),
      if (m.mediaUrl.isNotEmpty)
        if (m.mediaType == 'audio')
          _Bubble(mine: mine, child: VoiceNote(url: m.mediaUrl, ms: m.durationMs, color: ink))
        else if (m.mediaType == 'video')
          GestureDetector(
            onTap: () => showPostMediaViewer(context, url: m.mediaUrl, mediaType: 'video'),
            child: Container(width: 210, height: 150, decoration: BoxDecoration(color: Palet.nightDeep, borderRadius: BorderRadius.circular(18)), child: const Icon(Icons.play_circle_fill_rounded, size: 56, color: Colors.white, semanticLabel: 'Videoyu oynat')),
          )
        else
          GestureDetector(
            onTap: () => showPhotoViewer(context, [m.mediaUrl]),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: CachedNetworkImage(imageUrl: m.mediaUrl, cacheKey: m.mediaUrl.split('?').first, width: 220, height: 260, fit: BoxFit.cover, memCacheWidth: 660, placeholder: (_, __) => Container(width: 220, height: 260, color: c.surfaceContainerLow), errorWidget: (_, __, ___) => Container(width: 220, height: 90, alignment: Alignment.center, color: c.surfaceContainerLow, child: const Text('Fotoğraf açılamadı'))),
            ),
          ),
      if (shared.text.isNotEmpty)
        Padding(
          padding: EdgeInsets.only(top: m.mediaUrl.isNotEmpty || shared.postId.isNotEmpty ? 4 : 0),
          child: emojiOnly ? Text(m.body, style: const TextStyle(fontSize: 44, height: 1.2)) : _Bubble(mine: mine, tail: lastOfGroup, child: RichBody(shared.text, linkColor: mine ? c.onPrimary : null, style: TextStyle(fontSize: 16, height: 1.35, color: ink))),
        ),
    ];

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (gap && m.createdAt != null) Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Text(_stamp(m.createdAt!), textAlign: TextAlign.center, style: t.bodySmall)),
      Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Padding(
          padding: EdgeInsets.only(bottom: lastOfGroup ? 8 : 3),
          child: GestureDetector(
            onLongPress: () => _menu(m),
            onDoubleTap: () => _react(m, '❤️').catchError((_) {}),
            onHorizontalDragEnd: (d) {
              if ((d.primaryVelocity ?? 0).abs() > 300) {
                setState(() => _reply = m);
                _focus.requestFocus();
              }
            },
            child: Column(crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
              ...parts,
              if (reacts.isNotEmpty)
                Transform.translate(
                  offset: const Offset(0, -5),
                  child: Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.outlineVariant)), child: Text(reacts.map((x) => x.emoji).toSet().join(' '), style: const TextStyle(fontSize: 15))),
                ),
              if (i == 0 && mine && m.read && _pending.isEmpty) Padding(padding: const EdgeInsets.only(top: 3, right: 4), child: Text('Görüldü', style: t.bodySmall)),
            ]),
          ),
        ),
      ),
    ]);
  }

  String _stamp(DateTime d) {
    final x = d.toLocal(), n = DateTime.now();
    final clock = '${x.hour.toString().padLeft(2, '0')}:${x.minute.toString().padLeft(2, '0')}';
    final days = DateTime(n.year, n.month, n.day).difference(DateTime(x.year, x.month, x.day)).inDays;
    return days == 0 ? 'Bugün $clock' : days == 1 ? 'Dün $clock' : '${x.day} ${months[x.month - 1]}${x.year == n.year ? '' : ' ${x.year}'} $clock';
  }

  Widget _composer(ColorScheme c, TextTheme t) {
    final at = _voiceAt;
    final typing = _text.text.trim().isNotEmpty;
    Widget round(IconData icon, String tip, VoidCallback tap) => IconButton.filled(tooltip: tip, onPressed: tap, style: IconButton.styleFrom(backgroundColor: c.primary, foregroundColor: c.onPrimary, minimumSize: const Size(48, 48)), icon: Icon(icon));
    OutlineInputBorder line(BorderSide s) => OutlineInputBorder(borderRadius: BorderRadius.circular(25), borderSide: s);
    return Container(
      decoration: BoxDecoration(color: c.surface, border: Border(top: BorderSide(color: c.outlineVariant))),
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (_reply != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 4, 0),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_reply!.senderId == _me ? 'Kendine yanıt' : '$_name kişisine yanıt', style: t.labelMedium),
                    Text(_reply!.body.isEmpty ? 'Medya' : _reply!.body, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
                  ]),
                ),
                IconButton(tooltip: 'Yanıttan vazgeç', onPressed: () => setState(() => _reply = null), icon: const Icon(Icons.close_rounded)),
              ]),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 10, 8),
            child: at != null
                ? Row(children: [
                    IconButton(tooltip: 'Kaydı sil', onPressed: () => _finishVoice(false), icon: Icon(Icons.delete_outline_rounded, color: c.error)),
                    const Icon(Icons.fiber_manual_record_rounded, color: Palet.live, size: 16),
                    const SizedBox(width: 8),
                    Expanded(child: Text('Kaydediliyor, ${_clock(DateTime.now().difference(at).inSeconds)}', style: t.titleSmall)),
                    round(Icons.arrow_upward_rounded, 'Sesli mesajı gönder', () => _finishVoice(true)),
                  ])
                : Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    IconButton(tooltip: 'Fotoğraf ya da video', onPressed: _attach, icon: const Icon(Icons.image_outlined, size: 27)),
                    Expanded(
                      child: TextField(
                        controller: _text,
                        focusNode: _focus,
                        minLines: 1,
                        maxLines: 5,
                        maxLength: 1900,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(hintText: 'Mesaj yaz', counterText: '', filled: true, fillColor: c.surfaceContainerLow, isDense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13), border: line(BorderSide.none), enabledBorder: line(BorderSide.none), focusedBorder: line(BorderSide(color: c.primary, width: 1.5))),
                      ),
                    ),
                    const SizedBox(width: 8),
                    typing ? round(Icons.arrow_upward_rounded, 'Gönder', _sendText) : round(Icons.mic_none_rounded, 'Sesli mesaj', _record),
                  ]),
          ),
        ]),
      ),
    );
  }
}

String _clock(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

/// Ham sesin başına WAV başlığı koyar; başlıksız dosyayı oynatıcılar açamaz.
Uint8List wavFromPcm(Uint8List pcm, int rate) {
  final h = ByteData(44);
  void s(int at, String v) {
    for (var i = 0; i < v.length; i++) {
      h.setUint8(at + i, v.codeUnitAt(i));
    }
  }

  s(0, 'RIFF');
  h.setUint32(4, 36 + pcm.length, Endian.little);
  s(8, 'WAVEfmt ');
  h
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  s(36, 'data');
  h.setUint32(40, pcm.length, Endian.little);
  return Uint8List.fromList([...h.buffer.asUint8List(), ...pcm]);
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.mine, required this.child, this.quote = false, this.tail = false});
  final bool mine, quote, tail;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    const r = Radius.circular(20), small = Radius.circular(5);
    return Container(
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .76),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: quote ? null : mine ? c.primary : c.surfaceContainerHigh,
        border: quote ? Border.all(color: c.outlineVariant) : null,
        borderRadius: BorderRadius.only(topLeft: r, topRight: r, bottomLeft: !mine && tail ? small : r, bottomRight: mine && tail ? small : r),
      ),
      child: child,
    );
  }
}

class VoiceNote extends StatefulWidget {
  const VoiceNote({super.key, required this.url, required this.ms, required this.color});
  final String url;
  final int ms;
  final Color color;
  @override
  State<VoiceNote> createState() => _VoiceNoteState();
}

class _VoiceNoteState extends State<VoiceNote> {
  static AudioPlayer? _current; // Aynı anda tek ses.
  final _p = AudioPlayer();
  final _subs = <StreamSubscription<Object?>>[];
  Duration _at = Duration.zero;
  bool _on = false;

  @override
  void initState() {
    super.initState();
    _subs.addAll([
      _p.onPositionChanged.listen((d) => mounted ? setState(() => _at = d) : null),
      _p.onPlayerStateChanged.listen((s) => mounted ? setState(() => _on = s == PlayerState.playing) : null),
      _p.onPlayerComplete.listen((_) => mounted ? setState(() => _at = Duration.zero) : null),
    ]);
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    if (_current == _p) _current = null;
    _p.dispose();
    super.dispose();
  }

  Future<void> _tap() async {
    try {
      if (_on) return await _p.pause();
      if (_current != null && _current != _p) await _current!.pause();
      _current = _p;
      _at > Duration.zero ? await _p.resume() : await _p.play(UrlSource(widget.url));
    } catch (_) {
      if (mounted) showMessage(context, 'Ses açılamadı.');
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 190,
        child: Row(children: [
          InkResponse(onTap: _tap, child: Icon(_on ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 34, color: widget.color, semanticLabel: _on ? 'Duraklat' : 'Sesli mesajı oynat')),
          const SizedBox(width: 8),
          Expanded(child: LinearProgressIndicator(value: widget.ms <= 0 ? 0 : (_at.inMilliseconds / widget.ms).clamp(0, 1), color: widget.color, backgroundColor: widget.color.withValues(alpha: .3), borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 10),
          Text(_clock(((_on || _at > Duration.zero ? _at.inMilliseconds : widget.ms) / 1000).round()), style: TextStyle(color: widget.color, fontSize: 14, fontWeight: FontWeight.w600)),
        ]),
      );
}

/// Sohbette paylaşılan gönderi.
class SharedPostCard extends ConsumerWidget {
  const SharedPostCard({super.key, required this.postId});
  final String postId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final post = ref.watch(postByIdProvider(postId));
    final c = Theme.of(context).colorScheme;
    final item = post.valueOrNull;
    final image = item == null ? '' : item.isVideo ? item.coverUrl : item.imageUrl;
    return SizedBox(
      width: 250,
      child: Card(
        child: InkWell(
          onTap: item == null ? null : () => context.push(item.isVideo ? '/reels?post=$postId' : '/post/$postId'),
          child: item == null
              ? Padding(padding: const EdgeInsets.all(18), child: Text(post.isLoading ? 'Gönderi yükleniyor' : 'Bu gönderi artık görünmüyor.', style: Theme.of(context).textTheme.bodyMedium))
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(children: [Avatar(name: item.author, url: item.authorAvatarUrl, size: 30), const SizedBox(width: 8), Expanded(child: Text(item.author, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall))]),
                  ),
                  if (image.isNotEmpty || item.isVideo)
                    AspectRatio(
                      aspectRatio: 1,
                      child: Stack(fit: StackFit.expand, children: [
                        if (image.isEmpty) const ColoredBox(color: Palet.navy) else CachedNetworkImage(imageUrl: image, fit: BoxFit.cover, memCacheWidth: 750, errorWidget: (_, __, ___) => ColoredBox(color: c.surfaceContainerLow)),
                        if (item.isVideo) const Center(child: Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 54)),
                      ]),
                    ),
                  if (cleanPostText(item.body).isNotEmpty) Padding(padding: const EdgeInsets.all(10), child: Text(cleanPostText(item.body), maxLines: 3, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyMedium)),
                ]),
        ),
      ),
    );
  }
}
