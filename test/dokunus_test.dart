import 'package:supabase_flutter/supabase_flutter.dart' show AuthChangeEvent, Supabase;
import 'package:sport_hub/features/privacy/security_screen.dart';
import 'package:sport_hub/features/auth/data/account_switcher.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sport_hub/features/monetization/monetization.dart';
import 'package:sport_hub/core/media/upload_queue.dart';
import 'package:sport_hub/core/music/music_picker.dart';
import 'package:sport_hub/core/music/music_service.dart';
import 'package:sport_hub/features/culture/sport_culture_screen.dart';
import 'package:sport_hub/features/feed/providers/feed_providers.dart';
import 'package:sport_hub/features/feed/widgets/post_media.dart';
import 'package:sport_hub/features/feed/widgets/video_parts.dart';
import 'package:sport_hub/features/live_scores/goal_celebration.dart';
import 'package:sport_hub/features/shop/shop_art.dart';
import 'package:sport_hub/features/stories/story_viewer.dart';

import 'destek/ornek_veri.dart';
import 'destek/sahte_ses.dart';
import 'destek/sahte_video.dart';
import 'destek/uygulama.dart';

/// Ekranların içinde dolaşan denemeler: pencere açılır, işlem yapılır, hata çıkmaz.
// Yerleşim kuralı ayrıca denenir.
void main() {
  test('reklam yalnızca aralıkta ve bir kez çıkar', () {
    const a = Sponsor(id: 'a', advertiser: 'A', body: 'a'), b = Sponsor(id: 'b', advertiser: 'B', body: 'b');
    final x = withSponsors([for (var i = 0; i < 30; i++) 'g$i'], const [a, b], 8);
    expect([for (final (i, e) in x.indexed) if (e is Sponsor) i], [8, 17]);
    expect(withSponsors(['g'], const [a], 8), ['g', a], reason: 'Kısa akışta reklam en sonda çıkar');
    expect(withSponsors(<String>[], const [a], 8), isEmpty);
  });

  LiveTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(uygulamayiKur);

  Future<void> dokun(WidgetTester t, Finder f, {int kez = 10}) async {
    await t.ensureVisible(f.first);
    await t.pump();
    await t.tap(f.first);
    await bekle(t, kez);
    expect(t.takeException(), isNull);
  }

  Future<void> sekme(WidgetTester t, String ad) async {
    for (var i = 0; i < 8 && find.text(ad).hitTestable().evaluate().isEmpty; i++) {
      await t.drag(find.byType(TabBar), const Offset(-180, 0));
      await bekle(t, 6);
    }
    await t.tap(find.text(ad).hitTestable().first);
    await bekle(t, 24);
  }

  void deneme(String ad, String yol, Future<void> Function(WidgetTester t) is_, {double yazi = 1.3}) => testWidgets(ad, (t) async {
        await ekranAc(t, yol, yazi: yazi);
        await is_(t);
        expect(t.takeException(), isNull);
      });

  deneme('kısa video: ses, sürükleme, durdurma, hız', '/reels', (t) async {
    await bekle(t, 20);
    await resim(t, 'pencere-video');
    expect(SahteVideo.ses, 1);
    await dokun(t, find.byTooltip('Sesi kapat'));
    expect(SahteVideo.ses, 0);
    await dokun(t, find.byTooltip('Sesi aç'));
    expect(SahteVideo.ses, 1);
    final serit = t.getRect(find.byType(VideoSeekBar).first);
    final g = await t.startGesture(Offset(serit.left + 40, serit.bottom - 11));
    await g.moveBy(const Offset(40, 0));
    await g.moveBy(const Offset(110, 0));
    await bekle(t, 4);
    await resim(t, 'pencere-video-sar');
    await g.up();
    await bekle(t, 6);
    expect(SahteVideo.konum.inSeconds, greaterThan(20));
    expect(SahteVideo.oynuyor, isTrue);
    await t.tapAt(const Offset(150, 300));
    await bekle(t, 12);
    expect(SahteVideo.oynuyor, isFalse);
    await resim(t, 'pencere-video-durdu');
    await t.tapAt(const Offset(150, 300));
    await bekle(t, 12);
    final h = await t.startGesture(const Offset(150, 300));
    await bekle(t, 14);
    expect(SahteVideo.hiz, 2);
    await resim(t, 'pencere-video-hizli');
    await h.up();
    await bekle(t, 6);
    expect(SahteVideo.hiz, 1);
    await dokun(t, find.text('Takip'), kez: 20);
    await resim(t, 'pencere-video-takip');
  });
  deneme('gönderide video: kırpılmaz, durur, sesi açılır', '/post/${post(3)}', (t) async {
    await bekle(t, 24);
    await resim(t, 'pencere-gonderi-video');
    expect(SahteVideo.ses, 0);
    await dokun(t, find.byTooltip('Sesi aç'));
    expect(SahteVideo.ses, 1);
    await t.tap(find.byType(FeedVideo));
    await bekle(t, 12);
    expect(SahteVideo.oynuyor, isFalse);
    expect(find.byTooltip('Tam ekran'), findsOneWidget);
    await dokun(t, find.byTooltip('Sesi kapat'));
  });
  deneme('kendi gönderinde yorumlar kapanır, yazı ve fotoğraf düzenlenir', '/post/${post(4)}', (t) async {
    final satir = sunucu.tables['posts']!.firstWhere((x) => x['id'] == post(4));
    await dokun(t, find.byTooltip('Gönderi seçenekleri'), kez: 14);
    await resim(t, 'pencere-gonderi-menu');
    await dokun(t, find.text('Yorumları kapat'), kez: 24);
    expect(satir['allow_comments'], isFalse);
    satir.addAll({'media_urls': [sunucu.tables['posts']!.first['media_urls'][0], sunucu.tables['posts']!.first['media_urls'][1]], 'media_url': sunucu.tables['posts']!.first['media_url'], 'media_type': 'image', 'media_ratio': 1.15});
    ProviderScope.containerOf(t.element(find.byType(Scaffold).first)).invalidate(postByIdProvider(post(4)));
    await bekle(t, 20);
    await dokun(t, find.byTooltip('Gönderi seçenekleri'), kez: 14);
    await dokun(t, find.text('Yazıyı ve fotoğrafları düzenle'), kez: 20);
    await resim(t, 'pencere-duzenle');
    await dokun(t, find.byTooltip('Fotoğrafı kaldır').last);
    await dokun(t, find.text('Beğeni sayısını gizle'));
    await dokun(t, find.text('Kaydet'), kez: 30);
    expect((satir['media_urls'] as List).length, 1);
    expect(satir['likes_hidden'], isTrue);
    await resim(t, 'pencere-duzenlendi');
    satir.addAll({'media_urls': <String>[], 'media_url': null, 'media_type': 'none', 'media_ratio': null, 'allow_comments': true, 'likes_hidden': false});
  });
  deneme('topluluk akışı: anket, etkinlik, yorum, paylaşım', '/communities/k1', (t) async {
    await bekle(t, 10);
    await resim(t, 'pencere-t-akis');
    await t.scrollUntilVisible(find.text('20.00'), 200, scrollable: find.byType(Scrollable).last);
    await t.tap(find.text('20.00'));
    await bekle(t, 8);
    await resim(t, 'pencere-t-anket');
    await t.tap(find.text('Etkinlik').first);
    await bekle(t, 24);
    await resim(t, 'pencere-t-etkinlik');
    await t.tap(find.text('Geliyorum'));
    await bekle(t, 12);
    await t.tap(find.textContaining('kişi geliyor'));
    await bekle(t, 20);
    expect(find.text('Gelenler'), findsOneWidget);
    await t.tapAt(const Offset(180, 80));
    await bekle(t, 14);
    await t.tap(find.text('Yorum yap'));
    await bekle(t, 20);
    await t.enterText(find.byType(TextField).last, 'Ben de varım');
    await t.tap(find.byTooltip('Gönder').last);
    await bekle(t, 16);
    expect(sunucu.tables['community_item_comments']!.last['body'], 'Ben de varım');
    await resim(t, 'pencere-t-yorum');
    await t.tapAt(const Offset(180, 40));
    await bekle(t, 16);
    await t.tap(find.text('Etkinlik aç'));
    await bekle(t, 20);
    await resim(t, 'pencere-t-etkinlik-ac');
    await t.enterText(find.byType(TextField).first, 'Birlikte maç izleme');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.scrollUntilVisible(find.text('Etkinliği aç'), 200, scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('Etkinliği aç'));
    await bekle(t, 24);
    expect(sunucu.tables['community_items']!.last['kind'], 'event');
  });
  deneme('şarkı aranır, başlangıcı seçilir, hikâyeye eklenir', '/story/create', (t) async {
    await bekle(t, 10);
    MusicTrack? secilen;
    showMusicPicker(t.element(find.byType(Scaffold).last)).then((v) => secilen = v);
    await bekle(t, 24);
    await resim(t, 'pencere-sarki');
    await dokun(t, find.text('Rock'), kez: 24);
    expect(find.text('Neon Tribün'), findsOneWidget);
    expect(find.text('Düdük'), findsNothing);
    expect(find.text('Paylaşılmaz'), findsNothing);
    await resim(t, 'pencere-sarki-liste');
    await t.tap(find.text('Neon Tribün'));
    await bekle(t, 20);
    await t.drag(find.byType(Slider), const Offset(60, 0));
    await bekle(t, 6);
    await resim(t, 'pencere-sarki-basla');
    await t.tap(find.text('Bu şarkıyı ekle'));
    await bekle(t, 20);
    expect(secilen!.start, greaterThan(20));
    expect(SahteSes.adres, 'https://sarki.test/1');
    expect(SahteSes.konum.inSeconds, secilen!.start);
    expect(SahteSes.caliyor, isFalse);
    expect(secilen!.licenseLabel, 'CC BY 4.0');
    expect(MusicTrack.read(secilen!.audioUrl, secilen!.title, secilen!.meta)!.start, secilen!.start);
  });
  deneme('hikâyede şarkının sanatçısı görünür', '/home', (t) async {
    await bekle(t, 10);
    await dokun(t, find.text('Emre'), kez: 24);
    await resim(t, 'pencere-sarki-hikaye');
    expect(SahteSes.konum.inSeconds, 42);
    expect(SahteSes.caliyor, isTrue);
    await t.tap(find.text('Neon Tribün, Deniz Kaya').first);
    await bekle(t, 16);
    expect(find.text('Lisans: CC BY 4.0'), findsOneWidget);
    expect(SahteSes.caliyor, isFalse);
    await resim(t, 'pencere-sarki-bilgi');
  });
  deneme('hikâye düzenlerken şarkı çalar, dokununca değişir ve kalkar', '/story/create', (t) async {
    await dokun(t, find.byTooltip('Yazı hikâyesi'));
    await t.enterText(find.byType(TextField).first, 'Maç günü');
    await t.pump();
    await dokun(t, find.text('Tamam'));
    await dokun(t, find.byTooltip('Şarkı ekle'), kez: 24);
    await t.tap(find.text('Rock'));
    await bekle(t, 24);
    await t.tap(find.text('Neon Tribün'));
    await bekle(t, 20);
    await t.tap(find.text('Bu şarkıyı ekle'));
    await bekle(t, 24);
    expect(SahteSes.adres, 'https://sarki.test/1');
    expect(SahteSes.caliyor, isTrue, reason: 'Eklenen şarkı düzenlerken çalmalı');
    await resim(t, 'pencere-hikaye-sarkili');
    await t.tap(find.byTooltip('Sesi kapat'));
    await bekle(t, 8);
    expect(SahteSes.caliyor, isFalse);
    await t.tap(find.byTooltip('Sesi aç'));
    await bekle(t, 12);
    expect(SahteSes.caliyor, isTrue);
    await t.tap(find.textContaining('Neon Tribün'));
    await bekle(t, 24);
    expect(find.text('Şarkıyı değiştir'), findsOneWidget);
    await resim(t, 'pencere-hikaye-sarki-ayar');
    await t.drag(find.byType(Slider), const Offset(60, 0));
    await bekle(t, 6);
    await t.tap(find.text('Kaydet'));
    await bekle(t, 24);
    expect(SahteSes.konum.inSeconds, greaterThan(5));
    expect(SahteSes.caliyor, isTrue);
    await t.tap(find.textContaining('Neon Tribün'));
    await bekle(t, 24);
    await t.tap(find.text('Kaldır'));
    await bekle(t, 24);
    expect(find.textContaining('Neon Tribün'), findsNothing);
    expect(SahteSes.caliyor, isFalse);
  });
  for (final (ad, yol) in [('akış', '/post/${post(1)}'), ('profil', '/user/$emre'), ('sohbet', '/messages/$emre')]) {
    deneme('hikâye halkası: $ad', yol, (t) async {
      await bekle(t, 16);
      final halka = find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Emre Mutlu hikâyesi');
      await resim(t, 'pencere-halka-$ad');
      expect(halka, findsWidgets);
      await t.tap(halka.first);
      await bekle(t, 24);
      expect(find.byType(StoryViewerScreen), findsOneWidget);
    });
  }
  deneme('hikâye halkası çerçeveyle birlikte görünür', '/user/$emre', (t) async {
    final kisi = sunucu.tables['profiles']!.firstWhere((x) => x['id'] == emre);
    addTearDown(() => kisi['avatar_frame'] = 'default');
    kisi['avatar_frame'] = 'fb_frame';
    await t.drag(find.byType(Scrollable).first, const Offset(0, 400));
    await bekle(t, 30);
    await resim(t, 'pencere-halka-cerceve');
    expect(find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Emre Mutlu hikâyesi'), findsOneWidget);
    expect(find.byType(FramedAvatar), findsOneWidget);
  });
  deneme('öne çıkan albüm kapağıyla görünür ve açılır', '/user/$ben', (t) async {
    await bekle(t, 24);
    await resim(t, 'pencere-one-cikan');
    await t.tap(find.text('Maç günleri'));
    await bekle(t, 24);
    expect(find.byType(StoryViewerScreen), findsOneWidget);
  });
  deneme('beni takip eden takipçilerimden çıkarılır', '/user/$emre', (t) async {
    final ilk = List.of(sunucu.tables['follows']!);
    addTearDown(() => sunucu.tables['follows'] = ilk);
    bool beni() => sunucu.tables['follows']!.any((x) => x['follower_id'] == emre && x['following_id'] == ben);
    if (!beni()) sunucu.tables['follows']!.add({'follower_id': emre, 'following_id': ben, 'created_at': ago(Duration.zero)});
    await bekle(t, 20);
    await t.tap(find.text('Takiptesin'));
    await bekle(t, 24);
    await resim(t, 'pencere-takip-birak');
    await t.tap(find.text('Takipten çık, o da beni bıraksın'));
    await bekle(t, 24);
    expect(beni(), isFalse);
    expect(sunucu.tables['follows']!.any((x) => x['follower_id'] == ben && x['following_id'] == emre), isFalse);
  });
  deneme('yönetim: şarkılar', '/moderation', (t) async {
    await sekme(t, 'Şarkılar');
    await resim(t, 'pencere-y-sarki');
    await t.tap(find.byTooltip('Şarkıyı kapat').last);
    await bekle(t, 12);
    await t.tap(find.text('Kapat'));
    await bekle(t, 16);
    expect(find.textContaining('3 paylaşımdan'), findsOneWidget);
  });
  deneme('takım seçilir, sayfası açılır', '/favorites', (t) async {
    await bekle(t, 10);
    await resim(t, 'pencere-takim-sec');
    expect(find.text('Beşiktaş'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Beşiktaş takımını tut'));
    await bekle(t, 14);
    expect(sunucu.tables['user_favorite_teams']!.last['team'], 'Beşiktaş');
    await t.enterText(find.byType(TextField), 'chel');
    await bekle(t, 24);
    expect(find.text('Chelsea'), findsOneWidget);
    await t.tap(find.text('Chelsea'));
    await bekle(t, 24);
    expect(find.text('Takımım yap'), findsOneWidget);
    sunucu.tables['user_favorite_teams']!.removeWhere((x) => x['team'] == 'Beşiktaş');
  });
  deneme('kültür: puan ve yorum', '/sport-culture', (t) async {
    await bekle(t, 8);
    await resim(t, 'pencere-kultur-ana');
    await dokun(t, find.byType(CulturePoster), kez: 20);
    await dokun(t, find.byTooltip('4 yıldız'));
    expect(sunucu.tables['culture_user_state']!.last['rating'], 4);
    await dokun(t, find.text('Yorum yaz'), kez: 16);
    await t.enterText(find.byType(TextField).last, 'Mutlaka izleyin');
    await dokun(t, find.text('Paylaş'), kez: 20);
    expect(sunucu.tables['culture_reviews']!.last['body'], 'Mutlaka izleyin');
    await resim(t, 'pencere-kultur-yorum');
  });
  deneme('yönetim: topluluklar ve kültür', '/moderation', (t) async {
    await sekme(t, 'Topluluklar');
    await resim(t, 'pencere-y-topluluk');
    expect(find.textContaining('Kurucu: Furkan'), findsOneWidget);
    await sekme(t, 'Kültür');
    await t.tap(find.text('Yapım ekle'));
    await bekle(t, 20);
    await t.enterText(find.byType(TextField).at(0), 'Rocky');
    await t.tap(find.text('Film'));
    await t.enterText(find.byType(TextField).at(1), 'Bir boksörün yükselişi.');
    await t.pump();
    await dokun(t, find.text('Kaydet'), kez: 24);
    expect(sunucu.tables['culture_items']!.last['title'], 'Rocky');
    await resim(t, 'pencere-y-kultur');
    sunucu.tables['culture_items']!.clear();
  });
  deneme('topluluk mesajı gönderilir', '/communities/k1', (t) async {
    await t.tap(find.text('Sohbet'));
    await bekle(t, 24);
    await t.enterText(find.byType(TextField).last, 'Ben gelirim');
    await t.pump();
    await dokun(t, find.byTooltip('Gönder'));
    expect(sunucu.tables['community_messages']!.last['body'], 'Ben gelirim');
    await dokun(t, find.byTooltip('Topluluk bilgisi'));
    expect(find.text('Katılmak isteyenler'), findsOneWidget);
    await resim(t, 'pencere-topluluk-bilgi');
  });
  deneme('topluluk kurma sayfası', '/communities', (t) async {
    await dokun(t, find.byTooltip('Topluluk kur'));
    await resim(t, 'pencere-topluluk-kur');
  });
  deneme('destek mesajı kaydedilir', '/support-center', (t) async {
    await dokun(t, find.text('Yeni mesaj yaz'));
    await t.enterText(find.byType(TextField).first, 'Deneme konusu');
    await t.enterText(find.byType(TextField).last, 'Bir öneri yazıyorum');
    await resim(t, 'pencere-destek');
    await dokun(t, find.text('Gönder'));
    expect(sunucu.tables['support_tickets']!.last['subject'], 'Deneme konusu');
  });
  deneme('süper kupa maçı görünür ve yönetilir', '/moderation', (t) async {
    await sekme(t, 'Maçlar');
    await resim(t, 'pencere-mac-yonetimi');
    expect(find.text('Fenerbahçe'), findsWidgets);
    await dokun(t, find.text('Maçı başlat').first, kez: 20);
    expect(sunucu.tables['extra_matches']!.first['phase'], 'h1');
    await resim(t, 'pencere-mac-canli');
    await dokun(t, find.byTooltip('Fenerbahçe gol').first, kez: 20);
    expect(sunucu.tables['extra_matches']!.first['away_score'], 1);
    sunucu.tables['extra_matches']!.first.addAll({'phase': 'pre', 'away_score': 0});
  });
  deneme('hikâye düzenleyici: yazı, çizim, çıkartma', '/story/create', (t) async {
    await dokun(t, find.byTooltip('Yazı hikâyesi'));
    await t.enterText(find.byType(TextField).first, 'Bugün maç var');
    await t.pump();
    await dokun(t, find.text('Tamam'));
    expect(find.text('Bugün maç var'), findsWidgets);
    await resim(t, 'pencere-hikaye-duzenle');
    await dokun(t, find.byTooltip('Çiz'));
    final g = await t.startGesture(const Offset(90, 200));
    for (var i = 1; i < 16; i++) {
      await g.moveBy(Offset(11, i.isEven ? 14 : -10));
      await t.pump();
    }
    await g.up();
    await t.pump();
    await resim(t, 'pencere-hikaye-cizim');
    await dokun(t, find.text('Tamam'));
    await dokun(t, find.byTooltip('Çıkartma ekle'));
    await resim(t, 'pencere-hikaye-cikartma');
    await dokun(t, find.text('Etiket'));
    await t.enterText(find.byType(TextField).last, 'derbi');
    await t.pump();
    await dokun(t, find.text('Ekle').last);
    expect(find.text('#derbi'), findsWidgets);
  });
  testWidgets('mesaj isteği kabul edilir', (t) async {
    final eski = sunucu.rpc['my_dm_requests']!;
    sunucu.rpc['my_dm_requests'] = (_) => [emre];
    await ekranAc(t, '/messages');
    expect(find.text('Mesaj istekleri'), findsOneWidget);
    await dokun(t, find.text('Mesaj istekleri'));
    await resim(t, 'pencere-istekler');
    await ekranAc(t, '/messages/$emre', yazi: 1.3);
    await resim(t, 'pencere-istek-sohbet');
    expect(find.text('Kabul et'), findsOneWidget);
    await dokun(t, find.text('Kabul et'), kez: 20);
    expect(sunucu.tables['dm_accepted']!.last['peer_id'], emre);
    expect(find.text('Mesaj yaz'), findsOneWidget);
    sunucu.rpc['my_dm_requests'] = eski;
  });
  deneme('yönetim: gönderiler, mağaza, oyunlar', '/moderation', (t) async {
    await sekme(t, 'Gönderiler');
    await resim(t, 'pencere-y-gonderi');
    await dokun(t, find.byTooltip('Yorumları kapat').first);
    await dokun(t, find.text('Kapat'), kez: 14);
    expect(find.text('Yorumları yönetim kapattı'), findsOneWidget);
    await sekme(t, 'Mağaza');
    await resim(t, 'pencere-y-magaza');
    await t.dragFrom(const Offset(180, 600), const Offset(0, -260));
    await bekle(t, 10);
    await dokun(t, find.text('Seri Halkası'), kez: 14);
    await t.enterText(find.byType(TextField).last, '180');
    await dokun(t, find.text('Kaydet'), kez: 20);
    expect(find.text('Seri Halkası güncellendi.'), findsOneWidget);
    await t.dragFrom(const Offset(180, 400), const Offset(0, 300));
    await bekle(t, 40);
    await dokun(t, find.text('Kendime puan ekle'), kez: 14);
    await dokun(t, find.text('Ekle'), kez: 20);
    await sekme(t, 'Oyunlar');
    await resim(t, 'pencere-y-soru');
    await dokun(t, find.textContaining('9,58'), kez: 20);
    await resim(t, 'pencere-y-soru-duzenle');
    await dokun(t, find.text('Kaydet'), kez: 20);
    await t.tap(find.text('Skorlar'));
    await bekle(t, 14);
    await resim(t, 'pencere-y-skor');
    await t.tap(find.byTooltip('Skoru sil'));
    await bekle(t, 10);
    await dokun(t, find.text('Sil'), kez: 14);
  });
  deneme('test merkezi: elle işaretleme listesi', '/moderation', (t) async {
    await sekme(t, 'Test Merkezi');
    await t.scrollUntilVisible(find.text('Telefonda dene ve işaretle'), 200, scrollable: find.byType(Scrollable).last);
    await bekle(t, 6);
    await dokun(t, find.text('Çalışıyor'));
    await resim(t, 'pencere-test-merkezi');
    expect(find.textContaining('1 tanesi çalışıyor'), findsOneWidget);
  });
  deneme('gelir yönetimi: anahtar, rapor ve yeni reklam', '/moderation', (t) async {
    await sekme(t, 'Gelir');
    await resim(t, 'pencere-gelir');
    await dokun(t, find.text('Reklamları göster'), kez: 10);
    expect(sunucu.tables['monetization']!.single['sponsors_on'], isTrue);
    sunucu.tables['monetization']!.single['sponsors_on'] = false;
    await dokun(t, find.text('Reklam ekle'), kez: 20);
    await t.enterText(find.byType(TextField).at(0), 'Yeni Spor');
    await t.enterText(find.byType(TextField).at(1), 'Kramponda indirim');
    await t.enterText(find.byType(TextField).at(3), 'java script');
    await t.scrollUntilVisible(find.text('Kaydet'), 300, scrollable: find.byType(Scrollable).first);
    await resim(t, 'pencere-reklam-form');
    await dokun(t, find.text('Kaydet'));
    expect(find.text('Geçerli bir bağlantı ya da telefon yaz.'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Bağlantı ya da telefon'), -300, scrollable: find.byType(Scrollable).first);
    await t.enterText(find.widgetWithText(TextField, 'Bağlantı ya da telefon'), 'ornek.com');
    await t.scrollUntilVisible(find.text('Kaydet'), 300, scrollable: find.byType(Scrollable).first);
    await dokun(t, find.text('Kaydet'), kez: 20);
    expect(sunucu.tables['sponsors']!.last['target'], 'https://ornek.com');
  }, yazi: 1);
  deneme('deneme reklamı tek dokunuşla açılır, Plus kendine verilir', '/moderation', (t) async {
    final verilen = <Map<String, dynamic>>[];
    sunucu.rpc['gift_plus'] = (b) {
      verilen.add(b);
      return '2027-01-04';
    };
    sunucu.rpc['staff_plus_list'] = (_) => [{'id': emre, 'name': 'Emre Mutlu', 'until': DateTime.now().add(const Duration(days: 7)).toIso8601String(), 'source': 'hediye'}];
    await sekme(t, 'Gelir');
    expect(find.text('Emre Mutlu'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Deneme reklamı göster'), 200, scrollable: find.byType(Scrollable).last);
    await bekle(t, 6);
    await resim(t, 'pencere-gelir-yeni');
    await t.tap(find.text('Deneme reklamı göster'));
    await bekle(t, 16);
    expect(sunucu.tables['sponsors']!.last['trial'], isTrue);
    expect(sunucu.tables['monetization']!.single['sponsors_on'], isTrue);
    sunucu.tables['monetization']!.single['sponsors_on'] = false;
    sunucu.tables['sponsors']!.removeLast();
    await t.scrollUntilVisible(find.text('Birine Plus hediye et'), -200, scrollable: find.byType(Scrollable).last);
    await bekle(t, 6);
    await t.tap(find.text('Birine Plus hediye et'));
    await bekle(t, 20);
    await t.tap(find.text('Kendime'));
    await bekle(t, 20);
    await t.tap(find.text('30 gün'));
    await bekle(t, 20);
    expect(verilen.single, {'p_user': ben, 'p_days': 30});
  }, yazi: 1);
  deneme('güvenlik ekranı oturumu döngüyle yenilemez', '/settings/security', (t) async {
    var yenileme = 0;
    final eski = sunucu.rpc['my_sessions'];
    addTearDown(() => sunucu.rpc['my_sessions'] = eski ?? (_) => []);
    sunucu.rpc['my_sessions'] = (_) {
      yenileme++;
      return [{'id': 'o1', 'is_current': true}];
    };
    final kendi = Supabase.instance.client.auth;
    final olay = <AuthChangeEvent>[];
    final abone = kendi.onAuthStateChange.skip(1).listen((e) => olay.add(e.event));
    ProviderScope.containerOf(t.element(find.byType(SecurityScreen))).invalidate(authScopeProvider);
    await bekle(t, 60);
    await abone.cancel();
    expect(olay, isEmpty, reason: 'Ekran oturum yenilememeli');
    expect(yenileme, lessThanOrEqualTo(3));
    expect(find.text('E-postayı değiştir'), findsOneWidget);
    await resim(t, 'pencere-guvenlik');
  });
  testWidgets('reklam akışta çıkar, gizlenir', (t) async {
    final eski = sunucu.rpc['my_monetization']!;
    sunucu.rpc['my_monetization'] = (_) => {'plus': false, 'plus_on': true, 'every': 1, 'sponsors': [{'id': 'sp1', 'advertiser': 'Deneme Halı Saha', 'body': 'Akşam maçına yer ayır.', 'image': '', 'button': 'Ara', 'target': 'tel:02580000000', 'places': ['akis', 'video', 'oyun']}]};
    await ekranAc(t, '/home');
    await t.scrollUntilVisible(find.byType(SponsorCard), 300, scrollable: find.byType(Scrollable).first);
    await bekle(t, 4);
    expect(find.text('Reklam'), findsOneWidget);
    await resim(t, 'pencere-reklam-akis');
    await dokun(t, find.byTooltip('Reklam seçenekleri'));
    await dokun(t, find.text('Bu reklamı gösterme'));
    expect(find.byType(SponsorCard), findsNothing);
    await ekranAc(t, '/game');
    await resim(t, 'pencere-reklam-oyun');
    sunucu.rpc['my_monetization'] = eski;
    expect(t.takeException(), isNull);
  });
  deneme('gizli kelime eklenir', '/settings/privacy', (t) async {
    await dokun(t, find.text('Gizli kelimeler'), kez: 20);
    await t.enterText(find.byType(TextField).first, 'spoiler, Kötü');
    await t.pump();
    await dokun(t, find.byTooltip('Ekle'));
    expect(sunucu.tables['comment_filters']!.last['words'], ['spoiler', 'kötü']);
    await resim(t, 'pencere-gizli-kelime');
  });
  deneme('kişi kısıtlanır', '/user/$emre', (t) async {
    await dokun(t, find.byIcon(Icons.more_horiz_rounded).first);
    await resim(t, 'pencere-profil-menu');
    await dokun(t, find.text('Kısıtla'));
    expect(sunucu.tables['user_restrictions']!.last['target_id'], emre);
    sunucu.tables['user_restrictions']!.clear();
  });
  deneme('mağaza: vitrin, üzerinde deneme, satın alma', '/store', (t) async {
    await resim(t, 'pencere-magaza');
    expect(find.text('Haftanın vitrini'), findsOneWidget);
    await dokun(t, find.text('Çerçeveler'));
    await t.scrollUntilVisible(find.text('Beyzbol Dikişi'), 200, scrollable: find.byType(Scrollable).first);
    await resim(t, 'pencere-magaza-2');
    await t.scrollUntilVisible(find.text('Lacivert-Sarı Halka'), -200, scrollable: find.byType(Scrollable).first);
    await dokun(t, find.text('Lacivert-Sarı Halka'), kez: 20);
    await resim(t, 'pencere-deneme');
    await dokun(t, find.text('200 puana al'));
    expect(find.text('200 puan harcanacak, 185 puanın kalacak.'), findsOneWidget);
    await dokun(t, find.text('Al'), kez: 6);
    await resim(t, 'pencere-alindi');
    await bekle(t, 30);
  }, yazi: 1);
  deneme('puan yetmeyen ürün satılmaz', '/store', (t) async {
    await dokun(t, find.text('Çerçeveler'));
    await t.scrollUntilVisible(find.text('Kral Tacı'), 300, scrollable: find.byType(Scrollable).first);
    await dokun(t, find.text('Kral Tacı'), kez: 20);
    await resim(t, 'pencere-tac');
    expect(find.text('385 / 2400 puan. 2015 puan daha gerekiyor.'), findsOneWidget);
  });
  deneme('antrenman eklenir', '/fitness', (t) async {
    await dokun(t, find.text('Antrenman ekle'));
    await resim(t, 'pencere-antrenman');
    await dokun(t, find.text('Ekle').last);
    expect(find.text('Takım antrenmanı'), findsOneWidget);
  });
  deneme('ana sayfadan bölümlere ve gündeme gidilir', '/home', yazi: 1, (t) async {
    await dokun(t, find.text('Futbol').first);
    await dokun(t, find.text('Gündem'));
    await resim(t, 'pencere-gundem');
    await dokun(t, find.text('Sana özel'));
    // Haberler yüklenince sayfa uzar; kısayollar için başa dönülür.
    for (var i = 0; i < 6 && find.text('Keşfet').hitTestable().evaluate().isEmpty; i++) {
      await t.drag(find.byType(CustomScrollView).first, const Offset(0, 500));
      await bekle(t, 4);
    }
    await dokun(t, find.text('Keşfet'));
    expect(find.text('Mağaza'), findsOneWidget);
    await dokun(t, find.text('Mağaza'));
    expect(find.text('Çerçeveler'), findsWidgets);
  });
  deneme('takipçi çıkarılır', '/connections/$ben/followers', (t) async {
    await dokun(t, find.text('Çıkar'));
    await resim(t, 'pencere-takipci');
    await dokun(t, find.text('Çıkar').last);
    expect(find.text('Henüz takipçi yok.'), findsOneWidget);
  });
  deneme('gol kutlaması', '/home', yazi: 1, (t) async {
    GoalCelebration.show(t.state<NavigatorState>(find.byType(Navigator).first).overlay!, 'Chelsea gol attı: Coventry City 0–2 Chelsea, 57. dakika. Cole Palmer', sound: false);
    await bekle(t, 22);
    expect(find.text('Coventry City 0–2 Chelsea, 57. dakika. Cole Palmer'), findsOneWidget);
    await resim(t, 'pencere-gol');
    await bekle(t, 50);
    expect(find.byType(GoalCelebration), findsNothing);
  });
  deneme('paylaşım arka planda sürer, iptal edilir', '/home', yazi: 1.3, (t) async {
    final queue = ProviderScope.containerOf(t.element(find.byType(UploadStrip))).read(uploadQueueProvider.notifier);
    var shared = false;
    queue.add(UploadTask('Videon paylaşıldı', (ref, task) async {
      task.step('Video hazırlanıyor', .4);
      await Future<void>.delayed(const Duration(seconds: 2));
      task.check();
      shared = true;
    }));
    await bekle(t, 3);
    expect(find.text('Video hazırlanıyor, %40'), findsOneWidget);
    await resim(t, 'pencere-yukleme');
    await dokun(t, find.text('İptal et'), kez: 30);
    expect(shared, isFalse);
    expect(find.text('İptal et'), findsNothing);
    queue.add(UploadTask('Videon paylaşıldı', (ref, task) async => throw Exception('bağlantı')));
    await bekle(t, 3);
    expect(find.text('Yeniden dene'), findsOneWidget);
    await dokun(t, find.text('Vazgeç'));
  });
  deneme('arama sonuç verir', '/search', (t) async {
    await t.tap(find.byType(TextField));
    await t.enterText(find.byType(TextField), 'emre');
    await bekle(t, 24);
    expect(find.text('Emre Mutlu'), findsWidgets);
    await resim(t, 'pencere-arama');
  });
  deneme('spor bilgisi oynanır', '/game', (t) async {
    await t.scrollUntilVisible(find.text('Sporcuyu bul'), 200, scrollable: find.byType(Scrollable).first);
    await bekle(t, 8);
    await dokun(t, find.text('Sporcuyu bul'));
    await resim(t, 'pencere-soru');
    for (var i = 0; i < 3; i++) {
      await t.tap(find.text('Usain Bolt'));
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      await bekle(t, 3);
    }
    expect(find.text('Yeniden oyna'), findsOneWidget);
  });
  for (final (ad, hamle) in [
    ('Penaltı', (WidgetTester t) => t.flingFrom(const Offset(180, 600), const Offset(50, -190), 1500)),
    ('Frikik', (WidgetTester t) => t.flingFrom(const Offset(170, 600), const Offset(30, -190), 1300)),
    ('Kaleci', (WidgetTester t) => t.dragFrom(const Offset(180, 500), const Offset(60, -60))),
    ('Beyzbol vuruşu', (WidgetTester t) => t.tapAt(const Offset(180, 500))),
    ('Basket atışı', (WidgetTester t) => t.flingFrom(const Offset(180, 640), const Offset(0, -180), 1500)),
  ]) {
    deneme('$ad açılır ve oynanır', '/game', (t) async {
      if (ad == 'Penaltı') await resim(t, 'pencere-oyunlar');
      await t.ensureVisible(find.text(ad));
      await bekle(t, 8);
      await dokun(t, find.text(ad), kez: 20);
      await dokun(t, find.text('Zor'));
      expect(find.text('Skorun 3 ile çarpılır.'), findsOneWidget);
      await resim(t, 'pencere-$ad-giris');
      await dokun(t, find.text('Başla'));
      await bekle(t, 20);
      await hamle(t);
      await bekle(t, 6);
      await resim(t, 'pencere-$ad');
      await bekle(t, 30);
      await resim(t, 'pencere-$ad-2');
      await dokun(t, find.byTooltip('Kapat'));
      expect(find.text('Oyundan çıkılsın mı?'), findsOneWidget);
      await dokun(t, find.text('Çık'), kez: 20);
      expect(find.text('Oyunlar'), findsWidgets);
    }, yazi: 1);
  }
  deneme('haftanın sıralaması', '/game', (t) async {
    await t.scrollUntilVisible(find.text('Haftanın sıralaması'), 200, scrollable: find.byType(Scrollable).first);
    await bekle(t, 8);
    await dokun(t, find.text('Haftanın sıralaması'), kez: 20);
    expect(find.text('Sen'), findsOneWidget);
    await resim(t, 'pencere-siralama');
  });
  deneme('refleks oyunu', '/game', (t) async {
    await t.scrollUntilVisible(find.text('Refleks'), 200, scrollable: find.byType(Scrollable).first);
    await dokun(t, find.text('Refleks'));
    await t.tap(find.text('Hazır mısın?'));
    await bekle(t, 2);
    expect(find.text('Bekle'), findsOneWidget);
    await t.tap(find.text('Bekle'));
    await bekle(t, 2);
    expect(find.text('Erken bastın'), findsOneWidget);
  });
  deneme('eş sporcu geçilir', '/fan-match', (t) async => dokun(t, find.text('Geç')));
  deneme('çıkış sorusu', '/settings', (t) async {
    await t.scrollUntilVisible(find.text('Çıkış yap'), 300, scrollable: find.byType(Scrollable).first);
    await dokun(t, find.text('Çıkış yap'));
    expect(find.text('Çıkış yapılsın mı?'), findsOneWidget);
    await dokun(t, find.text('Vazgeç'));
  });
  deneme('yardımcı yer gösterir', '/ai-assistant', (t) async {
    await t.enterText(find.byType(TextField), 'bildirimleri nasıl kapatırım');
    await dokun(t, find.byTooltip('Sor'));
    expect(find.text('Beni götür'), findsOneWidget);
  });
  deneme('koleksiyon oluşturulur', '/collections', (t) async {
    await dokun(t, find.byTooltip('Yeni koleksiyon'));
    await t.enterText(find.byType(TextField), 'Antrenman fikirleri');
    await dokun(t, find.text('Oluştur'));
    expect(sunucu.tables['content_collections']!.last['name'], 'Antrenman fikirleri');
  });
}
