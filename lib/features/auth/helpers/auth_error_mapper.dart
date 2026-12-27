import 'package:supabase_flutter/supabase_flutter.dart';

class AuthErrorMapper {
  static String map(Object error) {
    final message = error.toString().toLowerCase();
    if (error is AuthException && (error.message.startsWith('Çok fazla deneme') || error.message.startsWith('Kullanıcı adıyla giriş'))) {
      return error.message;
    }
    if (message.contains('invalid login credentials') ||
        message.contains('invalid login') ||
        message.contains('invalid credentials') ||
        message.contains('wrong password')) {
      return 'Giriş bilgisi veya parola hatalı. Lütfen tekrar deneyin.';
    }
    if (message.contains('already registered') ||
        message.contains('user already exists') ||
        message.contains('duplicate key value') ||
        message.contains('unique constraint') ||
        message.contains('email already exists')) {
      return 'Bu e-posta veya kullanıcı adı zaten kayıtlı. Farklı bir değer deneyin.';
    }
    if (message.contains('weak password') ||
        message.contains('password should be at least')) {
      return 'Şifreniz çok zayıf. En az 8 karakter, büyük harf, küçük harf, rakam ve özel karakter kullanın.';
    }
    if (message.contains('invalid email')) {
      return 'Geçersiz e-posta adresi.';
    }
    if (message.contains('redirect_uri_mismatch') ||
        message.contains('redirect uri mismatch') ||
        message.contains('redirect url')) {
      return 'Google giriş yönlendirmesi doğrulanamadı. BASEBALL Google OAuth yapılandırmasını kontrol et.';
    }
    if (message.contains('provider is not enabled') ||
        (message.contains('google') && message.contains('provider'))) {
      return 'Google ile giriş şu anda kullanılamıyor. Google sağlayıcısı yapılandırmasını kontrol et.';
    }
    if (message.contains('oauth') && message.contains('cancel')) {
      return 'Google ile giriş iptal edildi.';
    }
    if (message.contains('network') || message.contains('timeout')) {
      return 'Ağ hatası oluştu. Lütfen internet bağlantınızı kontrol edin.';
    }
    if (message.contains('email not confirmed') ||
        message.contains('confirm your email')) {
      return 'E-posta adresiniz doğrulanmamış. Lütfen gelen kutunuzu kontrol edin.';
    }
    return 'Bir hata oluştu. Lütfen tekrar deneyin.';
  }
}
