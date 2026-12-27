import 'dart:async';

import 'package:flutter/material.dart';
import '../../core/qa/qa_diagnostics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../moderation/sanction_guard.dart';

class CommunityDetailScreen extends ConsumerStatefulWidget {
  const CommunityDetailScreen({super.key, required this.id});
  final String id;

  @override
  ConsumerState<CommunityDetailScreen> createState() => _CommunityDetailState();
}

class _CommunityDetailState extends ConsumerState<CommunityDetailScreen> {
  final _messageController = TextEditingController();
  final _scroll = ScrollController();
  final Map<String, Map<String, dynamic>> _profiles = {};
  bool _sending = false;
  bool _loading = true;
  String _error = '';
  String _replyName = '';
  String _replyPreview = '';
  Map<String, dynamic> _community = const {};
  List<Map<String, dynamic>> _members = const [];
  int _lastMessageCount = 0;

  SupabaseClient get _client => Supabase.instance.client;
  String get _uid => _client.auth.currentUser?.id ?? '';

  bool get _joined => _members.any((m) => m['user_id'].toString() == _uid && m['status'] == 'active');
  bool get _manager => _community['created_by']?.toString() == _uid || _members.any((m) => m['user_id'].toString() == _uid && m['status'] == 'active' && ['owner', 'admin', 'moderator'].contains(m['role']?.toString()));

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    if (mounted) setState(() { _loading = true; _error = ''; });
    try {
      final community = Map<String, dynamic>.from(
        await _client.from('communities').select('id,name,slug,description,sport,team,created_by,is_private,is_hidden,avatar_url,cover_url').eq('id', widget.id).single(),
      );
      final members = List<Map<String, dynamic>>.from(
        await _client.from('community_members').select('community_id,user_id,role,status,created_at').eq('community_id', widget.id).order('created_at'),
      );
      final ids = members.map((e) => e['user_id'].toString()).where((e) => e.isNotEmpty).toSet().toList();
      if (ids.isNotEmpty) {
        final rows = await _client.from('profiles').select('id,display_name,username,avatar_url,bio').inFilter('id', ids);
        _profiles
          ..clear()
          ..addEntries(List<Map<String, dynamic>>.from(rows).map((p) => MapEntry(p['id'].toString(), p)));
      }
      if (!mounted) {
        return;
      }
      setState(() { _community = community; _members = members; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _error = _friendly(e); _loading = false; });
    }
  }

  Stream<List<Map<String, dynamic>>> _messageStream() {
    if (!_joined) {
      return Stream.value(const []);
    }
    return _client
        .from('community_messages')
        .stream(primaryKey: const ['id'])
        .eq('community_id', widget.id)
        .order('created_at', ascending: true)
        .map((rows) => rows.map((e) => Map<String, dynamic>.from(e)).toList());
  }

  Future<Map<String, dynamic>> _profile(String userId) async {
    final cached = _profiles[userId];
    if (cached != null) {
      return cached;
    }
    try {
      final p = await _client.from('profiles').select('id,display_name,username,avatar_url').eq('id', userId).maybeSingle();
      if (p == null) return const {};
      final result = Map<String, dynamic>.from(p);
      _profiles[userId] = result;
      return result;
    } catch (_) {
      return const {};
    }
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty || _uid.isEmpty || _sending || !_joined) {
      return;
    }
    setState(() => _sending = true);
    try {
      await SanctionGuard(_client).ensureCanWrite();
      final body=_replyName.isEmpty?text:'↪ $_replyName: $_replyPreview\n$text';
      await _client.from('community_messages').insert({'community_id': widget.id, 'user_id': _uid, 'body': body});
      _messageController.clear();
      if(mounted)setState((){_replyName='';_replyPreview='';});
      await Future<void>.delayed(const Duration(milliseconds: 80));
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
      }
    } catch (e) {
      if (mounted) _snack('Mesaj gönderilemedi: ${_friendly(e)}', error: true);
    } finally {
      if (mounted) {
        setState(() => _sending = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    QaDiagnostics.markArea('Topluluk Detayı');
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_error.isNotEmpty) {
      return Scaffold(appBar: AppBar(title: const Text('Topluluk')), body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [Text(_error, textAlign: TextAlign.center), const SizedBox(height: 12), FilledButton.icon(onPressed: _reload, icon: const Icon(Icons.refresh), label: const Text('Tekrar dene'))]))));
    }

    final activeCount = _members.where((m) => m['status'] == 'active').length;
    final pendingCount = _members.where((m) => m['status'] == 'pending').length;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text((_community['name'] ?? 'Topluluk').toString(), style: const TextStyle(fontWeight: FontWeight.w900)),
        actions: [
          IconButton(onPressed: _showMembers, icon: const Icon(Icons.group_outlined), tooltip: 'Üyeler'),
          if (_manager) IconButton(onPressed: _editCommunity, icon: const Icon(Icons.edit_outlined), tooltip: 'Topluluğu düzenle'),
          if (_manager) IconButton(onPressed: _showInviteSheet, icon: const Icon(Icons.person_add_alt_1_rounded), tooltip: 'Davet et'),
          if (_manager && pendingCount > 0) Badge(label: Text('$pendingCount'), child: IconButton(onPressed: _showJoinRequests, icon: const Icon(Icons.how_to_reg_rounded), tooltip: 'Katılım istekleri')),
        ],
      ),
      body: Column(children: [
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [cs.primary.withValues(alpha: .22), cs.surfaceContainerHigh, cs.tertiary.withValues(alpha: .08)]),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: cs.primary.withValues(alpha: .22)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              CircleAvatar(radius: 24, backgroundImage: (_community['avatar_url'] ?? '').toString().isEmpty ? null : NetworkImage(_community['avatar_url'].toString()), child: (_community['avatar_url'] ?? '').toString().isEmpty ? Icon(_community['is_private'] == true ? Icons.lock_rounded : Icons.groups_rounded) : null),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('@${_community['slug'] ?? ''} • ${_community['sport'] ?? 'Spor'}', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w900)), Text('$activeCount üye • ${_community['is_private'] == true ? 'Özel' : 'Herkese açık'}', style: Theme.of(context).textTheme.bodySmall)])),
              if (_manager) const Tooltip(message:'Yönetici',child:Icon(Icons.admin_panel_settings_rounded)),
            ]),
            const SizedBox(height: 12),
            Text((_community['description'] ?? 'Tribün sohbeti').toString(), style: const TextStyle(fontSize: 16, height: 1.35)),
          ]),
        ),
        Expanded(
          child: !_joined
              ? _JoinGate(isPrivate: _community['is_private'] == true)
              : StreamBuilder<List<Map<String, dynamic>>>(
                  stream: _messageStream(),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) return Center(child: Text('Sohbet akışı açılamadı: ${_friendly(snapshot.error!)}'));
                    final messages = [...(snapshot.data ?? const <Map<String,dynamic>>[])]
                      ..sort((a,b)=>(a['created_at']??'').toString().compareTo((b['created_at']??'').toString()));
                    if (messages.isEmpty) {
                      return const Center(child: Text('Henüz mesaj yok. Tribünde ilk sözü sen söyle.'));
                    }
                    if(_lastMessageCount!=messages.length){
                      _lastMessageCount=messages.length;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted && _scroll.hasClients) {
                          _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds:180), curve: Curves.easeOut);
                        }
                      });
                    }
                    return ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
                      itemCount: messages.length,
                      itemBuilder: (_, i) {
                        final current=DateTime.tryParse((messages[i]['created_at']??'').toString())?.toLocal();
                        final previous=i==0?null:DateTime.tryParse((messages[i-1]['created_at']??'').toString())?.toLocal();
                        final showDate=current!=null&&(previous==null||current.year!=previous.year||current.month!=previous.month||current.day!=previous.day);
                        return Column(children:[
                          if(showDate)Padding(padding:const EdgeInsets.symmetric(vertical:10),child:Chip(label:Text('${current.day}.${current.month}.${current.year}'))),
                          _messageBubble(messages[i]),
                        ]);
                      },
                    );
                  },
                ),
        ),
        if (_joined)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Column(mainAxisSize:MainAxisSize.min,children:[
                if(_replyName.isNotEmpty)Container(
                  width:double.infinity,
                  margin:const EdgeInsets.only(bottom:7),
                  padding:const EdgeInsets.fromLTRB(12,8,6,8),
                  decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerHigh,borderRadius:BorderRadius.circular(12)),
                  child:Row(children:[const Icon(Icons.reply_rounded,size:18),const SizedBox(width:8),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(_replyName,style:const TextStyle(fontWeight:FontWeight.w900,fontSize:12)),Text(_replyPreview,maxLines:1,overflow:TextOverflow.ellipsis)])),IconButton(visualDensity:VisualDensity.compact,onPressed:()=>setState((){_replyName='';_replyPreview='';}),icon:const Icon(Icons.close_rounded,size:18))]),
                ),
                Row(children: [
                  Expanded(child: TextField(controller: _messageController, minLines: 1, maxLines: 5, textInputAction: TextInputAction.newline, decoration: const InputDecoration(hintText: 'Tribüne mesaj yaz…', prefixIcon: Icon(Icons.forum_outlined)))),
                  const SizedBox(width: 8),
                  IconButton.filled(onPressed: _sending ? null : _sendMessage, icon: _sending ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send_rounded)),
                ]),
              ]),
            ),
          ),
      ]),
    );
  }

  Widget _messageBubble(Map<String, dynamic> message) {
    final uid = (message['user_id'] ?? '').toString();
    final mine = uid == _uid;
    return FutureBuilder<Map<String, dynamic>>(
      future: _profile(uid),
      builder: (context, snap) {
        final p = snap.data ?? _profiles[uid] ?? const {};
        final avatar = (p['avatar_url'] ?? '').toString();
        final name = (p['display_name'] ?? p['username'] ?? 'Üye').toString();
        final created = DateTime.tryParse((message['created_at'] ?? '').toString())?.toLocal();
        return Align(
          alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start, children: [
                if (!mine) ...[CircleAvatar(radius: 16, backgroundImage: avatar.isEmpty ? null : NetworkImage(avatar), child: avatar.isEmpty ? Text(name.isEmpty ? '?' : name[0].toUpperCase()) : null), const SizedBox(width: 8)],
                Flexible(child: GestureDetector(
                  onLongPress: () => _messageMenu(message, mine, name),
                  child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
                  decoration: BoxDecoration(color: mine ? Theme.of(context).colorScheme.primaryContainer : Theme.of(context).colorScheme.surfaceContainerHigh, borderRadius: BorderRadius.only(topLeft: const Radius.circular(17), topRight: const Radius.circular(17), bottomLeft: Radius.circular(mine ? 17 : 5), bottomRight: Radius.circular(mine ? 5 : 17))),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (!mine) Text(name, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                    Text((message['body'] ?? '').toString()),
                    if (created != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text('${created.hour.toString().padLeft(2, '0')}:${created.minute.toString().padLeft(2, '0')}', style: Theme.of(context).textTheme.labelSmall)),
                  ]),
                ),
                )),
              ]),
            ),
          ),
        );
      },
    );
  }

  Future<void> _editCommunity() async {
    if (!_manager) {
      return;
    }
    final name = TextEditingController(text: (_community['name'] ?? '').toString());
    final desc = TextEditingController(text: (_community['description'] ?? '').toString());
    var private = _community['is_private'] == true;
    final save = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(
        builder: (context, setSheet) => SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 18 + MediaQuery.viewInsetsOf(context).bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Topluluğu düzenle', style: TextStyle(fontSize:21,fontWeight:FontWeight.w900)),
                const SizedBox(height:12),
                TextField(controller:name,maxLength:60,decoration:const InputDecoration(labelText:'Topluluk adı')),
                TextField(controller:desc,minLines:3,maxLines:5,maxLength:400,decoration:const InputDecoration(labelText:'Açıklama')),
                SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Özel topluluk'),value:private,onChanged:(v)=>setSheet(()=>private=v)),
                const SizedBox(height:8),
                FilledButton.icon(
                  onPressed: name.text.trim().length < 2 ? null : () => Navigator.pop(sheet,true),
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Kaydet'),
                ),
              ],
            ),
          ),
        ),
      ),
    ) ?? false;
    if (!save) {
      name.dispose(); desc.dispose(); return;
    }
    try {
      await _client.from('communities').update({
        'name': name.text.trim(),
        'description': desc.text.trim(),
        'is_private': private,
      }).eq('id',widget.id);
      await _reload();
      if (mounted) {
        _snack('Topluluk güncellendi.');
      }
    } catch (e) {
      if (mounted) _snack('Topluluk güncellenemedi: ${_friendly(e)}',error:true);
    } finally {
      name.dispose(); desc.dispose();
    }
  }

  Future<void> _messageMenu(Map<String,dynamic> message, bool mine, String authorName) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading:const Icon(Icons.reply_rounded),title:const Text('Yanıtla'),onTap:()=>Navigator.pop(sheet,'reply')),
            if (mine) ListTile(leading:const Icon(Icons.edit_outlined),title:const Text('Mesajı düzenle'),onTap:()=>Navigator.pop(sheet,'edit')),
            if (mine || _manager) ListTile(leading:const Icon(Icons.delete_outline,color:Colors.red),title:const Text('Mesajı sil',style:TextStyle(color:Colors.red)),onTap:()=>Navigator.pop(sheet,'delete')),
          ],
        ),
      ),
    );
    if (action == null || !mounted) {
      return;
    }
    if(action=='reply'){
      final preview=(message['body']??'').toString().replaceAll('\n',' ').trim();
      setState((){_replyName=authorName;_replyPreview=preview.length>70?'${preview.substring(0,70)}…':preview;});
      return;
    }
    try {
      if (action == 'delete' && (mine || _manager)) {
        await _client.from('community_messages').delete().eq('id',message['id']);
        if (mounted) {
          _snack('Mesaj silindi.');
        }
      } else if (action == 'edit' && mine) {
        final controller = TextEditingController(text:(message['body']??'').toString());
        final edited = await showDialog<String>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: const Text('Mesajı düzenle'),
            content: TextField(controller:controller,minLines:2,maxLines:6,autofocus:true),
            actions:[
              TextButton(onPressed:()=>Navigator.pop(dialog),child:const Text('Vazgeç')),
              FilledButton(onPressed:()=>Navigator.pop(dialog,controller.text.trim()),child:const Text('Kaydet')),
            ],
          ),
        );
        controller.dispose();
        if (edited != null && edited.isNotEmpty) {
          await _client.from('community_messages').update({'body':edited}).eq('id',message['id']).eq('user_id',_uid);
          if (mounted) {
            _snack('Mesaj güncellendi.');
          }
        }
      }
    } catch (e) {
      if (mounted) {
        _snack(_friendly(e), error:true);
      }
    }
  }

  void _showMembers() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(child: SizedBox(height: MediaQuery.sizeOf(sheet).height * .65, child: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [const Expanded(child: Text('Üyeler', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900))), Text('${_members.where((e) => e['status'] == 'active').length} aktif')]),
        const SizedBox(height: 10),
        for (final m in _members.where((e) => e['status'] == 'active')) _memberTile(m),
      ]))),
    );
  }

  Widget _memberTile(Map<String, dynamic> m) {
    final p = _profiles[m['user_id'].toString()] ?? const {};
    final a = (p['avatar_url'] ?? '').toString();
    final role = (m['role'] ?? 'member').toString();
    return ListTile(
      leading: CircleAvatar(backgroundImage: a.isEmpty ? null : NetworkImage(a), child: a.isEmpty ? const Icon(Icons.person_outline) : null),
      title: Text((p['display_name'] ?? p['username'] ?? 'Üye').toString(), style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Text('@${p['username'] ?? ''} • $role'),
      trailing: _manager && m['user_id'].toString() != _uid && role != 'owner'
          ? PopupMenuButton<String>(
              onSelected: (v) => _memberAction(m, v),
              itemBuilder: (_) => const [PopupMenuItem(value: 'moderator', child: Text('Moderatör yap')), PopupMenuItem(value: 'member', child: Text('Üye yap')), PopupMenuDivider(), PopupMenuItem(value: 'kick', child: Text('Topluluktan çıkar'))],
            )
          : null,
    );
  }

  Future<void> _memberAction(Map<String, dynamic> m, String action) async {
    try {
      if (action == 'kick') {
        await _client.from('community_members').delete().eq('community_id', widget.id).eq('user_id', m['user_id']);
      } else {
        await _client.from('community_members').update({'role': action}).eq('community_id', widget.id).eq('user_id', m['user_id']);
      }
      await _reload();
      if (mounted) {
        _snack('Üye işlemi uygulandı.');
      }
    } catch (e) {
      if (mounted) {
        _snack(_friendly(e), error: true);
      }
    }
  }

  Future<void> _showInviteSheet() async {
    final q = TextEditingController();
    List<Map<String, dynamic>> results = const [];
    bool busy = false;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(builder: (sheet, setSheet) {
        Future<void> search() async {
          final value = q.text.trim().replaceFirst('@', '');
          if (value.length < 2) {
            return;
          }
          setSheet(() => busy = true);
          try {
            final rows = await _client.from('profiles').select('id,display_name,username,avatar_url').neq('id', _uid).or('username.ilike.%$value%,display_name.ilike.%$value%').limit(30);
            results = List<Map<String, dynamic>>.from(rows).where((p) => !_members.any((m) => m['user_id'].toString() == p['id'].toString() && m['status'] == 'active')).toList();
          } finally {
            setSheet(() => busy = false);
          }
        }
        return SafeArea(child: SizedBox(height: MediaQuery.sizeOf(sheet).height * .72, child: Column(children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Topluluğa davet et', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900)), const SizedBox(height: 4), const Text('Kullanıcı ara ve tek dokunuşla davet gönder.'), const SizedBox(height: 12), TextField(controller: q, onSubmitted: (_) => search(), decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: '@kullanıcı veya isim', suffixIcon: IconButton(onPressed: busy ? null : search, icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.arrow_forward_rounded))))])),
          Expanded(child: results.isEmpty ? const Center(child: Text('Davet etmek için kullanıcı ara.')) : ListView.builder(itemCount: results.length, itemBuilder: (_, i) {final p = results[i], a = (p['avatar_url'] ?? '').toString(); return ListTile(leading: CircleAvatar(backgroundImage: a.isEmpty ? null : NetworkImage(a), child: a.isEmpty ? const Icon(Icons.person_outline) : null), title: Text((p['display_name'] ?? p['username'] ?? 'Kullanıcı').toString(), style: const TextStyle(fontWeight: FontWeight.w800)), subtitle: Text('@${p['username'] ?? ''}'), trailing: FilledButton.tonal(onPressed: () => _inviteUser(sheet, p['id'].toString(), setSheet, results, i), child: const Text('Davet et'))); })),
        ])));
      }),
    );
    q.dispose();
  }

  Future<void> _inviteUser(BuildContext sheet, String userId, StateSetter setSheet, List<Map<String, dynamic>> results, int index) async {
    try {
      await _client.from('community_invites').upsert({'community_id': widget.id, 'inviter_id': _uid, 'invitee_id': userId, 'status': 'pending'}, onConflict: 'community_id,invitee_id');
      try {
        await _client.from('notifications').insert({
          'user_id': userId,
          'actor_id': _uid,
          'type': 'community_invite',
          'message': 'seni bir topluluğa davet etti',
          'is_read': false,
        });
      } catch (_) {}
      setSheet(() => results.removeAt(index));
      if (mounted) {
        _snack('Davet gönderildi.');
      }
    } catch (e) {
      if (mounted) _snack('Davet gönderilemedi: ${_friendly(e)}', error: true);
    }
  }

  Future<void> _showJoinRequests() async {
    final pending = _members.where((m) => m['status'] == 'pending').toList();
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(14), children: [
        const ListTile(title: Text('Katılım istekleri', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900))),
        if (pending.isEmpty) const ListTile(title: Text('Bekleyen istek yok.')),
        for (final m in pending) ListTile(
          leading: const CircleAvatar(child: Icon(Icons.person_outline)),
          title: Text((_profiles[m['user_id'].toString()]?['display_name'] ?? _profiles[m['user_id'].toString()]?['username'] ?? 'Kullanıcı').toString()),
          subtitle: Text('@${_profiles[m['user_id'].toString()]?['username'] ?? ''}'),
          trailing: Wrap(spacing: 6, children: [IconButton.filledTonal(onPressed: () => _resolveRequest(sheet, m['user_id'].toString(), false), icon: const Icon(Icons.close_rounded)), FilledButton(onPressed: () => _resolveRequest(sheet, m['user_id'].toString(), true), child: const Text('Kabul'))]),
        ),
      ])),
    );
  }

  Future<void> _resolveRequest(BuildContext sheet, String userId, bool accept) async {
    try {
      try {
        await _client.rpc('resolve_community_request', params: {'p_community': widget.id, 'p_user': userId, 'p_accept': accept});
      } catch (_) {
        if (accept) {
          await _client.from('community_members').update({'status':'active','role':'member'}).eq('community_id',widget.id).eq('user_id',userId);
        } else {
          await _client.from('community_members').delete().eq('community_id',widget.id).eq('user_id',userId).eq('status','pending');
        }
      }
      if (sheet.mounted) {
        Navigator.pop(sheet);
      }
      await _reload();
      if (mounted) {
        _snack(accept ? 'Üye kabul edildi.' : 'İstek reddedildi.');
      }
    } catch (e) {
      if (mounted) {
        _snack(_friendly(e), error: true);
      }
    }
  }

  String _friendly(Object e) {
    final s = e.toString();
    if (s.contains('permission denied') || s.contains('row-level security') || s.contains('RLS')) {
      return 'Bu işlem için backend yetkisi izin vermiyor. QA Test Merkezi topluluk yetki testini çalıştır.';
    }
    if (s.contains('does not exist')) {
      return 'Gerekli topluluk veri yapısı bulunamadı. QA Test Merkezi raporunu kontrol et.';
    }
    return s.replaceFirst('PostgrestException(message: ', '').split(', code:').first;
  }

  void _snack(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), backgroundColor: error ? Theme.of(context).colorScheme.error : null));
  }
}

class _JoinGate extends StatelessWidget {
  const _JoinGate({required this.isPrivate});
  final bool isPrivate;
  @override Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(isPrivate ? Icons.lock_outline_rounded : Icons.groups_outlined, size: 42), const SizedBox(height: 12), Text(isPrivate ? 'Bu özel topluluğun sohbeti yalnız üyelerine açık.' : 'Sohbete katılmak için önce topluluğa üye ol.', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)), const SizedBox(height: 8), const Text('Topluluklar ekranından katıl veya gelen daveti kabul et.', textAlign: TextAlign.center)])));
}
