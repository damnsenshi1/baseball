import 'dart:typed_data';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart';
import '../core/media/post_media_view.dart';
import '../features/profile/data/profile_repository.dart';
import '../features/social/data/messages_repository.dart';

class MessagesScreen extends ConsumerStatefulWidget {
  const MessagesScreen({super.key});
  @override ConsumerState<MessagesScreen> createState()=>_MessagesState();
}
class _MessagesState extends ConsumerState<MessagesScreen>{
  List<ConversationPreview> items=[]; Set<String> archived={}; bool loading=true,showArchived=false; String? error; String query=''; StreamSubscription? sub;
  @override void initState(){super.initState();load();sub=ref.read(messagesRepositoryProvider).watchMyMessages().listen((_)=>load(silent:true),onError:(e)=>debugPrint('DM realtime: $e'));}
  @override void dispose(){sub?.cancel();super.dispose();}
  Future<void> load({bool silent=false})async{
    if(!silent&&mounted)setState((){loading=true;error=null;});
    try{
      final r=ref.read(messagesRepositoryProvider);
      final x=await r.conversations();
      final a=await ref.refresh(archivedConversationsProvider.future);
      if(mounted)setState((){items=x;archived=a;loading=false;error=null;});
    }
    catch(e){if(mounted)setState((){loading=false;error=e.toString();});}
  }
  String time(DateTime? d){if(d==null)return'';final x=DateTime.now().difference(d.toLocal());if(x.inMinutes<1)return'şimdi';if(x.inHours<1)return'${x.inMinutes} dk';if(x.inDays<1)return'${x.inHours} sa';if(x.inDays<7)return'${x.inDays} gün';return'${d.day}.${d.month}';}
  Future<void> _longPress(ConversationPreview m)async{
    final isArchived=archived.contains(m.userId);
    final action=await showModalBottomSheet<String>(context:context,showDragHandle:true,builder:(x)=>SafeArea(child:Column(mainAxisSize:MainAxisSize.min,children:[
      Padding(padding:const EdgeInsets.fromLTRB(18,4,18,8),child:Row(children:[CircleAvatar(radius:21,backgroundImage:m.avatarUrl.isEmpty?null:NetworkImage(m.avatarUrl),child:m.avatarUrl.isEmpty?Text(m.displayName.isEmpty?'?':m.displayName[0].toUpperCase()):null),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(m.displayName,style:const TextStyle(fontWeight:FontWeight.w900)),if(m.username.isNotEmpty)Text('@${m.username}',style:Theme.of(x).textTheme.bodySmall)]))])),
      ListTile(leading:Icon(isArchived?Icons.unarchive_outlined:Icons.archive_outlined),title:Text(isArchived?'Arşivden çıkar':'Arşivle'),subtitle:const Text('Sohbeti silmeden ana gelen kutusundan kaldır.'),onTap:()=>Navigator.pop(x,'archive')),
      ListTile(leading:const Icon(Icons.person_outline),title:const Text('Profili gör'),onTap:()=>Navigator.pop(x,'profile')),
      const Divider(height:1),
      ListTile(leading:const Icon(Icons.delete_sweep_outlined,color:Colors.redAccent),title:const Text('Sohbeti sil',style:TextStyle(color:Colors.redAccent,fontWeight:FontWeight.w700)),subtitle:const Text('Geçmişi senin görünümünden temizler. Yeni mesaj gelirse sohbet sıfırdan açılır.'),onTap:()=>Navigator.pop(x,'delete')),
    ])));
    final r=ref.read(messagesRepositoryProvider);
    if(action=='archive'){await r.setArchived(m.userId,!isArchived);await load(silent:true);}
    else if(action=='profile'&&mounted){context.push('/user/${m.userId}');}
    else if(action=='delete'&&mounted){
      final ok=await showDialog<bool>(context:context,builder:(d)=>AlertDialog(title:const Text('Sohbet silinsin mi?'),content:Text('${m.displayName} ile olan eski mesajlar senin görünümünden temizlenecek. Yeni mesaj gelirse sohbet boş geçmişle yeniden açılır.'),actions:[TextButton(onPressed:()=>Navigator.pop(d,false),child:const Text('Vazgeç')),FilledButton(onPressed:()=>Navigator.pop(d,true),child:const Text('Sil'))]));
      if(ok==true){await r.hideConversation(m.userId);await load(silent:true);}
    }
  }
  @override Widget build(BuildContext c){
    final q=query.trim().toLowerCase();
    final visible=items.where((m){
      final inArchive=archived.contains(m.userId);
      if(inArchive!=showArchived) {
        return false;
      }
      if(q.isEmpty) {
        return true;
      }
      return m.displayName.toLowerCase().contains(q)||m.username.toLowerCase().contains(q)||m.lastMessage.toLowerCase().contains(q);
    }).toList();
    final archivedCount=items.where((m)=>archived.contains(m.userId)).length;
    return Scaffold(
    appBar:AppBar(title:Text(showArchived?'Arşiv':'Mesajlar',style:const TextStyle(fontWeight:FontWeight.w900)),actions:[
      if(archivedCount>0||showArchived)IconButton(tooltip:showArchived?'Gelen kutusu':'Arşiv ($archivedCount)',onPressed:()=>setState(()=>showArchived=!showArchived),icon:Icon(showArchived?Icons.inbox_outlined:Icons.archive_outlined)),
      IconButton(onPressed:()=>c.push('/people'),icon:const Icon(Icons.edit_square),tooltip:'Yeni mesaj')
    ]),
    body:loading?const Center(child:CircularProgressIndicator()):error!=null?_Error(message:error!,retry:load):Column(children:[
      Padding(padding:const EdgeInsets.fromLTRB(14,8,14,4),child:TextField(onChanged:(v)=>setState(()=>query=v),decoration:InputDecoration(hintText:'Sohbetlerde ara...',prefixIcon:const Icon(Icons.search),isDense:true,filled:true,border:OutlineInputBorder(borderRadius:BorderRadius.circular(22),borderSide:BorderSide.none)))),
      Expanded(child:visible.isEmpty?(items.isEmpty?_empty(c):Center(child:Text(showArchived?'Arşiv boş':'Sonuç yok'))):RefreshIndicator(
      onRefresh:load,child:ListView.separated(physics:const AlwaysScrollableScrollPhysics(),padding:const EdgeInsets.symmetric(vertical:8),itemCount:visible.length,
      separatorBuilder:(_,__)=>const Divider(height:1,indent:82),itemBuilder:(_,i){final m=visible[i];return ListTile(
        contentPadding:const EdgeInsets.symmetric(horizontal:18,vertical:8),onTap:()async{await c.push('/messages/${m.userId}');if(mounted)await load(silent:true);},onLongPress:()=>_longPress(m),
        leading:CircleAvatar(radius:28,backgroundImage:m.avatarUrl.isEmpty?null:NetworkImage(m.avatarUrl),child:m.avatarUrl.isEmpty?Text(m.displayName.isEmpty?'?':m.displayName[0].toUpperCase()):null),
        title:Row(children:[Expanded(child:Text(m.displayName,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontWeight:m.unread>0?FontWeight.w900:FontWeight.w700))),Text(time(m.updatedAt),style:Theme.of(c).textTheme.labelSmall)]),
        subtitle:Row(children:[Expanded(child:Text(m.lastMessage.isEmpty?'Yeni sohbet':m.lastMessage,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontWeight:m.unread>0?FontWeight.w700:FontWeight.normal))),if(m.unread>0)Badge(label:Text(m.unread>99?'99+':'${m.unread}'))]),
        trailing:IconButton(tooltip:'Sohbet işlemleri',onPressed:()=>_longPress(m),icon:const Icon(Icons.more_horiz_rounded))
      );})
    ))]));
  }
  Widget _empty(BuildContext c)=>Center(child:Padding(padding:const EdgeInsets.all(30),child:Column(mainAxisSize:MainAxisSize.min,children:[
    Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(color:Theme.of(c).colorScheme.primaryContainer,borderRadius:BorderRadius.circular(28)),child:const Icon(Icons.forum_outlined,size:52)),
    const SizedBox(height:18),const Text('Mesaj kutun sessiz',style:TextStyle(fontSize:23,fontWeight:FontWeight.w900)),const SizedBox(height:6),
    const Text('Bir taraftar bul ve sohbete başla.',textAlign:TextAlign.center),const SizedBox(height:18),
    FilledButton.icon(onPressed:()=>c.push('/people'),icon:const Icon(Icons.person_search),label:const Text('Kullanıcı bul'))
  ])));
}

