import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/bb.dart';
import '../../core/social/share_sheet.dart' show appDownloadUrl;
import '../auth/data/account_switcher.dart';
import '../moderation/sanction_guard.dart';
import 'community_feed.dart' show eventTime;
import 'community_parts.dart';

export 'community_parts.dart';

class CommunityRepository {
  final c = Supabase.instance.client;
  String get uid => c.auth.currentUser?.id ?? '';

  Future<List<Map<String,dynamic>>> list() async {
    final rows = await c.from('communities').select('id,name,slug,description,sport,team,created_by,created_at,is_hidden,is_private,avatar_url,cover_url').order('created_at', ascending:false).limit(100);
    final out = List<Map<String,dynamic>>.from(rows);
    if (out.isEmpty) return out;
    final ids = [for (final x in out) x['id']];
    final (state, mine) = await (
      c.rpc('community_overview', params: {'p_ids': ids}).then((r) => Map<String, dynamic>.from(r as Map)).catchError((_) => <String, dynamic>{}),
      c.from('community_members').select('community_id,role,status').eq('user_id', uid).inFilter('community_id', ids),
    ).wait;
    final me = {for (final m in mine) '${m['community_id']}': m};
    for (final x in out) {
      final s = state['${x['id']}'] as Map? ?? const {};
      x['members_count'] = s['members'] ?? 0;
      x['faces'] = s['faces'];
      x['last'] = s['last'];
      x['event'] = s['event'];
      x['my_role'] = '${me['${x['id']}']?['role'] ?? ''}';
      x['my_status'] = '${me['${x['id']}']?['status'] ?? ''}';
    }
    return out;
  }

  Future<String> create({required String name,required String slug,required String description,required String sport,required bool isPrivate,required bool hidden}) async {
    if(uid.isEmpty) {
      throw Exception('Oturum bulunamadı.');
    }
    return '${await c.rpc('create_community_safe', params: {'p_name': name, 'p_slug': slug, 'p_description': description, 'p_sport': sport, 'p_is_private': isPrivate, 'p_is_hidden': hidden})}';
  }

  Future<void> join(Map<String,dynamic> x) async {
    final private=x['is_private']==true;
    await c.from('community_members').upsert({'community_id':x['id'],'user_id':uid,'role':'member','status':private?'pending':'active'},onConflict:'community_id,user_id');
  }
  Future<void> leave(String id)async{await c.from('community_members').delete().eq('community_id',id).eq('user_id',uid);}
  Future<void> delete(String id)async{await c.from('communities').delete().eq('id',id);}

  Future<void> shareText(String communityId, String body) async {
    final text = body.trim();
    if (uid.isEmpty) {
      throw Exception('Oturum bulunamadı.');
    }
    if (communityId.trim().isEmpty || text.isEmpty) {
      throw Exception('Topluluk veya paylaşım metni boş.');
    }
    await SanctionGuard(c).ensureCanWrite();

    final community = await c.from('communities').select('id,created_by').eq('id', communityId).maybeSingle();
    if (community == null) {
      throw Exception('Topluluk bulunamadı.');
    }
    final owner = (community['created_by'] ?? '').toString() == uid;
    if (!owner) {
      final membership = await c
          .from('community_members')
          .select('status')
          .eq('community_id', communityId)
          .eq('user_id', uid)
          .maybeSingle();
      if ((membership?['status'] ?? '').toString() != 'active') {
        throw Exception('Bu toplulukta paylaşım yapmak için aktif üye olmalısın.');
      }
    }

    await c.from('community_messages').insert({
      'community_id': communityId,
      'user_id': uid,
      'body': text,
    });
  }

