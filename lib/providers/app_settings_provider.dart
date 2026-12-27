import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/session/user_prefs.dart';

/// Kullanılabilir tema paketleri (Modül 2).
class ThemePacks {
  ThemePacks._();
  static const baseball = 'baseball';
  static const neon = 'neon';
  static const amoled = 'amoled';
  static const morGece = 'mor_gece';
  static const stadyum = 'stadyum';
  static const minimal = 'minimal';

  static const all = [baseball, neon, amoled, morGece, stadyum, minimal];

  static String label(String id) => switch (id) {
        neon => 'Neon',
        amoled => 'AMOLED',
        morGece => 'Mor Gece',
        stadyum => 'Stadyum',
        minimal => 'Minimal',
        _ => 'BASEBALL',
      };

  static Color seed(String id) => switch (id) {
        neon => const Color(0xFF00E5FF),
        amoled => const Color(0xFF00C853),
        morGece => const Color(0xFF5B21B6),
        stadyum => const Color(0xFF00A86B),
        minimal => const Color(0xFF455A64),
        // Eski tema paketleri geriye dönük destekleniyor.
        'fb_theme' => const Color(0xFF163B8C),
        'gs_theme' => const Color(0xFFC8102E),
        'bjk_theme' => const Color(0xFF222222),
        'stadium_lights' => const Color(0xFF00A86B),
        'night_stand' => const Color(0xFF5B21B6),
        _ => const Color(0xFF4F8CFF),
      };
}

/// Animasyon yoğunluğu tercihi.
enum AnimationLevel { none, reduced, full }

class AppSettings {
  final ThemeMode themeMode;
  final bool notifications,
      followNotifications,
      followedPostNotifications,
      likeNotifications,
      commentNotifications,
      messageNotifications,
      matchNotifications,
      matchStartingNotifications,
      matchStartedNotifications,
      goalNotifications,
      opponentGoalNotifications,
      halftimeNotifications,
      redCardNotifications,
      matchEndNotifications;
  final String themePack;
  final int accentColor; // 0 => tema paketinin varsayılanı
  final String cardStyle; // 'rounded' | 'sharp' | 'glass'
  final AnimationLevel animationLevel;
  final double textScale;
  final bool spoilerMode; // Modül 27: skor gizleme
  final bool dataSaver; // Modül 29: veri tasarrufu
  final String languageCode; // Global uygulama dili

  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.notifications = true,
    this.followNotifications = true,
    this.followedPostNotifications = true,
    this.likeNotifications = true,
    this.commentNotifications = true,
    this.messageNotifications = true,
    this.matchNotifications = true,
    this.matchStartingNotifications = true,
    this.matchStartedNotifications = true,
    this.goalNotifications = true,
    this.opponentGoalNotifications = true,
    this.halftimeNotifications = true,
    this.redCardNotifications = true,
    this.matchEndNotifications = true,
    this.themePack = ThemePacks.baseball,
    this.accentColor = 0,
    this.cardStyle = 'rounded',
    this.animationLevel = AnimationLevel.full,
    this.textScale = 1.0,
    this.spoilerMode = false,
    this.dataSaver = false,
    this.languageCode = 'tr',
  });

  Color get seedColor =>
      accentColor != 0 ? Color(accentColor) : ThemePacks.seed(themePack);

  bool get amoled => themePack == ThemePacks.amoled;

  AppSettings copyWith({
    ThemeMode? themeMode,
    bool? notifications,
    bool? followNotifications,
    bool? followedPostNotifications,
    bool? likeNotifications,
    bool? commentNotifications,
    bool? messageNotifications,
    bool? matchNotifications,
    bool? matchStartingNotifications,
    bool? matchStartedNotifications,
    bool? goalNotifications,
    bool? opponentGoalNotifications,
    bool? halftimeNotifications,
    bool? redCardNotifications,
    bool? matchEndNotifications,
    String? themePack,
    int? accentColor,
    String? cardStyle,
    AnimationLevel? animationLevel,
    double? textScale,
    bool? spoilerMode,
    bool? dataSaver,
    String? languageCode,
  }) =>
      AppSettings(
        themeMode: themeMode ?? this.themeMode,
        notifications: notifications ?? this.notifications,
        followNotifications: followNotifications ?? this.followNotifications,
        followedPostNotifications:
            followedPostNotifications ?? this.followedPostNotifications,
        likeNotifications: likeNotifications ?? this.likeNotifications,
        commentNotifications:
            commentNotifications ?? this.commentNotifications,
        messageNotifications:
            messageNotifications ?? this.messageNotifications,
        matchNotifications: matchNotifications ?? this.matchNotifications,
        matchStartingNotifications:
            matchStartingNotifications ?? this.matchStartingNotifications,
        matchStartedNotifications:
            matchStartedNotifications ?? this.matchStartedNotifications,
        goalNotifications: goalNotifications ?? this.goalNotifications,
        opponentGoalNotifications:
            opponentGoalNotifications ?? this.opponentGoalNotifications,
        halftimeNotifications:
            halftimeNotifications ?? this.halftimeNotifications,
        redCardNotifications:
            redCardNotifications ?? this.redCardNotifications,
        matchEndNotifications:
            matchEndNotifications ?? this.matchEndNotifications,
        themePack: themePack ?? this.themePack,
        accentColor: accentColor ?? this.accentColor,
        cardStyle: cardStyle ?? this.cardStyle,
        animationLevel: animationLevel ?? this.animationLevel,
        textScale: textScale ?? this.textScale,
        spoilerMode: spoilerMode ?? this.spoilerMode,
        dataSaver: dataSaver ?? this.dataSaver,
        languageCode: languageCode ?? this.languageCode,
      );
}

