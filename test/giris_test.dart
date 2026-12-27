import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'destek/uygulama.dart';

/// Oturumu olmayan kişinin gördükleri.
void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => uygulamayiKur(girisli: false));

  for (final yazi in [1.0, 1.3]) {
    testWidgets('giriş ekranı ×$yazi', (t) async {
      await ekranAc(t, '/auth', yazi: yazi);
      expect(find.text('Hoş geldin'), findsOneWidget);
      expect(find.text('Parolanı mı unuttun?'), findsOneWidget);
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
