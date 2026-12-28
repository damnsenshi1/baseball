import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'destek/ornek_veri.dart';
import 'destek/uygulama.dart';

/// Her ekran 360×800'de taşmadan ve hatasız açılmalı; büyük yazıda da.
void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(uygulamayiKur);

  final yollar = <String, String>{
    'ana-sayfa': '/home',
    'gonderi': '/post/${post(2)}',
    'gonderi-foto': '/post/${post(1)}',
    'olustur': '/create',
    'video': '/reels',
    'video-olustur': '/reels/create',
    'hikaye-olustur': '/story/create',
    'maclar': '/live-scores',
    'mac': '/match/soccer/eng.1/1',
    'profil': '/user/$ben',
    'profil-baska': '/user/$emre',
    'profil-duzenle': '/profile-edit',
    'mesajlar': '/messages',
    'sohbet': '/messages/$emre',
    'gizlilik': '/settings/privacy',
    'plus': '/plus',
    'guvenlik': '/settings/security',
    'eposta': '/settings/email',
    'ikinci-adim': '/mfa',
    'ayarlar': '/settings',
    'bildirim-ayar': '/settings/notifications',
    'gorunum': '/settings/appearance',
    'izinler': '/settings/permissions',
    'destek-merkezi': '/support-center',
    'destek': '/support',
    'bildirimler': '/notifications',
    'ara': '/search',
    'kisiler': '/people',
    'takipciler': '/connections/$ben/followers',
    'yayin-odasi': '/broadcast-room',
    'fitness': '/fitness',
    'yakin': '/close-friends',
    'koleksiyon': '/collections',
    'takimlar': '/favorites',
    'takim': '/team?name=Aston%20Villa',
    'takim-diger': '/team?name=Vak%C4%B1fBank',
    'sporlar': '/sports-following',
    'istatistiklerim': '/creator-insights',
    'taslaklar': '/drafts',
    'one-cikan': '/highlights',
    'arsiv': '/story-archive',
    'takvim': '/sports-calendar',
    'ortak': '/collaborations',
    'konu': '/topic/derbi',
    'kultur': '/sport-culture',
    'topluluklar': '/communities',
    'topluluk': '/communities/k1',
    'topluluk-ozel': '/communities/k2',
    'hesap': '/settings/account',
    'mac-sohbet': '/match-room/1?title=Aston Villa – Leeds United',
    'asistan': '/ai-assistant',
    'oyun': '/game',
    'gorunum-profil': '/profile-customize',
    'taraftar-karti': '/fan-card',
    'haberler': '/news-hub',
    'eslesme': '/fan-match',
    'eslesmeler': '/fan-matches',
    'gorevler': '/missions',
    'basarim': '/achievements',
    'gunluk': '/daily-quests',
    'pasaport': '/fan-passport',
    'magaza': '/store',
    'kimlik': '/fan-identity',
    'qr': '/qr',
    'davet': '/referral',
    'moderasyon': '/moderation',
  };
  for (final e in yollar.entries) {
    for (final yazi in [1.0, 1.3]) {
      testWidgets('${e.key} ×$yazi', (t) async {
        await ekranAc(t, e.value, yazi: yazi);
        expect(t.takeException(), isNull);
        await resim(t, yazi == 1 ? e.key : '${e.key}-buyuk');
      });
    }
  }
  for (final ad in ['ana-sayfa', 'gonderi', 'mac', 'sohbet', 'profil', 'ayarlar', 'bildirimler', 'ara', 'topluluk', 'oyun', 'magaza', 'gorevler', 'fitness', 'taraftar-karti', 'destek']) {
    testWidgets('$ad koyu', (t) async {
      await ekranAc(t, yollar[ad]!, tema: Brightness.dark);
      expect(t.takeException(), isNull);
      await resim(t, '$ad-koyu');
    });
  }
}
