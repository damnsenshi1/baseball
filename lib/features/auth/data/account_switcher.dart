import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SavedAccount {
  final String userId,email,label,refreshToken;
  const SavedAccount({required this.userId,required this.email,required this.label,required this.refreshToken});
  Map<String,dynamic> toJson()=>{'user_id':userId,'email':email,'label':label,'refresh_token':refreshToken};
  factory SavedAccount.fromJson(Map<String,dynamic> j)=>SavedAccount(userId:(j['user_id']??'').toString(),email:(j['email']??'').toString(),label:(j['label']??j['email']??'Hesap').toString(),refreshToken:(j['refresh_token']??'').toString());
}

final authScopeProvider = StreamProvider<String?>((ref) async* {
  final auth = Supabase.instance.client.auth;
  // StreamProvider yeniden kurulduğunda ilk auth olayını beklemek zorunda kalmasın.
  // Hızlı hesap değişiminde eski hesabın e-posta/profil bilgisinin bir frame daha
  // ekranda kalmasını da bu ilk değer engeller.
  var last = auth.currentUser?.id;
  yield last;
  await for (final event in auth.onAuthStateChange) {
    // Oturum anahtarı saatte bir yenilenir; kişi değişmediyse ekranlar baştan yüklenmez.
    // İkinci adım geçilince ise daha önce kapalı olan bilgiler açıldığı için yenilenir.
    final id = event.session?.user.id;
    if (id == last && event.event != AuthChangeEvent.mfaChallengeVerified) continue;
    yield last = id;
  }
});
final savedAccountsProvider=FutureProvider<List<SavedAccount>>((ref) async {ref.watch(authScopeProvider);return AccountSwitcher.load();});

class AccountSwitcher {
  static const _key='baseball_saved_accounts_v1';
  static Future<List<SavedAccount>> load() async {
    final p=await SharedPreferences.getInstance();final raw=p.getStringList(_key)??const [];
    return raw.map((x)=>SavedAccount.fromJson(jsonDecode(x) as Map<String,dynamic>)).where((x)=>x.userId.isNotEmpty&&x.refreshToken.isNotEmpty).toList();
  }
  static Future<void> rememberCurrent({String? label}) async {
    final c=Supabase.instance.client,s=c.auth.currentSession,u=c.auth.currentUser;if(s==null||u==null||s.refreshToken==null)return;
    final all=await load();all.removeWhere((x)=>x.userId==u.id);
    all.add(SavedAccount(userId:u.id,email:u.email??'',label:(label?.trim().isNotEmpty==true?label!.trim():u.userMetadata?['display_name']?.toString())??u.userMetadata?['username']?.toString()??u.email??'Hesap',refreshToken:s.refreshToken!));
    await _save(all);
  }
  static Future<void> switchTo(SavedAccount a) async {
    final auth = Supabase.instance.client.auth;
    await auth.setSession(a.refreshToken);
    if (auth.currentUser?.id != a.userId) {
      throw const AuthException('Hesap değiştirilemedi. Lütfen yeniden giriş yap.');
    }
    await rememberCurrent(label:a.label);
  }
  static Future<void> remove(String userId) async {final all=await load()..removeWhere((x)=>x.userId==userId);await _save(all);}
  static Future<void> _save(List<SavedAccount> all) async {final p=await SharedPreferences.getInstance();await p.setStringList(_key,all.map((x)=>jsonEncode(x.toJson())).toList());}
}
