import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:go_router/go_router.dart';
import '../moderation/sanction_guard.dart';

class CommunityRepository {
  final c = Supabase.instance.client;
  String get uid => c.auth.currentUser?.id ?? '';

  Future<List<Map<String,dynamic>>> list() async {
    final rows = await c.from('communities').select('id,name,slug,description,sport,team,created_by,created_at,is_hidden,is_private,avatar_url,cover_url').order('created_at', ascending:false).limit(100);
    final out = List<Map<String,dynamic>>.from(rows);
    final creatorIds = out.map((x) => x['created_by']?.toString() ?? '').where((x) => x.isNotEmpty).toSet().toList();
    final creatorRows = creatorIds.isEmpty ? const <dynamic>[] : await c.from('profiles').select('id,display_name,username,avatar_url').inFilter('id', creatorIds);
    final creators = {for (final p in creatorRows) p['id'].toString(): Map<String,dynamic>.from(p)};
    for (final x in out) {
      try {
        final members = await c.from('community_members').select('user_id,role,status').eq('community_id',x['id']);
        final memberList = members.cast<Map<String, dynamic>>();
        x['members_count']=memberList.where((m)=>m['status']=='active').length;
        final mine=memberList.where((m)=>m['user_id']==uid).toList();
        x['my_role']=mine.isEmpty?'':(mine.first['role']??'member').toString();
        x['my_status']=mine.isEmpty?'':(mine.first['status']??'').toString();
        final creator=creators[x['created_by']?.toString()] ?? const <String,dynamic>{};
        x['creator_name']=(creator['display_name']??creator['username']??'BASEBALL kullanıcısı').toString();
      } catch (_) { x['members_count']=0; x['my_role']=''; x['my_status']=''; }
    }
    return out;
  }