class ChatScreen extends ConsumerStatefulWidget{
  final String userId; const ChatScreen({super.key,required this.userId});
  @override ConsumerState<ChatScreen> createState()=>_ChatState();
}
class _ChatState extends ConsumerState<ChatScreen>{
  final text=TextEditingController(),scroll=ScrollController(); final picker=ImagePicker();
  List<DirectMessage> msgs=[]; Map<String,List<MessageReaction>> reactions={}; Map<String,dynamic> p={};
  bool loading=true,sending=false,emoji=false,otherOnline=false,otherTyping=false,recording=false; int chatTheme=0; String? error; DirectMessage? replyTo;
  final recorder=AudioRecorder(); final audioPlayer=AudioPlayer(); final List<int> _voiceBytes=[]; StreamSubscription<Uint8List>? voiceSub; DateTime? voiceStarted;
  StreamSubscription? sub; RealtimeChannel? presence; Timer? typingDebounce,typingClear;
  static const emojis=['😀','😂','🤣','😍','🥳','😎','🤝','👏','🔥','❤️','⚽','🏀','🏎️','🏆','👀','💯','🙌','😭','🤯','🥶'];
  static const reactEmojis=['❤️','😂','👍','🔥','😮','😢'];
  @override void initState(){super.initState();load();sub=ref.read(messagesRepositoryProvider).watchMyMessages().listen((_)=>load(silent:true),onError:(e)=>debugPrint('Chat realtime: $e'));_joinPresence();}
  void _joinPresence(){
    final me=Supabase.instance.client.auth.currentUser?.id;if(me==null)return;
    final pair=[me,widget.userId]..sort();
    final ch=Supabase.instance.client.channel('dm_${pair.join('_')}',opts:const RealtimeChannelConfig(self:false));
    ch.onPresenceSync((_){final states=ch.presenceState();final online=states.any((s)=>s.presences.any((x)=>x.payload['user_id']==widget.userId));if(mounted)setState(()=>otherOnline=online);})
      .onBroadcast(event:'typing',callback:(payload){if(payload['user_id']==widget.userId&&mounted){setState(()=>otherTyping=true);typingClear?.cancel();typingClear=Timer(const Duration(seconds:3),(){if(mounted)setState(()=>otherTyping=false);});}})
      .subscribe((status,_)async{if(status==RealtimeSubscribeStatus.subscribed){await ch.track({'user_id':me});}});
    presence=ch;
  }
  void _sendTyping(){
    if(typingDebounce?.isActive??false) {
      return;
    }
    typingDebounce=Timer(const Duration(seconds:2),(){});
    final me=Supabase.instance.client.auth.currentUser?.id;
    presence?.sendBroadcastMessage(event:'typing',payload:{'user_id':me});
  }
  @override void dispose(){sub?.cancel();typingDebounce?.cancel();typingClear?.cancel();if(presence!=null)Supabase.instance.client.removeChannel(presence!);voiceSub?.cancel();recorder.dispose();audioPlayer.dispose();text.dispose();scroll.dispose();super.dispose();}
  Future<void> load({bool silent=false})async{
    if(!silent&&mounted)setState((){loading=true;error=null;});
    try{
      final r=ref.read(messagesRepositoryProvider);final a=await Future.wait([r.thread(widget.userId),ref.read(profileRepositoryProvider).getProfileById(widget.userId)]);
      if(!mounted) {
        return;
      }
      final data=a[0] as ThreadData;
      final old=msgs.length;
      setState((){msgs=data.messages;reactions=data.reactions;p=(a[1] as Map<String,dynamic>?)??{};loading=false;error=null;});
      if(!silent||data.messages.length>old) {
        _toBottom();
      }
    }catch(e){if(mounted)setState((){loading=false;error=e.toString();});}
  }
  Future<void> send({XFile? image})async{
    final body=text.text.trim();if((body.isEmpty&&image==null)||sending)return;setState(()=>sending=true);
    try{
      final bytes=image==null?null:await image.readAsBytes();final ext=image==null||!image.name.contains('.')?'jpg':image.name.split('.').last.toLowerCase();
      await ref.read(messagesRepositoryProvider).send(widget.userId,body,media:bytes,ext:ext,replyToId:replyTo?.id??'');text.clear();replyTo=null;await load(silent:true);_toBottom();
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Mesaj gönderilemedi: $e')));}
    finally{if(mounted)setState(()=>sending=false);}
  }
  Future<void> pickImage()async{final x=await picker.pickImage(source:ImageSource.gallery,imageQuality:82,maxWidth:1920);if(x!=null)await send(image:x);}
  Future<void> pickVideo()async{final x=await picker.pickVideo(source:ImageSource.gallery,maxDuration:const Duration(minutes:2));if(x==null)return;setState(()=>sending=true);try{final bytes=await x.readAsBytes();final ext=x.name.contains('.')?x.name.split('.').last.toLowerCase():'mp4';await ref.read(messagesRepositoryProvider).send(widget.userId,text.text.trim(),media:bytes,ext:ext,mediaType:'video',replyToId:replyTo?.id??'');text.clear();replyTo=null;await load(silent:true);}finally{if(mounted)setState(()=>sending=false);}}
  Future<void> toggleVoice()async{
    if(recording){
      await recorder.stop(); await voiceSub?.cancel(); voiceSub=null;
      final bytes=Uint8List.fromList(_voiceBytes); final ms=DateTime.now().difference(voiceStarted??DateTime.now()).inMilliseconds;
      if(mounted) {
        setState(()=>recording=false);
      }
      if(bytes.isNotEmpty){setState(()=>sending=true);try{await ref.read(messagesRepositoryProvider).send(widget.userId,'',media:bytes,ext:'wav',mediaType:'audio',durationMs:ms,replyToId:replyTo?.id??'');replyTo=null;await load(silent:true);}finally{if(mounted)setState(()=>sending=false);}}
      return;
    }
    if(!await recorder.hasPermission()){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Sesli mesaj için mikrofon izni gerekli.')));return;}
    _voiceBytes.clear(); voiceStarted=DateTime.now();
    final stream=await recorder.startStream(const RecordConfig(encoder:AudioEncoder.wav));
    voiceSub=stream.listen(_voiceBytes.addAll); if(mounted)setState(()=>recording=true);
  }
  Future<void> cancelVoice()async{if(!recording)return;await recorder.cancel();await voiceSub?.cancel();voiceSub=null;_voiceBytes.clear();if(mounted)setState(()=>recording=false);}
  void _toBottom(){WidgetsBinding.instance.addPostFrameCallback((_){if(scroll.hasClients)scroll.animateTo(scroll.position.maxScrollExtent,duration:const Duration(milliseconds:220),curve:Curves.easeOut);});}
  String stamp(DateTime? d){if(d==null)return'';final x=d.toLocal();return'${x.hour.toString().padLeft(2,'0')}:${x.minute.toString().padLeft(2,'0')}';}
  String _quotedText(String id){final m=msgs.where((x)=>x.id==id);if(m.isEmpty)return'Mesaj';final t=m.first;return t.body.isNotEmpty?t.body:(t.mediaUrl.isNotEmpty?'📷 Fotoğraf':'Mesaj');}
  Future<void> _messageMenu(DirectMessage m,bool mine)async{
    final me=Supabase.instance.client.auth.currentUser?.id;
    final action=await showModalBottomSheet<String>(context:context,showDragHandle:true,builder:(x)=>SafeArea(child:Column(mainAxisSize:MainAxisSize.min,children:[
      Padding(padding:const EdgeInsets.symmetric(horizontal:18,vertical:6),child:Row(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:reactEmojis.map((e)=>InkWell(borderRadius:BorderRadius.circular(24),onTap:()=>Navigator.pop(x,'react:$e'),child:Padding(padding:const EdgeInsets.all(8),child:Text(e,style:const TextStyle(fontSize:26))))).toList())),
      const Divider(height:1),
      ListTile(leading:const Icon(Icons.reply_outlined),title:const Text('Yanıtla'),onTap:()=>Navigator.pop(x,'reply')),
      if(mine && m.body.trim().isNotEmpty)ListTile(leading:const Icon(Icons.edit_outlined),title:const Text('Mesajı düzenle'),onTap:()=>Navigator.pop(x,'edit')),
      if(mine)ListTile(leading:const Icon(Icons.delete_outline,color:Colors.redAccent),title:const Text('Mesajı sil',style:TextStyle(color:Colors.redAccent)),onTap:()=>Navigator.pop(x,'delete')),
    ])));
    if(action==null||!mounted) {
      return;
    }
    final r=ref.read(messagesRepositoryProvider);
    if(action.startsWith('react:')){
      final e=action.substring(6);
      final myExisting=(reactions[m.id]??const[]).where((x)=>x.senderId==me).toList();
      for(final x in myExisting){await r.removeReaction(x.rowId);}
      if(myExisting.isEmpty||myExisting.first.emoji!=e){await r.react(widget.userId,m.id,e);}
      await load(silent:true);
    }else if(action=='reply'){setState(()=>replyTo=m);}
    else if(action=='edit'){
      var draft=m.body;
      final value=await showDialog<String>(context:context,builder:(d)=>AlertDialog(
        title:const Text('Mesajı düzenle'),
        content:TextFormField(initialValue:m.body,autofocus:true,minLines:1,maxLines:6,maxLength:2000,onChanged:(v)=>draft=v,decoration:const InputDecoration(hintText:'Mesajını düzenle…')),
        actions:[TextButton(onPressed:()=>Navigator.pop(d),child:const Text('Vazgeç')),FilledButton(onPressed:()=>Navigator.pop(d,draft.trim()),child:const Text('Kaydet'))],
      ));
      if(value!=null&&value.isNotEmpty&&value!=m.body){
        try{await r.editMessage(m.id,value,replyToId:m.replyToId);await load(silent:true);}
        catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Mesaj düzenlenemedi: $e')));}
      }
    }
    else if(action=='delete'){
      final ok=await showDialog<bool>(context:context,builder:(d)=>AlertDialog(title:const Text('Mesaj silinsin mi?'),content:const Text('Gönderdiğin bu mesaj kalıcı olarak silinecek.'),actions:[TextButton(onPressed:()=>Navigator.pop(d,false),child:const Text('Vazgeç')),FilledButton(onPressed:()=>Navigator.pop(d,true),child:const Text('Sil'))]));
      if(ok==true){
        final before=[...msgs];
        setState(() { msgs=msgs.where((x)=>x.id!=m.id).toList(); reactions.remove(m.id); });
        try{await r.deleteMessage(m.id);}
        catch(e){
          if(mounted){setState(()=>msgs=before);ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Mesaj silinemedi: $e')));}
        }
        await load(silent:true);
      }
    }
  }
  @override Widget build(BuildContext c){
    final me=Supabase.instance.client.auth.currentUser?.id,avatar=(p['avatar_url']??'').toString(),name=(p['display_name']??p['username']??'Sohbet').toString(),username=(p['username']??'').toString();
    final status=otherTyping?'yazıyor...':otherOnline?'çevrimiçi':(username.isNotEmpty?'@$username':'');
    return Scaffold(
      backgroundColor:switch(chatTheme){1=>const Color(0xFF081A18),2=>const Color(0xFF171124),3=>const Color(0xFF17120B),_=>null},
      appBar:AppBar(titleSpacing:4,actions:[
        IconButton(tooltip:'Sohbet görünümü',onPressed:()=>showModalBottomSheet(context:c,showDragHandle:true,builder:(x)=>SafeArea(child:Padding(padding:const EdgeInsets.all(18),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('Sohbet arka planı',style:TextStyle(fontSize:20,fontWeight:FontWeight.w900)),const SizedBox(height:14),Wrap(spacing:12,children:[for(final e in const [(0,'Varsayılan',Color(0xFF0D1422)),(1,'Saha',Color(0xFF0B3B32)),(2,'Gece',Color(0xFF37245C)),(3,'Altın',Color(0xFF4B3517))])InkWell(onTap:(){setState(()=>chatTheme=e.$1);Navigator.pop(x);},child:Column(children:[CircleAvatar(radius:25,backgroundColor:e.$3,child:chatTheme==e.$1?const Icon(Icons.check,color:Colors.white):null),const SizedBox(height:5),Text(e.$2,style:const TextStyle(fontSize:11))]))])])))),icon:const Icon(Icons.palette_outlined)),
        PopupMenuButton<String>(tooltip:'Sohbet işlemleri',onSelected:(v)async{
          final r=ref.read(messagesRepositoryProvider);
          if(v=='profile'){
            if(c.mounted)c.push('/user/${widget.userId}');
          }
          else if(v=='archive'){
            await r.setArchived(widget.userId,true);
            if(!c.mounted) {
              return;
            }
            ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('Sohbet arşivlendi.')));
            Navigator.pop(c);
          }
          else if(v=='clear'){
            final ok=await showDialog<bool>(context:c,builder:(d)=>AlertDialog(title:const Text('Sohbet temizlensin mi?'),content:const Text('Eski mesajlar yalnızca senin görünümünden temizlenecek. Karşı tarafın geçmişi etkilenmez.'),actions:[TextButton(onPressed:()=>Navigator.pop(d,false),child:const Text('Vazgeç')),FilledButton(onPressed:()=>Navigator.pop(d,true),child:const Text('Temizle'))]));
            if(!c.mounted||ok!=true) {
              return;
            }
            await r.clearConversation(widget.userId);
            if(!c.mounted) {
              return;
            }
            setState((){msgs=[];reactions={};replyTo=null;});
            ScaffoldMessenger.of(c).showSnackBar(const SnackBar(content:Text('Sohbet temizlendi. Yeni mesajlar sıfırdan görünecek.')));
          }
          else if(v=='delete'){
            final ok=await showDialog<bool>(context:c,builder:(d)=>AlertDialog(title:const Text('Sohbet silinsin mi?'),content:const Text('Eski mesajlar senin görünümünden temizlenecek ve sohbet gelen kutundan kaldırılacak. Yeni mesaj gelirse boş geçmişle yeniden açılır.'),actions:[TextButton(onPressed:()=>Navigator.pop(d,false),child:const Text('Vazgeç')),FilledButton(onPressed:()=>Navigator.pop(d,true),child:const Text('Sil'))]));
            if(!c.mounted||ok!=true) {
              return;
            }
            await r.hideConversation(widget.userId);
            if(c.mounted) {
              Navigator.pop(c);
            }
          }
        },itemBuilder:(_)=>const [PopupMenuItem(value:'profile',child:ListTile(leading:Icon(Icons.person_outline),title:Text('Profili gör'))),PopupMenuItem(value:'archive',child:ListTile(leading:Icon(Icons.archive_outlined),title:Text('Sohbeti arşivle'))),PopupMenuItem(value:'clear',child:ListTile(leading:Icon(Icons.cleaning_services_outlined),title:Text('Sohbeti temizle'))),PopupMenuDivider(),PopupMenuItem(value:'delete',child:ListTile(leading:Icon(Icons.delete_outline,color:Colors.redAccent),title:Text('Sohbeti sil',style:TextStyle(color:Colors.redAccent))))]),
      ],title:InkWell(onTap:()=>c.push('/user/${widget.userId}'),child:Row(children:[
        Stack(children:[CircleAvatar(radius:19,backgroundImage:avatar.isEmpty?null:NetworkImage(avatar),child:avatar.isEmpty?Text(name.isEmpty?'?':name[0].toUpperCase()):null),if(otherOnline)Positioned(right:0,bottom:0,child:Container(width:11,height:11,decoration:BoxDecoration(color:Colors.green,shape:BoxShape.circle,border:Border.all(color:Theme.of(c).colorScheme.surface,width:2))))]),const SizedBox(width:10),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(name,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:16,fontWeight:FontWeight.w900)),if(status.isNotEmpty)Text(status,style:Theme.of(c).textTheme.labelSmall?.copyWith(color:otherTyping||otherOnline?Colors.green:null))]))
      ]))),
      body:loading?const Center(child:CircularProgressIndicator()):error!=null?_Error(message:error!,retry:load):Column(children:[
        Expanded(child:msgs.isEmpty?const Center(child:Text('İlk mesajı sen gönder 👋')):ListView.builder(
          controller:scroll,padding:const EdgeInsets.fromLTRB(14,18,14,10),itemCount:msgs.length,itemBuilder:(_,i){final m=msgs[i],mine=m.senderId==me;final reacts=reactions[m.id]??const[];return Align(
            alignment:mine?Alignment.centerRight:Alignment.centerLeft,child:GestureDetector(onLongPress:()=>_messageMenu(m,mine),child:Column(crossAxisAlignment:mine?CrossAxisAlignment.end:CrossAxisAlignment.start,children:[Container(
              constraints:BoxConstraints(maxWidth:MediaQuery.sizeOf(c).width*.72),margin:const EdgeInsets.symmetric(vertical:4),
              padding:EdgeInsets.fromLTRB(m.mediaUrl.isEmpty?14:6,m.mediaUrl.isEmpty?10:6,m.mediaUrl.isEmpty?14:6,7),
              decoration:BoxDecoration(color:mine?Theme.of(c).colorScheme.primaryContainer:Theme.of(c).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.only(topLeft:const Radius.circular(20),topRight:const Radius.circular(20),bottomLeft:Radius.circular(mine?20:5),bottomRight:Radius.circular(mine?5:20))),
              child:Column(crossAxisAlignment:CrossAxisAlignment.end,children:[
                if(m.replyToId.isNotEmpty)Container(width:double.infinity,margin:const EdgeInsets.only(bottom:5),padding:const EdgeInsets.all(8),decoration:BoxDecoration(color:Theme.of(c).colorScheme.surface.withValues(alpha:.5),borderRadius:BorderRadius.circular(10),border:Border(left:BorderSide(color:Theme.of(c).colorScheme.primary,width:3))),child:Text(_quotedText(m.replyToId),maxLines:2,overflow:TextOverflow.ellipsis,style:Theme.of(c).textTheme.bodySmall)),
                if(m.mediaUrl.isNotEmpty && m.mediaType=='audio') Container(padding:const EdgeInsets.symmetric(horizontal:8,vertical:6),child:Row(mainAxisSize:MainAxisSize.min,children:[IconButton.filledTonal(onPressed:()=>audioPlayer.play(UrlSource(m.mediaUrl)),icon:const Icon(Icons.play_arrow_rounded)),const SizedBox(width:8),const Icon(Icons.graphic_eq_rounded),const SizedBox(width:8),Text('${(m.durationMs/1000).ceil()} sn')])) ,
                if(m.mediaUrl.isNotEmpty && (m.mediaType=='video'||looksLikeVideoUrl(m.mediaUrl))) ClipRRect(borderRadius:BorderRadius.circular(15),child:PostMediaView(url:m.mediaUrl,mediaType:'video')),
                if(m.mediaUrl.isNotEmpty && m.mediaType!='audio' && m.mediaType!='video' && !looksLikeVideoUrl(m.mediaUrl)) GestureDetector(onTap:()=>showDialog(context:c,builder:(_)=>Dialog(insetPadding:const EdgeInsets.all(12),child:InteractiveViewer(child:Image.network(m.mediaUrl,fit:BoxFit.contain)))),child:ClipRRect(borderRadius:BorderRadius.circular(15),child:Image.network(m.mediaUrl,fit:BoxFit.cover,errorBuilder:(_,__,___)=>const SizedBox(height:120,child:Center(child:Icon(Icons.broken_image_outlined)))))),
                if(m.body.isNotEmpty)Padding(padding:const EdgeInsets.fromLTRB(7,6,7,2),child:Text(m.body)),
                Padding(padding:const EdgeInsets.symmetric(horizontal:7),child:Row(mainAxisSize:MainAxisSize.min,children:[Text(stamp(m.createdAt),style:Theme.of(c).textTheme.labelSmall),if(mine)...[const SizedBox(width:5),Icon(m.read?Icons.done_all:Icons.done,size:15,color:m.read?Colors.lightBlue:null)]]))
              ])
            ),
            if(reacts.isNotEmpty)Transform.translate(offset:const Offset(0,-8),child:Container(padding:const EdgeInsets.symmetric(horizontal:7,vertical:2),decoration:BoxDecoration(color:Theme.of(c).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(14),border:Border.all(color:Theme.of(c).dividerColor.withValues(alpha:.3))),child:Text(reacts.map((x)=>x.emoji).join(' '),style:const TextStyle(fontSize:13))))
            ]))
          );}
        )),
        if(replyTo!=null)Container(padding:const EdgeInsets.fromLTRB(16,8,8,8),color:Theme.of(c).colorScheme.surfaceContainerHighest,child:Row(children:[
          Icon(Icons.reply,size:18,color:Theme.of(c).colorScheme.primary),const SizedBox(width:8),
          Expanded(child:Text(replyTo!.body.isNotEmpty?replyTo!.body:'📷 Fotoğraf',maxLines:1,overflow:TextOverflow.ellipsis)),
          IconButton(onPressed:()=>setState(()=>replyTo=null),icon:const Icon(Icons.close,size:18))
        ])),
        if(emoji)SizedBox(height:130,child:GridView.count(crossAxisCount:8,children:emojis.map((e)=>InkWell(onTap:(){text.text+=e;text.selection=TextSelection.collapsed(offset:text.text.length);},child:Center(child:Text(e,style:const TextStyle(fontSize:24))))).toList())),
        SafeArea(top:false,child:Container(padding:const EdgeInsets.fromLTRB(8,7,8,9),decoration:BoxDecoration(border:Border(top:BorderSide(color:Theme.of(c).dividerColor.withValues(alpha:.3)))),child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:[
          IconButton(onPressed:()=>setState(()=>emoji=!emoji),icon:const Icon(Icons.emoji_emotions_outlined)),PopupMenuButton<String>(tooltip:'Medya ekle',icon:const Icon(Icons.add_circle_outline_rounded),onSelected:(v){if(v=='image')pickImage();if(v=='video')pickVideo();},itemBuilder:(_)=>const [PopupMenuItem(value:'image',child:ListTile(leading:Icon(Icons.image_outlined),title:Text('Fotoğraf'))),PopupMenuItem(value:'video',child:ListTile(leading:Icon(Icons.videocam_outlined),title:Text('Video')))]),
          Expanded(child:TextField(controller:text,onChanged:(_)=>_sendTyping(),maxLines:5,minLines:1,textCapitalization:TextCapitalization.sentences,decoration:InputDecoration(hintText:'Mesaj yaz...',filled:true,border:OutlineInputBorder(borderRadius:BorderRadius.circular(24),borderSide:BorderSide.none)))),
          const SizedBox(width:4),if(recording)...[IconButton(onPressed:cancelVoice,icon:const Icon(Icons.delete_outline_rounded,color:Colors.redAccent)),IconButton.filled(onPressed:toggleVoice,icon:const Icon(Icons.stop_rounded))]else if(text.text.trim().isEmpty)IconButton.filledTonal(onPressed:sending?null:toggleVoice,icon:const Icon(Icons.mic_rounded)),sending?const Padding(padding:EdgeInsets.all(12),child:SizedBox(width:20,height:20,child:CircularProgressIndicator(strokeWidth:2))):IconButton.filled(onPressed:send,icon:const Icon(Icons.send_rounded))
        ])))
      ])
    );
  }
}
class _Error extends StatelessWidget{
  final String message;final Future<void> Function({bool silent}) retry;const _Error({required this.message,required this.retry});
  @override Widget build(BuildContext c)=>Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.error_outline,size:48),const SizedBox(height:12),const Text('Bir şey ters gitti',style:TextStyle(fontSize:20,fontWeight:FontWeight.w900)),const SizedBox(height:8),Text(message,textAlign:TextAlign.center),const SizedBox(height:14),FilledButton.icon(onPressed:()=>retry(),icon:const Icon(Icons.refresh),label:const Text('Tekrar dene'))])));
}
