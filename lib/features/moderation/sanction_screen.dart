import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/push/fcm_push_service.dart';

class SanctionScreen extends StatefulWidget {
  const SanctionScreen({super.key, required this.data});
  final Map<String,dynamic> data;
  @override State<SanctionScreen> createState()=>_SanctionScreenState();
}

class _SanctionScreenState extends State<SanctionScreen>{
  late Future<Map<String,dynamic>?> future;
  @override void initState(){super.initState();future=widget.data.isNotEmpty?Future.value(widget.data):activeBlockingSanction();}
  @override Widget build(BuildContext context){
    return PopScope(canPop:false,child:Scaffold(body:FutureBuilder<Map<String,dynamic>?>(future:future,builder:(context,snap){
      if(snap.connectionState==ConnectionState.waiting)return const Center(child:CircularProgressIndicator());
      final data=snap.data??widget.data;
      if(data.isEmpty){return Center(child:FilledButton.icon(onPressed:()=>context.go('/home'),icon:const Icon(Icons.home_outlined),label:const Text('Ana sayfaya dön')));}
      final action=(data['action']??'suspend').toString(),reason=(data['reason']??'Topluluk kuralları ihlali').toString(),end=DateTime.tryParse((data['ends_at']??'').toString());
      return Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:620),child:Padding(padding:const EdgeInsets.all(24),child:Card(child:Padding(padding:const EdgeInsets.all(26),child:Column(mainAxisSize:MainAxisSize.min,children:[
        Icon(action=='ban'?Icons.block_rounded:Icons.gavel_rounded,size:58,color:Theme.of(context).colorScheme.error),
        const SizedBox(height:16),
        Text(action=='ban'?'Hesabın yasaklandı':'Hesabına geçici kısıtlama uygulandı',textAlign:TextAlign.center,style:const TextStyle(fontSize:25,fontWeight:FontWeight.w900)),
        const SizedBox(height:12),Text(reason,textAlign:TextAlign.center),
        if(end!=null)...[const SizedBox(height:8),Text('Bitiş: ${end.toLocal()}')],
        const SizedBox(height:12),Text('Bu kısıtlama aktifken uygulamanın normal bölümlerine erişemezsin. Destek üzerinden itiraz edebilirsin.',textAlign:TextAlign.center,style:Theme.of(context).textTheme.bodySmall),
        const SizedBox(height:22),Row(children:[
          Expanded(child:OutlinedButton.icon(onPressed:()=>context.push('/support-center'),icon:const Icon(Icons.support_agent_rounded),label:const Text('Destek / İtiraz'))),
          const SizedBox(width:10),Expanded(child:FilledButton.icon(onPressed:()async{await FcmPushService.unregisterCurrentDevice();await Supabase.instance.client.auth.signOut();if(context.mounted)context.go('/auth');},icon:const Icon(Icons.logout_rounded),label:const Text('Çıkış yap'))),
        ])
      ]))))));
    })));
  }
}

Future<Map<String,dynamic>?> activeBlockingSanction()async{
  final uid=Supabase.instance.client.auth.currentUser?.id;if(uid==null)return null;
  try{
    final rows=List<Map<String,dynamic>>.from(await Supabase.instance.client.from('user_sanctions').select().eq('user_id',uid).eq('active',true).inFilter('action',['suspend','ban']).order('created_at',ascending:false).limit(10) as List);
    final now=DateTime.now().toUtc();
    for(final x in rows){final end=DateTime.tryParse((x['ends_at']??'').toString());if(x['action']=='ban'||end==null||end.toUtc().isAfter(now))return x;}
    return null;
  }catch(_){return null;}
}
