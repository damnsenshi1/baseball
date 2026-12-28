import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

/// Denemelerde gerçek oynatıcının yerine geçer: 87 saniyelik dikey video, ne istendiyse kaydeder.
class SahteVideo extends VideoPlayerPlatform {
  static final olaylar = <String>[];
  static Duration konum = Duration.zero;
  static double ses = -1, hiz = 1;
  static bool oynuyor = false;
  int _n = 0;

  @override
  Future<void> init() async {}
  @override
  Future<int?> create(DataSource dataSource) async => _n++;
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async => _n++;
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => Stream.value(VideoEvent(eventType: VideoEventType.initialized, duration: const Duration(seconds: 87), size: const Size(720, 1280), rotationCorrection: 0));
  @override
  Future<void> dispose(int playerId) async {}
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> play(int playerId) async => oynuyor = true;
  @override
  Future<void> pause(int playerId) async => oynuyor = false;
  @override
  Future<void> setVolume(int playerId, double volume) async => ses = volume;
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async => hiz = speed;
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async => konum = position;
  @override
  Future<Duration> getPosition(int playerId) async => konum;
  @override
  Widget buildView(int playerId) => const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF7FA8C9), Color(0xFF3E6B4A), Color(0xFF254A31)])), child: SizedBox.expand());
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => buildView(options.playerId);
}