/// Ayarlar kullanıcıya özel saklanır (UserPrefs) — hesap değişince
/// UserScopeGuard bu provider'ı invalidate eder ve yeni kullanıcının
/// ayarları yüklenir.
class AppSettingsNotifier extends StateNotifier<AppSettings> {
  AppSettingsNotifier() : super(const AppSettings()) {
    load();
  }

  Future<void> load() async {
    final t = await UserPrefs.getString('theme');
    final settings = AppSettings(
      themeMode: t == 'light'
          ? ThemeMode.light
          : t == 'dark'
              ? ThemeMode.dark
              : ThemeMode.system,
      notifications: await UserPrefs.getBool('notifications') ?? true,
      followNotifications: await UserPrefs.getBool('notify_follow') ?? true,
      followedPostNotifications:
          await UserPrefs.getBool('notify_followed_posts') ?? true,
      likeNotifications: await UserPrefs.getBool('notify_like') ?? true,
      commentNotifications: await UserPrefs.getBool('notify_comment') ?? true,
      messageNotifications: await UserPrefs.getBool('notify_message') ?? true,
      matchNotifications: await UserPrefs.getBool('notify_match') ?? true,
      matchStartingNotifications:
          await UserPrefs.getBool('notify_match_starting') ?? true,
      matchStartedNotifications:
          await UserPrefs.getBool('notify_match_started') ?? true,
      goalNotifications: await UserPrefs.getBool('notify_goal') ?? true,
      opponentGoalNotifications:
          await UserPrefs.getBool('notify_opponent_goal') ?? true,
      halftimeNotifications:
          await UserPrefs.getBool('notify_halftime') ?? true,
      redCardNotifications:
          await UserPrefs.getBool('notify_red_card') ?? true,
      matchEndNotifications:
          await UserPrefs.getBool('notify_match_end') ?? true,
      themePack:
          await UserPrefs.getString('theme_pack') ?? ThemePacks.baseball,
      accentColor: await UserPrefs.getInt('accent_color') ?? 0,
      cardStyle: await UserPrefs.getString('card_style') ?? 'rounded',
      animationLevel: AnimationLevel.values[
          (await UserPrefs.getInt('animation_level') ??
                  AnimationLevel.full.index)
              .clamp(0, AnimationLevel.values.length - 1)],
      textScale: await UserPrefs.getDouble('text_scale') ?? 1.0,
      spoilerMode: await UserPrefs.getBool('spoiler_mode') ?? false,
      dataSaver: await UserPrefs.getBool('data_saver') ?? false,
      languageCode: await UserPrefs.getString('language_code') ?? 'tr',
    );
    if (!mounted) return;
    state = settings;
  }

