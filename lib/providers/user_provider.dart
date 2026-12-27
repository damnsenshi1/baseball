import 'dart:async';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../features/profile/data/profile_repository.dart';
import '../models/user_profile.dart';

final userProfileProvider =
    StateNotifierProvider<UserProfileNotifier, UserProfile>(
      (ref) => UserProfileNotifier(ref),
    );

class UserProfileNotifier extends StateNotifier<UserProfile> {
  final Ref _ref;
  StreamSubscription<AuthState>? _authSub;
  bool _disposed = false;
  UserProfileNotifier(this._ref) : super(const UserProfile()) {
    _authSub = Supabase.instance.client.auth.onAuthStateChange.listen((event) {
      final user = event.session?.user;
      if (user == null) {
        if (!_disposed) state = const UserProfile();
      } else {
        load();
      }
    });
    load();
  }

  @override
  void dispose() {
    _disposed = true;
    _authSub?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final profileRepository = _ref.read(profileRepositoryProvider);
      final profileData = await profileRepository.getCurrentProfile();
      if (profileData == null) { if (!_disposed) state = const UserProfile(); return; }
      final interests = await profileRepository.getUserInterests();
      final favoriteTeams = await profileRepository.reconcileFavoriteTeamsFromMirror();
      final favoriteLeagues = await profileRepository.getFavoriteLeagues();
      if (_disposed) return;
      state = UserProfile.fromMap({
        ...profileData,
        'interests': interests,
        'favorite_teams': favoriteTeams,
        'favorite_leagues': favoriteLeagues,
      });
    } catch (_) {
      if (!_disposed) state = const UserProfile();
    }
  }

  Future<void> saveProfile({
    required String displayName,
    required String username,
    required List<String> teams,
    required List<String> leagues,
    required List<String> interests,
    String? bio,
    String? avatarUrl,
    String? coverUrl,
    String? avatarFrame,
    String? profileTheme,
    String? mainSport,
    String? position,
    String? city,
  }) async {
    try {
      final profileRepository = _ref.read(profileRepositoryProvider);
      await profileRepository.updateProfile(
        displayName: displayName,
        username: username,
        onboardingCompleted: true,
        bio: bio,
        avatarUrl: avatarUrl,
        coverUrl: coverUrl,
        avatarFrame: avatarFrame ?? state.avatarFrame,
        profileTheme: profileTheme ?? state.profileTheme,
        mainSport: mainSport,
        position: position,
        city: city,
      );
      await profileRepository.saveUserInterests(interests);
      await profileRepository.saveFavoriteTeams(teams);
      await profileRepository.saveFavoriteLeagues(leagues);
     if (_disposed) return;
     state = state.copyWith(
  displayName: displayName,
  username: username,
  onboardingCompleted: true,
  favoriteTeams: teams,
  favoriteLeagues: leagues,
  interests: interests,
  bio: bio,
  avatarUrl: avatarUrl,
  coverUrl: coverUrl,
  avatarFrame: avatarFrame,
  profileTheme: profileTheme,
  mainSport: mainSport,
  position: position,
  city: city,
);
    } catch (_) {
      rethrow;
    }
  }

  Future<void> setTeamFavorite(String id, bool enabled) async {
    if (_disposed) return;
    final clean = id.trim();
    if (clean.isEmpty) return;
    final before = [...state.favoriteTeams];
    final x = [...before];
    final index = x.indexWhere((e) => e.trim().toLowerCase() == clean.toLowerCase());
    if (enabled && index < 0) {
      x.add(clean);
    } else if (!enabled && index >= 0) {
      x.removeAt(index);
    } else {
      return;
    }
    state = state.copyWith(favoriteTeams: x);
    try {
      await _ref.read(profileRepositoryProvider).setFavoriteTeam(clean, enabled);
    } catch (_) {
      if (!_disposed) state = state.copyWith(favoriteTeams: before);
      rethrow;
    }
  }

  Future<void> toggleTeam(String id) async {
    final exists = state.favoriteTeams.any((e) => e.trim().toLowerCase() == id.trim().toLowerCase());
    await setTeamFavorite(id, !exists);
  }

  Future<void> toggleLeague(String id) async {
    if (_disposed) return;
    final x = [...state.favoriteLeagues];
    x.contains(id) ? x.remove(id) : x.add(id);
    state = state.copyWith(favoriteLeagues: x);
  }

  void addPoints(int v) { if (!_disposed) state = state.copyWith(points: state.points + v); }

  void recordPrediction(bool correct) { if (_disposed) return; state = state.copyWith(
    points: state.points + (correct ? 10 : 0),
    correctPredictions: state.correctPredictions + (correct ? 1 : 0),
    totalPredictions: state.totalPredictions + 1,
  ); }
}
