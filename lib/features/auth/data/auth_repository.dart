import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../helpers/auth_validators.dart';
import 'account_switcher.dart';
import '../../../core/push/fcm_push_service.dart';

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(),
);

class AuthRepository {
  final SupabaseClient _client = Supabase.instance.client;

  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String username,
    required String displayName,
  }) async {
    final r=await _client.auth.signUp(
      email: email,
      password: password,
      data: {'username': AuthValidators.normalizeUsername(username),'display_name': displayName},
    );
    try{if(r.user!=null)await _client.from('profiles').update({'email':email.trim().toLowerCase()}).eq('id',r.user!.id);}catch(_){}
    final prefs=await SharedPreferences.getInstance();await prefs.setString('login_email_${AuthValidators.normalizeUsername(username)}',email.trim().toLowerCase());
    return r;
  }

  Future<AuthResponse> signIn({required String email,required String password}) async {
    var loginEmail=email.trim();
    if(!loginEmail.contains('@')){
      final handle=AuthValidators.normalizeUsername(loginEmail.replaceFirst(RegExp(r'^@'), ''));
      final prefs=await SharedPreferences.getInstance();final local=prefs.getString('login_email_$handle');if(local!=null&&local.contains('@'))loginEmail=local;
      try{
        final row=await _client.from('profiles').select('email').eq('username',handle).maybeSingle();
        final resolved=(row?['email']??'').toString().trim();
        if(resolved.isNotEmpty)loginEmail=resolved;
      }catch(_){
        try{
          final resolved=await _client.rpc('resolve_login_email',params:{'p_username':handle});
          if(resolved!=null&&resolved.toString().contains('@'))loginEmail=resolved.toString();
        }catch(_){}
      }
      if(!loginEmail.contains('@'))throw const AuthException('Kullanıcı adıyla giriş için hesap eşlemesi bulunamadı. E-posta ile bir kez giriş yapıp profili kaydet.');
    }
    final r=await _client.auth.signInWithPassword(email:loginEmail,password:password);
    await AccountSwitcher.rememberCurrent();
    return r;
  }

  Future<void> signOut() async {
    await FcmPushService.unregisterCurrentDevice();
    await _client.auth.signOut();
  }

  Future<void> resetPassword(String email) async {
    await _client.auth.resetPasswordForEmail(email);
  }

  Future<bool> signInWithGoogle() async {
    return _client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: kIsWeb ? null : 'com.baseball.app://login-callback/',
      authScreenLaunchMode:
          kIsWeb ? LaunchMode.platformDefault : LaunchMode.externalApplication,
      queryParams: const {'prompt': 'select_account'},
    );
  }

  User? get currentUser => _client.auth.currentUser;

  Session? get currentSession => _client.auth.currentSession;
}