  Future<List<Map<String,dynamic>>> incomingInvites() async {
    if (uid.isEmpty) {
      return const [];
    }
    final rows = List<Map<String, dynamic>>.from(
      await c.from('community_invites').select('id,community_id,inviter_id,status,created_at').eq('invitee_id', uid).eq('status', 'pending').order('created_at', ascending: false),
    );
    if (rows.isEmpty) {
      return rows;
    }
    final communityIds=rows.map((e)=>e['community_id'].toString()).toSet().toList();
    final inviterIds=rows.map((e)=>e['inviter_id'].toString()).toSet().toList();
    final cr=await c.from('communities').select('id,name,slug,avatar_url,is_private').inFilter('id',communityIds);
    final pr=await c.from('profiles').select('id,display_name,username,avatar_url').inFilter('id',inviterIds);
    final communities = {for (final x in List<Map<String, dynamic>>.from(cr)) x['id'].toString(): x};
    final profiles = {for (final x in List<Map<String, dynamic>>.from(pr)) x['id'].toString(): x};
    for(final x in rows){x['community']=communities[x['community_id'].toString()]??const <String,dynamic>{};x['inviter']=profiles[x['inviter_id'].toString()]??const <String,dynamic>{};}
    return rows;
  }
  Future<void> acceptInvite(String id)async{await c.rpc('accept_community_invite',params:{'p_invite':id});}
  Future<void> declineInvite(String id)async{await c.rpc('decline_community_invite',params:{'p_invite':id});}
}
final communityRepositoryProvider=Provider((ref)=>CommunityRepository());
final communitiesProvider=FutureProvider<List<Map<String,dynamic>>>((ref){ref.watch(authScopeProvider);return ref.read(communityRepositoryProvider).list();});
final communityInvitesProvider=FutureProvider<List<Map<String,dynamic>>>((ref){ref.watch(authScopeProvider);return ref.read(communityRepositoryProvider).incomingInvites();});


const communitySports = ['Genel', 'Futbol', 'Basketbol', 'Voleybol', 'Beyzbol', 'Tenis', 'Koşu ve atletizm', 'Yüzme', 'Bisiklet', 'Fitness', 'Dövüş sporları', 'Motor sporları', 'E-spor', 'Diğer'];

class CommunitiesScreen extends ConsumerStatefulWidget {
  const CommunitiesScreen({super.key});
  @override
  ConsumerState<CommunitiesScreen> createState() => _CommunitiesState();
}

class _CommunitiesState extends ConsumerState<CommunitiesScreen> {
  String _q = '', _sport = '';
  final _busy = <String>{};

  Future<void> _run(String id, Future<void> Function() job, [String done = '']) async {
    if (!_busy.add(id)) return;
    setState(() {});
    try {
      await job();
      if (mounted && done.isNotEmpty) showMessage(context, done);
    } catch (_) {
      if (mounted) showMessage(context, 'İşlem tamamlanamadı. Bağlantını kontrol et.');
    }
    ref.invalidate(communitiesProvider);
    ref.invalidate(communityInvitesProvider);
    if (mounted) setState(() => _busy.remove(id));
  }

