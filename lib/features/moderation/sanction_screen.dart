import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/design/bb.dart';
import '../../core/push/fcm_push_service.dart';

class SanctionScreen extends StatefulWidget {
  const SanctionScreen({super.key, required this.data});
  final Map<String,dynamic> data;
  @override State<SanctionScreen> createState()=>_SanctionScreenState();
}

class _SanctionScreenState extends State<SanctionScreen>{
  late Future<Map<String,dynamic>?> future;
  @override void initState(){super.initState();future=widget.data.isNotEmpty?Future.value(widget.data):activeBlockingSanction();}

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        child: Scaffold(
          body: FutureBuilder(
            future: future,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
              final d = snap.data ?? widget.data;
              if (d.isEmpty) return EmptyNote(text: 'Hesabında kısıtlama yok.', action: 'Ana sayfaya dön', onAction: () => context.go('/home'));
              final end = DateTime.tryParse('${d['ends_at'] ?? ''}')?.toLocal();
              return SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(28),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(d['action'] == 'ban' ? 'Hesabın kapatıldı' : 'Hesabın geçici olarak kısıtlı', textAlign: TextAlign.center, style: display(36)),
                      const SizedBox(height: 12),
                      Text('Neden: ${d['reason'] ?? 'Topluluk kurallarına aykırı davranış'}', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
                      if (end != null) Text('Bitiş: ${end.day}.${end.month.toString().padLeft(2, '0')}.${end.year} ${end.hour.toString().padLeft(2, '0')}.${end.minute.toString().padLeft(2, '0')}', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
                      const SizedBox(height: 28),
                      FilledButton(onPressed: () => context.push('/support-center'), child: const Text('Karara itiraz et')),
                      const SizedBox(height: 10),
                      OutlinedButton(
                        onPressed: () async {
                          await FcmPushService.unregisterCurrentDevice();
                          await Supabase.instance.client.auth.signOut();
                          if (context.mounted) context.go('/auth');
                        },
                        child: const Text('Çıkış yap'),
                      ),
                    ]),
                  ),
                ),
              );
            },
          ),
        ),
      );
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
