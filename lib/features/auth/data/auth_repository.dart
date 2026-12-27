import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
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
    return r;
  }

  Future<AuthResponse> signIn({required String email,required String password}) async {
    final loginEmail = email.trim();
    if (!loginEmail.contains('@') || loginEmail.startsWith('@')) {
      final r = await _signInWithUsername(loginEmail, password);
      await AccountSwitcher.rememberCurrent();
      return r;
    }
    final r=await _client.auth.signInWithPassword(email:loginEmail,password:password);
    await AccountSwitcher.rememberCurrent();
    return r;
  }

  /// Kullanıcı adı sunucuda çözülür; e-posta telefona hiç gelmez.
  Future<AuthResponse> _signInWithUsername(String value, String password) async {
    final handle = AuthValidators.normalizeUsername(value.replaceFirst('@', ''));
    try {
      final r = await _client.functions.invoke('giris', body: {'username': handle, 'password': password});
      return await _client.auth.setSession((r.data as Map)['refresh_token'].toString());
    } on FunctionException catch (e) {
      if (e.status == 401) throw const AuthException('Invalid login credentials');
      if (e.status == 429) throw const AuthException('Çok fazla deneme yapıldı. 15 dakika sonra tekrar dene ya da e-postanla gir.');
      throw const AuthException('Kullanıcı adıyla giriş şu an yapılamıyor. E-postanla girebilirsin.');
    }
  }

  Future<void> signOut({bool everywhere = false}) async {
    await FcmPushService.unregisterCurrentDevice();
    await _client.auth.signOut(scope: everywhere ? SignOutScope.global : SignOutScope.local);
  }

  Future<void> resetPassword(String email) async {
    await _client.auth.resetPasswordForEmail(email);
  }

  /// E-postaya gelen kodla hesabı onaylar; oturum da açılır.
  Future<void> confirmSignUp(String email, String code) async {
    await _client.auth.verifyOTP(email: email, token: code, type: OtpType.signup);
    await AccountSwitcher.rememberCurrent();
  }

  Future<void> resendSignUp(String email) => _client.auth.resend(type: OtpType.signup, email: email);

  Future<void> confirmRecovery(String email, String code) => _client.auth.verifyOTP(email: email, token: code, type: OtpType.recovery);

  Future<void> setPassword(String password) async {
    await _client.auth.updateUser(UserAttributes(password: password));
    await AccountSwitcher.rememberCurrent();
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