  Future<void> _create() async {
    final id = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const _CreateCommunity()));
    if (id == null || id.isEmpty) return;
    ref.invalidate(communitiesProvider);
    if (mounted) context.push('/communities/$id');
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.read(communityRepositoryProvider);
    final invites = ref.watch(communityInvitesProvider).valueOrNull ?? const <Map<String, dynamic>>[];
    return Scaffold(
      appBar: PageHeader(title: 'Topluluklar', actions: [IconButton(tooltip: 'Topluluk kur', onPressed: _create, icon: const Icon(Icons.add_rounded, size: 28))]),
      body: ref.watch(communitiesProvider).when(
            skipLoadingOnReload: true,
            skipLoadingOnRefresh: true,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, __) => EmptyNote(text: 'Topluluklar yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(communitiesProvider)),
            data: (all) {
              bool joined(Map<String, dynamic> x) => x['my_status'] == 'active' || x['created_by'] == repo.uid;
              final q = _q.toLowerCase();
              final list = [for (final x in all) if (q.isEmpty || '${x['name']} ${x['slug']} ${x['sport']}'.toLowerCase().contains(q)) if (_sport.isEmpty || x['sport'] == _sport) x]
                ..sort((a, b) => (b['members_count'] as num).compareTo(a['members_count'] as num));
              final mine = [for (final x in list) if (joined(x)) x], other = [for (final x in list) if (!joined(x)) x];
              return RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(communitiesProvider);
                  ref.invalidate(communityInvitesProvider);
                },
                child: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                    child: TextField(textInputAction: TextInputAction.search, decoration: const InputDecoration(hintText: 'Topluluk ya da spor ara', prefixIcon: Icon(Icons.search_rounded)), onChanged: (v) => setState(() => _q = v.trim())),
                  ),
                  if (all.length > 3)
                    SizedBox(
                      height: 60,
                      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(12, 10, 12, 2), children: [
                        for (final s in ['', ...{for (final x in all) '${x['sport'] ?? 'Genel'}'}])
                          Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: ChoiceChip(label: Text(s.isEmpty ? 'Hepsi' : s), selected: _sport == s, labelStyle: TextStyle(color: _sport == s ? Theme.of(context).colorScheme.onPrimary : null), onSelected: (_) => setState(() => _sport = s))),
                      ]),
                    ),
                  if (invites.isNotEmpty) const SectionTitle('Davetlerin'),
                  for (final i in invites) _invite(i, repo),
                  if (mine.isNotEmpty) const SectionTitle('Toplulukların'),
                  for (final x in mine) _tile(x),
                  if (other.isNotEmpty) const SectionTitle('Katılabileceklerin'),
                  for (final x in other) _card(x, join: () => _run('${x['id']}', () => repo.join(x), x['is_private'] == true ? 'Katılma isteğin gönderildi.' : '${x['name']} topluluğuna katıldın.')),
                  if (list.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 60),
                      child: q.isNotEmpty ? const EmptyNote(text: 'Bu adda bir topluluk yok.') : EmptyNote(title: 'İlk topluluğu sen kur', text: 'Takımını, kulübünü ya da antrenman grubunu bir araya getir.', action: 'Topluluk kur', onAction: _create),
                    ),
                ]),
              );
            },
          ),
    );
  }

  /// Son mesaj, yoksa yaklaşan etkinlik, o da yoksa üye sayısı.
  static String _line(Map<String, dynamic> x) {
    final last = x['last'] as Map?, event = x['event'] as Map?;
    final at = DateTime.tryParse('${event?['at']}')?.toLocal();
    if (at != null && at.difference(DateTime.now()).inHours < 72) return '${eventTime(at)}: ${event!['body']}';
    if (last == null) return '${x['sport'] ?? 'Genel'}, ${x['members_count']} üye';
    final raw = '${last['body']}', body = raw.startsWith('↪ ') && raw.contains('\n') ? raw.substring(raw.indexOf('\n') + 1) : raw;
    return '${last['mine'] == true ? 'Sen' : '${last['by']}'.split(' ').first}: ${body.replaceAll('\n', ' ')}';
  }

  Widget _card(Map<String, dynamic> x, {required VoidCallback join}) {
    final private = x['is_private'] == true, waiting = x['my_status'] == 'pending', c = Theme.of(context).colorScheme, t = Theme.of(context).textTheme, about = '${x['description'] ?? ''}'.trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Material(
        color: c.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: c.outlineVariant)),
        child: InkWell(
          onTap: () => context.push('/communities/${x['id']}').then((_) => ref.invalidate(communitiesProvider)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CommunityCover(name: '${x['name']}', sport: '${x['sport'] ?? ''}', url: '${x['cover_url'] ?? ''}', height: 96),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [Expanded(child: Text('${x['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleLarge)), if (private) const Icon(Icons.lock_outline_rounded, size: 19, semanticLabel: 'Özel')]),
                if (about.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(about, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodyMedium)),
                const SizedBox(height: 12),
                Row(children: [
                  FaceStack([for (final f in (x['faces'] as List?) ?? const []) (name: '${f['name']}', url: '${f['avatar'] ?? ''}')]),
                  const SizedBox(width: 8),
                  Expanded(child: Text('${x['members_count']} üye', style: t.titleSmall)),
                  if (waiting) const Text('İstek gitti', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)) else FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(0, 42), padding: const EdgeInsets.symmetric(horizontal: 20)), onPressed: _busy.contains('${x['id']}') ? null : join, child: Text(private ? 'İste' : 'Katıl')),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _tile(Map<String, dynamic> x) {
    final private = x['is_private'] == true;
    return ListTile(
      minTileHeight: 76,
      leading: Avatar(name: '${x['name']}', url: '${x['avatar_url'] ?? ''}', size: 52),
      title: Row(children: [Flexible(child: Text('${x['name']}', maxLines: 1, overflow: TextOverflow.ellipsis)), if (private) const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.lock_outline_rounded, size: 17, semanticLabel: 'Özel'))]),
      subtitle: Text(_line(x), maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => context.push('/communities/${x['id']}').then((_) => ref.invalidate(communitiesProvider)),
    );
  }

  Widget _invite(Map<String, dynamic> x, CommunityRepository repo) {
    final c = x['community'] is Map ? x['community'] as Map : const {}, p = x['inviter'] is Map ? x['inviter'] as Map : const {};
    final id = '${x['id']}', who = '${p['display_name'] ?? p['username'] ?? 'Biri'}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(children: [
        Row(children: [
          Avatar(name: '${c['name'] ?? 'T'}', url: '${c['avatar_url'] ?? ''}', size: 48),
          const SizedBox(width: 14),
          Expanded(child: Text.rich(TextSpan(children: [TextSpan(text: who, style: const TextStyle(fontWeight: FontWeight.w700)), const TextSpan(text: ' seni '), TextSpan(text: '${c['name'] ?? 'bir topluluğa'}', style: const TextStyle(fontWeight: FontWeight.w700)), const TextSpan(text: ' topluluğuna çağırıyor')]), style: Theme.of(context).textTheme.bodyLarge)),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: _busy.contains(id) ? null : () => _run(id, () => repo.declineInvite(id)), child: const Text('Geri çevir'))),
          const SizedBox(width: 10),
          Expanded(child: FilledButton(onPressed: _busy.contains(id) ? null : () => _run(id, () => repo.acceptInvite(id), 'Topluluğa katıldın.'), child: const Text('Katıl'))),
        ]),
      ]),
    );
  }
}

