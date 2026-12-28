import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../deep_links/notification_route.dart';

/// BASEBALL yerel bildirim servisi.
///
/// Realtime açıkken mesaj/etkileşimler burada sistem bildirimi olarak gösterilir.
/// Uygulama tamamen kapalıyken anlık teslimat için FCM/APNs gibi gerçek push
/// taşıyıcısı gerekir; bu servis o push katmanının da aynı kanalı kullanmasını sağlar.
class LocalNotifications {
  LocalNotifications._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;
  static void Function(Map<String, dynamic> data)? _tapHandler;

  /// Sabit id sayesinde aynı güncelleme bildirimi üst üste yığılmaz ve
  /// kullanıcı kapattığında / güncel sürüm kurulduğunda kesin olarak silinebilir.
  static const int updateNotificationId = 904401;

  static Future<void> init() async {
    if (kIsWeb || _ready) return;
    const android = AndroidInitializationSettings('@drawable/ic_stat_baseball');
    const ios = DarwinInitializationSettings();
    await _plugin.initialize(
      settings: const InitializationSettings(android: android, iOS: ios),
      onDidReceiveNotificationResponse: (response) {
        final data = NotificationRoute.decode(response.payload);
        if (data.isNotEmpty) _tapHandler?.call(data);
      },
    );
    // Telefon bildirimi de bu kanaldan gelir; kanal önceden yoksa Android sessiz kanala düşürür.
    await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.createNotificationChannel(
      const AndroidNotificationChannel('baseball_general', 'Bildirimler', description: 'Mesaj, etkileşim ve maç bildirimleri', importance: Importance.high),
    );
    // Android bir kanalın sesini sonradan değiştirtmez; yeni ses yeni kanalla gelir, eskisi silinir.
    await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.deleteNotificationChannel(channelId: 'baseball_goal');
    await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.createNotificationChannel(
      AndroidNotificationChannel('baseball_goal_2', 'Takımımın golleri', description: 'Favori takımın gol atınca spikerin gol sesiyle gelir', importance: Importance.max, sound: const RawResourceAndroidNotificationSound('gooool'), vibrationPattern: Int64List.fromList([0, 250, 120, 250, 120, 600])),
    );
    _ready = true;
  }


  static void setTapHandler(void Function(Map<String, dynamic> data)? handler) {
    _tapHandler = handler;
  }

  /// İlk mobil açılış tamamlandıktan sonra OS bildirim iznini otomatik ister.
  /// Android/iOS güvenlik modeli gereği uygulama izni kendi kendine veremez;
  /// kullanıcı sistem penceresinde yalnızca bir kez "İzin ver"e dokunur.
  static Future<void> requestPermissionOnStartup() async {
    if (kIsWeb) return;
    await init();
    final prefs = await SharedPreferences.getInstance();
    const key = 'baseball_notification_permission_prompted_v2';
    if (prefs.getBool(key) == true) return;

    final status = await Permission.notification.status;
    if (!status.isGranted && !status.isPermanentlyDenied) {
      await Permission.notification.request();
    }
    await prefs.setBool(key, true);
  }

  /// Eski buildlerde güncelleme bildirimi rastgele id ile oluşturuluyordu ve
  /// yeni APK kurulunca notification shade'de kalabiliyordu. Build 44'e ilk
  /// geçişte yalnız bir kez BASEBALL'ın eski yerel bildirimlerini temizleriz.
  static Future<void> cleanupLegacyNotificationsOnce() async {
    if (kIsWeb) return;
    await init();
    final prefs = await SharedPreferences.getInstance();
    const key = 'baseball_local_notification_cleanup_build_44';
    if (prefs.getBool(key) == true) return;
    await _plugin.cancelAll();
    await prefs.setBool(key, true);
  }

  static const _qaChannel = AndroidNotificationDetails(
    'baseball_qa',
    'BASEBALL Test Bildirimleri',
    channelDescription: 'Moderasyon QA Lab ses/titreşim test kanalı',
    importance: Importance.max,
    priority: Priority.max,
    playSound: true,
    enableVibration: true,
  );

  static Future<void> showQaTest() async {
    if (kIsWeb) return;
    await init();
    await _plugin.show(
      id: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title: 'BASEBALL QA',
      body: 'Ses ve titreşim testi başarılıysa bu bildirimi duymalısın.',
      notificationDetails: const NotificationDetails(
        android: _qaChannel,
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentSound: true,
          presentBadge: true,
        ),
      ),
    );
  }

  static Future<void> show({
    required String title,
    required String body,
    int id = 0,
    Map<String, dynamic> data = const {},
    String? groupKey,
  }) async {
    if (kIsWeb) return;
    await init();
    await _plugin.show(
      id: id == 0 ? DateTime.now().millisecondsSinceEpoch ~/ 1000 : id,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'baseball_general',
          'Bildirimler',
          channelDescription: 'Mesaj, etkileşim ve maç bildirimleri',
          color: const Color(0xFF00264C),
          importance: Importance.high,
          priority: Priority.high,
          groupKey: groupKey,
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentSound: true,
          presentBadge: true,
        ),
      ),
      payload: data.isEmpty ? null : NotificationRoute.encode(data),
    );
  }

  static Future<void> cancelUpdate() async {
    if (kIsWeb) return;
    await init();
    await _plugin.cancel(id: updateNotificationId);
  }
}