  Future<void> setTheme(ThemeMode m) async {
    state = state.copyWith(themeMode: m);
    await UserPrefs.setString('theme', m.name);
  }

  Future<void> setThemePack(String v) async {
    state = state.copyWith(themePack: v);
    await UserPrefs.setString('theme_pack', v);
  }

  Future<void> setAccentColor(Color? c) async {
    final value = c?.toARGB32() ?? 0;
    state = state.copyWith(accentColor: value);
    await UserPrefs.setInt('accent_color', value);
  }

  Future<void> setCardStyle(String v) async {
    state = state.copyWith(cardStyle: v);
    await UserPrefs.setString('card_style', v);
  }

  Future<void> setAnimationLevel(AnimationLevel v) async {
    state = state.copyWith(animationLevel: v);
    await UserPrefs.setInt('animation_level', v.index);
  }

  Future<void> setTextScale(double v) async {
    state = state.copyWith(textScale: v);
    await UserPrefs.setDouble('text_scale', v);
  }

  Future<void> setSpoilerMode(bool v) async {
    state = state.copyWith(spoilerMode: v);
    await UserPrefs.setBool('spoiler_mode', v);
  }

  Future<void> setDataSaver(bool v) async {
    state = state.copyWith(dataSaver: v);
    await UserPrefs.setBool('data_saver', v);
  }

  Future<void> setLanguage(String code) async {
    const supported = {'tr', 'en', 'de', 'es'};
    final safe = supported.contains(code) ? code : 'tr';
    state = state.copyWith(languageCode: safe);
    await UserPrefs.setString('language_code', safe);
  }

  Future<void> toggleNotifications() async {
    await setNotification('all', !state.notifications);
  }

  Future<void> setNotification(String k, bool v) async {
    switch (k) {
      case 'follow':
        state = state.copyWith(followNotifications: v);
        await UserPrefs.setBool('notify_follow', v);
      case 'following_posts':
        state = state.copyWith(followedPostNotifications: v);
        await UserPrefs.setBool('notify_followed_posts', v);
      case 'like':
        state = state.copyWith(likeNotifications: v);
        await UserPrefs.setBool('notify_like', v);
      case 'comment':
        state = state.copyWith(commentNotifications: v);
        await UserPrefs.setBool('notify_comment', v);
      case 'message':
        state = state.copyWith(messageNotifications: v);
        await UserPrefs.setBool('notify_message', v);
      case 'match':
        state = state.copyWith(matchNotifications: v);
        await UserPrefs.setBool('notify_match', v);
      case 'match_starting':
        state = state.copyWith(matchStartingNotifications: v);
        await UserPrefs.setBool('notify_match_starting', v);
      case 'match_started':
        state = state.copyWith(matchStartedNotifications: v);
        await UserPrefs.setBool('notify_match_started', v);
      case 'goal':
        state = state.copyWith(goalNotifications: v);
        await UserPrefs.setBool('notify_goal', v);
      case 'opponent_goal':
        state = state.copyWith(opponentGoalNotifications: v);
        await UserPrefs.setBool('notify_opponent_goal', v);
      case 'halftime':
        state = state.copyWith(halftimeNotifications: v);
        await UserPrefs.setBool('notify_halftime', v);
      case 'red_card':
        state = state.copyWith(redCardNotifications: v);
        await UserPrefs.setBool('notify_red_card', v);
      case 'match_end':
        state = state.copyWith(matchEndNotifications: v);
        await UserPrefs.setBool('notify_match_end', v);
      default:
        state = state.copyWith(notifications: v);
        await UserPrefs.setBool('notifications', v);
    }
  }
}

final appSettingsProvider =
    StateNotifierProvider<AppSettingsNotifier, AppSettings>(
  (ref) => AppSettingsNotifier(),
);