class _CreateCommunity extends ConsumerStatefulWidget {
  const _CreateCommunity();
  @override
  ConsumerState<_CreateCommunity> createState() => _CreateState();
}

class _CreateState extends ConsumerState<_CreateCommunity> {
  final _name = TextEditingController(), _about = TextEditingController();
  String _sport = communitySports.first;
  bool _private = false, _hidden = false, _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _about.dispose();
    super.dispose();
  }

  static String slugOf(String name) {
    const tr = {'ç': 'c', 'ğ': 'g', 'ı': 'i', 'ö': 'o', 'ş': 's', 'ü': 'u', 'â': 'a', 'î': 'i'};
    final s = name.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase().split('').map((x) => tr[x] ?? x).join();
    return s.replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.length < 3) return showMessage(context, 'Topluluk adı en az 3 harf olmalı.');
    setState(() => _busy = true);
    try {
      final slug = '${slugOf(name)}-${DateTime.now().millisecondsSinceEpoch.toRadixString(36).substring(4)}';
      final id = await ref.read(communityRepositoryProvider).create(name: name, slug: slug, description: _about.text.trim(), sport: _sport, isPrivate: _private, hidden: _private && _hidden);
      if (mounted) Navigator.pop(context, id);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, 'Topluluk kurulamadı. Bağlantını kontrol edip tekrar dene.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: PageHeader(title: 'Topluluk kur', close: true, actions: [TextButton(onPressed: _busy ? null : _save, child: const Text('Kur'))]),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 28), children: [
          TextField(controller: _name, maxLength: 60, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Adı', counterText: '')),
          const SizedBox(height: 14),
          TextField(controller: _about, minLines: 3, maxLines: 6, maxLength: 400, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(hintText: 'Kimler için, ne konuşulur?')),
          const SectionTitle('Spor', padding: EdgeInsets.fromLTRB(0, 14, 0, 10)),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final s in communitySports) ChoiceChip(label: Text(s), selected: s == _sport, onSelected: (_) => setState(() => _sport = s))]),
          const SizedBox(height: 16),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Özel topluluk'), subtitle: const Text('Katılmak isteyenleri sen onaylarsın.'), value: _private, onChanged: (v) => setState(() => _private = v)),
          if (_private) SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Listede gösterme'), subtitle: const Text('Yalnızca davet ettiklerin bulabilir.'), value: _hidden, onChanged: (v) => setState(() => _hidden = v)),
        ]),
      );
}

String communityLink(String id, String name) => '$name topluluğuna katıl: baseball://community/$id\nUygulamayı indir: $appDownloadUrl';
