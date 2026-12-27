import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Kullanıcıya özel SharedPreferences anahtarları.
/// Tüm kullanıcı verisi `u::<userId>::<key>` formatında saklanır,
/// böylece hesap değişince veriler asla karışmaz.
class UserPrefs {
  UserPrefs._();

  static String? get currentUserId =>
      Supabase.instance.client.auth.currentUser?.id;

  static String scopedKey(String key, {String? userId}) {
    final uid = userId ?? currentUserId ?? 'anon';
    return 'u::$uid::$key';
  }

  static Future<SharedPreferences> get _prefs =>
      SharedPreferences.getInstance();

  static Future<String?> getString(String key) async =>
      (await _prefs).getString(scopedKey(key));

  static Future<void> setString(String key, String value) async =>
      (await _prefs).setString(scopedKey(key), value);

  static Future<bool?> getBool(String key) async =>
      (await _prefs).getBool(scopedKey(key));

  static Future<void> setBool(String key, bool value) async =>
      (await _prefs).setBool(scopedKey(key), value);

  static Future<int?> getInt(String key) async =>
      (await _prefs).getInt(scopedKey(key));

  static Future<void> setInt(String key, int value) async =>
      (await _prefs).setInt(scopedKey(key), value);

  static Future<double?> getDouble(String key) async =>
      (await _prefs).getDouble(scopedKey(key));

  static Future<void> setDouble(String key, double value) async =>
      (await _prefs).setDouble(scopedKey(key), value);

  static Future<List<String>?> getStringList(String key) async =>
      (await _prefs).getStringList(scopedKey(key));

  static Future<void> setStringList(String key, List<String> value) async =>
      (await _prefs).setStringList(scopedKey(key), value);

  static Future<void> remove(String key) async =>
      (await _prefs).remove(scopedKey(key));

  /// Eski (kullanıcıya bağlı olmayan) global anahtarları temizler.
  /// Hesap karışması bug'ının kaynağı olan paylaşılan anahtarlar burada silinir.
  static Future<void> clearLegacyGlobalKeys() async {
    final p = await _prefs;
    const legacy = [
      'favorites',
      'theme',
      'theme_pack',
      'notifications',
      'notify_follow',
      'notify_like',
      'notify_comment',
      'notify_message',
      'notify_match',
    ];
    for (final k in legacy) {
      await p.remove(k);
    }
  }
}