  Future<void> create({required String name,required String slug,required String description,required String sport,required bool isPrivate,required bool hidden}) async {
    if(uid.isEmpty) {
      throw Exception('Oturum bulunamadı.');
    }
    try {
      await c.rpc('create_community_safe', params:{'p_name':name,'p_slug':slug,'p_description':description,'p_sport':sport,'p_is_private':isPrivate,'p_is_hidden':hidden});
    } catch (_) {
      final row=await c.from('communities').insert({'name':name,'slug':slug,'description':description,'sport':sport,'created_by':uid,'is_private':isPrivate,'is_hidden':hidden}).select('id').single();
      await c.from('community_members').upsert({'community_id':row['id'],'user_id':uid,'role':'owner','status':'active'},onConflict:'community_id,user_id');
    }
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
final communitiesProvider=FutureProvider<List<Map<String,dynamic>>>((ref)=>ref.read(communityRepositoryProvider).list());
final communityInvitesProvider=FutureProvider<List<Map<String,dynamic>>>((ref)=>ref.read(communityRepositoryProvider).incomingInvites());

class CommunitiesScreen extends ConsumerStatefulWidget{const CommunitiesScreen({super.key});@override ConsumerState<CommunitiesScreen> createState()=>_CommunitiesState();}
class _CommunitiesState extends ConsumerState<CommunitiesScreen>{String q='';
 @override
 Widget build(BuildContext context) {
   final data = ref.watch(communitiesProvider);
   final width = MediaQuery.sizeOf(context).width;
   final cols = width > 1150 ? 3 : width > 720 ? 2 : 1;

   return Scaffold(
     appBar: AppBar(
       title: const Text('Topluluklar', style: TextStyle(fontWeight: FontWeight.w900)),
       actions: [
         Consumer(builder:(context,rr,_){
           final invites=rr.watch(communityInvitesProvider);
           final count=invites.valueOrNull?.length??0;
           return Badge(isLabelVisible:count>0,label:Text('$count'),child:IconButton(tooltip:'Davetler',onPressed:()=>_invites(context),icon:const Icon(Icons.mark_email_unread_outlined)));
         }),
         FilledButton.icon(
           onPressed: () => _create(context),
           icon: const Icon(Icons.add_rounded),
           label: const Text('Topluluk kur'),
         ),
         const SizedBox(width: 12),
       ],
     ),
     body: RefreshIndicator(
       onRefresh: () async { ref.invalidate(communitiesProvider); },
       child: CustomScrollView(
         slivers: [
           SliverToBoxAdapter(
             child: Padding(
               padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
               child: Container(
                 padding: const EdgeInsets.all(22),
                 decoration: BoxDecoration(
                   gradient: LinearGradient(colors: [Theme.of(context).colorScheme.primary.withValues(alpha: .18), Theme.of(context).colorScheme.tertiary.withValues(alpha: .06)]),
                   borderRadius: BorderRadius.circular(26),
                   border: Border.all(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: .72)),
                 ),
                 child: Column(
                   crossAxisAlignment: CrossAxisAlignment.start,
                   children: [
                     const Text('Kendi tribününü kur.', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900)),
                     const SizedBox(height: 6),
                     const Text('Açık veya özel topluluk kur; üyeleri ve tartışmaları yönet.'),
                     const SizedBox(height: 16),
                     TextField(
                       onChanged: (v) => setState(() => q = v),
                       decoration: const InputDecoration(
                         prefixIcon: Icon(Icons.search_rounded),
                         hintText: 'Topluluk, spor veya @kısa ad ara…',
                       ),
                     ),
                   ],
                 ),
               ),
             ),
           ),
           ...data.when<List<Widget>>(
             loading: () => const [
               SliverFillRemaining(child: Center(child: CircularProgressIndicator())),
             ],
             error: (e, _) => [
               SliverFillRemaining(child: Center(child: Text('Topluluklar yüklenemedi: $e'))),
             ],
             data: (all) {
               final query = q.trim().toLowerCase();
               final items = all.where((x) {
                 final search = '${x['name']} ${x['slug']} ${x['sport']}'.toLowerCase();
                 return query.isEmpty || search.contains(query);
               }).toList();

               if (items.isEmpty) {
                 return const [
                   SliverFillRemaining(
                     child: Center(child: Text('Henüz topluluk yok. İlk topluluğu sen kur.')),
                   ),
                 ];
               }

               return [
                 SliverPadding(
                   padding: const EdgeInsets.all(18),
                   sliver: SliverGrid.builder(
                     gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                       crossAxisCount: cols,
                       crossAxisSpacing: 12,
                       mainAxisSpacing: 12,
                       mainAxisExtent: 210,
                     ),
                     itemCount: items.length,
                     itemBuilder: (_, i) => _CommunityCard(
                       x: items[i],
                       refresh: () => ref.invalidate(communitiesProvider),
                     ),
                   ),
                 ),
               ];
             },
           ),
         ],
       ),
     ),
   );
 }

 Future<void> _invites(BuildContext context) async {
   await showModalBottomSheet<void>(context:context,isScrollControlled:true,showDragHandle:true,builder:(sheet)=>Consumer(builder:(context,rr,_){
     final data=rr.watch(communityInvitesProvider);
     return SafeArea(child:SizedBox(height:MediaQuery.sizeOf(sheet).height*.65,child:data.when(loading:()=>const Center(child:CircularProgressIndicator()),error:(e,_)=>Center(child:Text('Davetler yüklenemedi: $e')),data:(items)=>items.isEmpty?const Center(child:Text('Bekleyen topluluk davetin yok.')):ListView.separated(padding:const EdgeInsets.all(14),itemCount:items.length,separatorBuilder:(_,__)=>const SizedBox(height:8),itemBuilder:(_,i){
       final x=items[i],community=(x['community'] as Map?)??const{},inviter=(x['inviter'] as Map?)??const{},avatar=(community['avatar_url']??'').toString();
       return Card(
         child: ListTile(
           leading: CircleAvatar(
             backgroundImage: avatar.isEmpty ? null : NetworkImage(avatar),
             child: avatar.isEmpty ? const Icon(Icons.groups_outlined) : null,
           ),
           title: Text(
             (community['name'] ?? 'Topluluk').toString(),
             style: const TextStyle(fontWeight: FontWeight.w900),
           ),
           subtitle: Text(
             '${(inviter['display_name'] ?? inviter['username'] ?? 'Bir kullanıcı')} seni davet etti.',
           ),
           trailing: Wrap(
             spacing: 6,
             children: [
               IconButton.filledTonal(
                 tooltip: 'Reddet',
                 onPressed: () async {
                   await rr.read(communityRepositoryProvider).declineInvite(x['id'].toString());
                   rr.invalidate(communityInvitesProvider);
                 },
                 icon: const Icon(Icons.close_rounded),
               ),
               FilledButton(
                 onPressed: () async {
                   await rr.read(communityRepositoryProvider).acceptInvite(x['id'].toString());
                   rr.invalidate(communityInvitesProvider);
                   rr.invalidate(communitiesProvider);
                   if (sheet.mounted) {
                     Navigator.pop(sheet);
                   }
                   if (context.mounted) context.push('/communities/${x['community_id']}');
                 },
                 child: const Text('Kabul'),
               ),
             ],
           ),
         ),
       );
     }))));
   }));
 }

 Future<void> _create(BuildContext context) async {
   final name = TextEditingController();
   final slug = TextEditingController();
   final desc = TextEditingController();
   String sport = 'Futbol';
   bool priv = false;
   bool hidden = false;
   try {
     final ok = await showDialog<bool>(
       context: context,
       builder: (dialog) => StatefulBuilder(
         builder: (dialog, setDialogState) => AlertDialog(
           title: const Text('Yeni topluluk'),
           content: SizedBox(
             width: 520,
             child: SingleChildScrollView(
               child: Column(
                 mainAxisSize: MainAxisSize.min,
                 children: [
                   TextField(controller: name, decoration: const InputDecoration(labelText: 'Topluluk adı', prefixIcon: Icon(Icons.groups_rounded))),
                   const SizedBox(height: 10),
                   TextField(controller: slug, decoration: const InputDecoration(labelText: 'Kısa ad', prefixText: '@', hintText: 'ornek-tribun')),
                   const SizedBox(height: 10),
                   TextField(controller: desc, minLines: 3, maxLines: 5, decoration: const InputDecoration(labelText: 'Açıklama')),
                   const SizedBox(height: 10),
                   DropdownButtonFormField<String>(
                     initialValue: sport,
                     items: ['Futbol','Basketbol','Voleybol','F1','Tenis','Baseball','E-Spor','Fitness & Bodybuilding','Dövüş Sporları','UFC / MMA','Kick Boks','Motor Sporları','Ralli / WRC','Motocross','Olimpiyatlar','Bilardo','Golf','Yüzme','Atletizm','Bisiklet','Spor Anime & Manga','Genel']
                         .map((item) => DropdownMenuItem(value: item, child: Text(item)))
                         .toList(),
                     onChanged: (value) => setDialogState(() => sport = value ?? sport),
                     decoration: const InputDecoration(labelText: 'Kategori'),
                   ),
                   SwitchListTile(
                     contentPadding: EdgeInsets.zero,
                     value: priv,
                     onChanged: (value) => setDialogState(() => priv = value),
                     title: const Text('Özel topluluk'),
                     subtitle: const Text('Katılım yönetici onayı ister.'),
                   ),
                   SwitchListTile(
                     contentPadding: EdgeInsets.zero,
                     value: hidden,
                     onChanged: priv ? (value) => setDialogState(() => hidden = value) : null,
                     title: const Text('Keşfette gizle'),
                     subtitle: const Text('Özel topluluğu yalnız üyeler/kurucu görür.'),
                   ),
                 ],
               ),
             ),
           ),
           actions: [
             TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Vazgeç')),
             FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Topluluğu kur')),
           ],
         ),
       ),
     );
     if (ok != true || !context.mounted) {
       return;
     }
     final cleanName = name.text.trim();
     if (cleanName.length < 3) {
       ScaffoldMessenger.of(context).showSnackBar(
         const SnackBar(content: Text('Topluluk adı en az 3 karakter olmalı.')),
       );
       return;
     }
     final cleanSlug = (slug.text.trim().isEmpty ? cleanName : slug.text)
         .toLowerCase()
         .replaceAll(RegExp(r'[^a-z0-9çğıöşü]+'), '-')
         .replaceAll(RegExp(r'^-|-$'), '');
     try {
       await ref.read(communityRepositoryProvider).create(
         name: cleanName,
         slug: cleanSlug,
         description: desc.text.trim(),
         sport: sport,
         isPrivate: priv,
         hidden: hidden,
       );
       ref.invalidate(communitiesProvider);
     } catch (e) {
       if (context.mounted) {
         ScaffoldMessenger.of(context).showSnackBar(
           SnackBar(content: Text('Topluluk oluşturulamadı: $e')),
         );
       }
     }
   } finally {
     name.dispose();
     slug.dispose();
     desc.dispose();
   }
 }
}
class _CommunityCard extends ConsumerWidget{const _CommunityCard({required this.x,required this.refresh});final Map<String,dynamic>x;final VoidCallback refresh;@override Widget build(BuildContext context,WidgetRef ref){final repo=ref.read(communityRepositoryProvider),owner=x['created_by']==repo.uid,joined=(x['my_status']??'')=='active',pending=(x['my_status']??'')=='pending',private=x['is_private']==true;return Card(clipBehavior:Clip.antiAlias,child:InkWell(onTap:()=>context.push('/communities/${x['id']}'),child:Padding(padding:const EdgeInsets.all(17),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[CircleAvatar(radius:25,backgroundImage:(x['avatar_url']??'').toString().isEmpty?null:NetworkImage((x['avatar_url']??'').toString()),child:(x['avatar_url']??'').toString().isEmpty?Icon(private?Icons.lock_rounded:Icons.groups_rounded):null),const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text((x['name']??'Topluluk').toString(),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w900,fontSize:17)),Text('@${x['slug']} • ${x['sport']}',style:Theme.of(context).textTheme.bodySmall),Text('Kurucu: ${x['creator_name']??'—'}',maxLines:1,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.labelSmall)])),if(owner)PopupMenuButton<String>(onSelected:(v)async{if(v=='delete'){await repo.delete(x['id'].toString());refresh();}},itemBuilder:(_)=>const[PopupMenuItem(value:'delete',child:Text('Topluluğu sil'))])]),const SizedBox(height:12),Text((x['description']??'').toString().isEmpty?'İlk tartışmayı başlat.':x['description'],maxLines:2,overflow:TextOverflow.ellipsis),const Spacer(),Row(children:[Icon(private?Icons.lock_outline:Icons.public,size:16),const SizedBox(width:5),Text(private?'Özel':'Herkese açık'),const SizedBox(width:10),const Icon(Icons.people_outline,size:16),const SizedBox(width:4),Text('${x['members_count']??0}'),const Spacer(),if(owner)const Chip(label:Text('KURUCU'))else if(pending)const Chip(avatar:Icon(Icons.schedule_rounded,size:16),label:Text('İSTEK GÖNDERİLDİ'))else if(joined)OutlinedButton(onPressed:()async{await repo.leave(x['id'].toString());refresh();},child:const Text('Ayrıl'))else FilledButton.tonal(onPressed:()async{await repo.join(x);refresh();if(context.mounted&&private)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Katılım isteğin gönderildi.')));},child:Text(private?'Katılım iste':'Katıl'))])]))));}}
