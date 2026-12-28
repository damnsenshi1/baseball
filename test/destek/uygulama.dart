import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:audioplayers_platform_interface/audioplayers_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:sport_hub/core/music/music_service.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sport_hub/core/design/app_theme.dart';
import 'package:sport_hub/router/app_router.dart';
import 'package:sport_hub/services/free_sports_api.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:visibility_detector/visibility_detector.dart';

import 'ornek_veri.dart';
import 'sahte_sunucu.dart';
import 'sahte_ses.dart';
import 'sahte_video.dart';

class _Storage extends LocalStorage {
  const _Storage(this.session);
  final String? session;
  @override
  Future<void> initialize() async {}
  @override
  Future<String?> accessToken() async => session;
  @override
  Future<bool> hasAccessToken() async => session != null;
  @override
  Future<void> persistSession(String s) async {}
  @override
  Future<void> removePersistedSession() async {}
}

String _jwt(Map<String, Object> m) => [{'alg': 'HS256', 'typ': 'JWT'}, m].map((x) => base64Url.encode(utf8.encode(jsonEncode(x))).replaceAll('=', '')).join('.') + '.aW16YQ';

late FakeBackend sunucu;

/// Canlı bağlantı ve fotoğraflar için makinedeki küçük sunucu.
Future<int> _yerelSunucu() async {
  final srv = await HttpServer.bind('127.0.0.1', 0);
  final foto = File('test/destek/ornek.jpg').readAsBytesSync();
  srv.listen((r) async {
    if (WebSocketTransformer.isUpgradeRequest(r)) {
      final ws = await WebSocketTransformer.upgrade(r);
      ws.listen((m) {
        final x = jsonDecode('$m');
        if (x is Map) ws.add(jsonEncode({'topic': x['topic'], 'event': 'phx_reply', 'ref': x['ref'], 'payload': {'status': 'ok', 'response': {'postgres_changes': <Object>[]}}}));
      }, onError: (_) {});
      return;
    }
    if (r.uri.path.endsWith('.jpg')) {
      r.response
        ..headers.contentType = ContentType('image', 'jpeg')
        ..add(foto);
    } else {
      r.response.statusCode = 404;
    }
    await r.response.close();
  });
  return srv.port;
}

Future<void> uygulamayiKur({bool girisli = true}) async {
  HttpOverrides.global = null;
  VideoPlayerPlatform.instance = SahteVideo();
  AudioplayersPlatformInterface.instance = SahteSes();
  GlobalAudioplayersPlatformInterface.instance = SahteGenelSes();
  VisibilityDetectorController.instance.updateInterval = Duration.zero;
  final port = await _yerelSunucu();
  final gecici = Directory.systemTemp.createTempSync('ekran').path;
  SharedPreferences.setMockInitialValues({'u::$ben::oyun_sesi': false});
  for (final ch in ['plugins.flutter.io/path_provider', 'xyz.luan/audioplayers', 'xyz.luan/audioplayers.global', 'com.llfbandit.record/messages', 'flutter.baseflow.com/permissions/methods', 'video_compress', 'dev.fluttercommunity.plus/share']) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(ch), (_) async => ch.contains('path_provider') ? gecici : null);
  }
  for (final (family, files) in [
    ('Barlow', ['Barlow-Regular', 'Barlow-Medium', 'Barlow-SemiBold', 'Barlow-Bold']),
    ('BarlowCondensed', ['BarlowCondensed-SemiBold', 'BarlowCondensed-Bold']),
  ]) {
    final l = FontLoader(family);
    for (final f in files) {
      l.addFont(File('assets/fonts/$f.ttf').readAsBytes().then((b) => ByteData.sublistView(b)));
    }
    await l.load();
  }
  final icons = File('${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(icons.readAsBytes().then((b) => ByteData.sublistView(b)))).load();
  final exp = DateTime.now().add(const Duration(days: 30)).millisecondsSinceEpoch ~/ 1000;
  sunucu = ornekSunucu('http://127.0.0.1:$port');
  final oturum = <String, dynamic>{
              'access_token': _jwt({'sub': ben, 'exp': exp, 'role': 'authenticated'}), 'token_type': 'bearer', 'expires_in': 2592000, 'expires_at': exp, 'refresh_token': 'x',
              'user': {'id': ben, 'aud': 'authenticated', 'email': 'ornek@ornek.test', 'created_at': '2026-01-01T00:00:00Z', 'app_metadata': <String, Object>{}, 'user_metadata': {'username': 'senshi'}},
            };
  if (girisli) sunucu.oturum = oturum;
  final istemci = sunucu.client();
  FreeSportsApi.fetch = istemci.get;
  MusicService.fetch = istemci.get;
  await Supabase.initialize(
    url: 'http://127.0.0.1:$port',
    publishableKey: 'sb_publishable_deneme',
    httpClient: sunucu.client(),
    authOptions: FlutterAuthClientOptions(
      autoRefreshToken: false,
      detectSessionInUri: false,
      localStorage: _Storage(!girisli
          ? null
          : jsonEncode(oturum)),
    ),
  );
}

final _kare = GlobalKey();

/// Bir yolu 360×800 telefonda açar, taşma ya da hata varsa deneme kalır.
Future<void> ekranAc(WidgetTester t, String yol, {Object? extra, Brightness tema = Brightness.light, double yazi = 1, Size boy = const Size(360, 800)}) async {
      HttpOverrides.global = null;
      await t.binding.setSurfaceSize(boy);
      t.view
        ..devicePixelRatio = 2
        ..physicalSize = boy * 2
        ..padding = const FakeViewPadding(top: 56, bottom: 48)
        ..viewPadding = const FakeViewPadding(top: 56, bottom: 48);
      final kap = ProviderContainer();
      addTearDown(kap.dispose);
      final yon = kap.read(routerProvider)..go(yol, extra: extra);
      await t.pumpWidget(RepaintBoundary(
        key: _kare,
        child: UncontrolledProviderScope(
          container: kap,
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: appTheme(tema),
            locale: const Locale('tr'),
            supportedLocales: const [Locale('tr'), Locale('en')],
            localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
            routerConfig: yon,
            builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(yazi)), child: w!),
          ),
        ),
      ));
      await bekle(t);
    }

Future<void> bekle(WidgetTester t, [int kez = 14]) async {
  for (var i = 0; i < kez; i++) {
    await t.pump(const Duration(milliseconds: 60));
    await Future<void>.delayed(const Duration(milliseconds: 15));
  }
}

/// EKRAN_KLASORU verilirse ekranın resmini oraya yazar.
Future<void> resim(WidgetTester t, String ad) async {
  final k = Platform.environment['EKRAN_KLASORU'];
  if (k == null) return;
  final b = _kare.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final img = await b.toImage(pixelRatio: 2);
  final d = await img.toByteData(format: ui.ImageByteFormat.png);
  File('$k/$ad.png').writeAsBytesSync(d!.buffer.asUint8List());
}
