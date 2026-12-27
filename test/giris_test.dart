import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'destek/uygulama.dart';

/// Oturumu olmayan kişinin gördükleri.
void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => uygulamayiKur(girisli: false));

  testWidgets('onaysız hesap kodla açılır, yanlış kod söylenir', (t) async {
    final istek = <String>[];
    sunucu.auth = (path, body) {
      istek.add(path);
      if (path.startsWith('token')) return (400, {'code': 400, 'error_code': 'email_not_confirmed', 'msg': 'Email not confirmed'});
      if (path.startsWith('verify')) return (403, {'code': 403, 'error_code': 'otp_expired', 'msg': 'Token has expired or is invalid'});
      return (200, <String, Object>{});
    };
    await ekranAc(t, '/auth', yazi: 1.3);
    await t.enterText(find.byType(TextField).first, 'yeni@ornek.com');
    await t.enterText(find.byType(TextField).last, 'Sifre123!');
    await t.ensureVisible(find.text('Giriş yap'));
    await t.pump();
    await t.tap(find.text('Giriş yap'));
    await bekle(t, 10);
    expect(find.text('Hesabını doğrula'), findsOneWidget);
    expect(istek, contains('resend'));
    await t.enterText(find.byType(TextField), '123456');
    await t.ensureVisible(find.text('Doğrula'));
    await t.pump();
    await t.tap(find.text('Doğrula'));
    await bekle(t, 6);
    expect(find.textContaining('Kod yanlış'), findsOneWidget);
    await resim(t, 'giris-kod');
    expect(t.takeException(), isNull);
  });

  testWidgets('şifre kodla yenilenir', (t) async {
    final istek = <String>[];
    sunucu.auth = (path, body) {
      istek.add('$path ${body['type'] ?? ''}'.trim());
      return path.startsWith('verify') ? (403, {'code': 403, 'error_code': 'otp_expired', 'msg': 'Token has expired or is invalid'}) : (200, <String, Object>{});
    };
    await ekranAc(t, '/forgot-password', yazi: 1.3);
    await t.enterText(find.byType(TextField), 'eski@ornek.com');
    await t.tap(find.text('Kod gönder'));
    await bekle(t, 8);
    await t.enterText(find.byType(TextField).first, '654321');
    await t.enterText(find.byType(TextField).last, 'YeniSifre1!');
    await t.tap(find.text('Şifremi kaydet'));
    await bekle(t, 6);
    expect(istek, containsAll(['recover', 'verify recovery']));
    expect(find.textContaining('Kod yanlış'), findsOneWidget);
    await resim(t, 'giris-yenile');
    expect(t.takeException(), isNull);
  });

  for (final yazi in [1.0, 1.3]) {
    testWidgets('giriş ekranı ×$yazi', (t) async {
      await ekranAc(t, '/auth', yazi: yazi);
      expect(find.text('Hoş geldin'), findsOneWidget);
      expect(find.text('Şifreni mi unuttun?'), findsOneWidget);
      await resim(t, 'giris-$yazi');
      await t.ensureVisible(find.text('Hesap oluştur'));
      await t.pump();
      await t.tap(find.text('Hesap oluştur'));
      await bekle(t, 8);
      expect(find.text('Aramıza katıl'), findsOneWidget);
      await resim(t, 'giris-kayit-$yazi');
      await t.ensureVisible(find.text('Yardım al'));
      await t.pump();
      await t.tap(find.text('Yardım al'));
      await bekle(t, 8);
      await t.tap(find.text('Gönder'));
      await bekle(t, 4);
      expect(find.text('Ne olduğunu kısaca yaz.'), findsOneWidget);
      await resim(t, 'giris-yardim-$yazi');
      expect(t.takeException(), isNull);
    });
  }
}
