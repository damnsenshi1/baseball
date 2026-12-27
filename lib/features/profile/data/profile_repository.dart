import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../auth/helpers/auth_validators.dart';

final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => ProfileRepository(),
);

class ProfileRepository {
  final SupabaseClient _client = Supabase.instance.client;
  Future<Map<String, dynamic>?> getCurrentProfile() async {
    final u = _client.auth.currentUser;
    if (u == null) return null;
    var r = await _client
        .from('profiles')
        .select(
          'id,username,display_name,onboarding_completed,bio,avatar_url,cover_url,avatar_frame,profile_theme,team_badge,featured_player_card,is_private,dm_policy,main_sport,position,city,frozen_at',
        )
        .eq('id', u.id)
        .maybeSingle();
    if (r == null) {
      final m = u.userMetadata ?? {};
      final displayName = (m['display_name'] ??
              m['full_name'] ??
              m['name'] ??
              u.email?.split('@').first ??
              'BASEBALL Kullanıcısı')
          .toString()
          .trim();
      final avatar = (m['avatar_url'] ?? m['picture'] ?? '').toString().trim();
      await _client.from('profiles').insert({
        'id': u.id,
        'username': AuthValidators.normalizeUsername(
          (m['username'] ?? 'user_${u.id.substring(0, 8)}').toString(),
        ),
        'display_name': displayName,
        if (avatar.isNotEmpty) 'avatar_url': avatar,
      });
      r = await _client
          .from('profiles')
          .select(
            'id,username,display_name,onboarding_completed,bio,avatar_url,cover_url,avatar_frame,profile_theme,team_badge,featured_player_card,is_private,dm_policy,main_sport,position,city',
          )
          .eq('id', u.id)
          .single();
    }
    return Map<String, dynamic>.from(r);
  }

  Future<Map<String, dynamic>?> getProfileById(String id) async {
    final r = await _client
        .from('profiles')
        .select(
          'id,username,display_name,onboarding_completed,bio,avatar_url,cover_url,avatar_frame,profile_theme,team_badge,featured_player_card,is_private,dm_policy,main_sport,position,city',
        )
        .eq('id', id)
        .maybeSingle();
    return r == null ? null : Map<String, dynamic>.from(r);
  }

  Future<List<String>> _list(String table, String col) async {
    final u = _client.auth.currentUser;
    if (u == null) return [];
    final r = await _client.from(table).select(col).eq('user_id', u.id);
    return (r as List)
        .map((e) => (e[col] ?? '').toString())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  Future<List<String>> getUserInterests() => _list('user_interests', 'sport');
  Future<List<String>> getFavoriteTeams() async {
    final raw = await _list('user_favorite_teams', 'team');
    final seen = <String>{};
    final out = <String>[];
    for (final value in raw) {
      final clean = value.trim();
      if (clean.isEmpty) continue;
      final key = clean.toLowerCase();
      if (seen.add(key)) out.add(clean);
    }
    return out;
  }

  /// R16 öncesinde favori takımlar aynı anda hem user_favorite_teams hem de
  /// followed_entities içine yazılıyordu. Listeyi komple delete/insert eden eski
  /// akış hızlı seçimlerde yarışınca aynada 3 takım kalıp gerçek tabloda 1 takım
  /// kalabiliyordu. Eksik takımları gerçek tabloya taşır ve eski takım aynasını
  /// temizler; bundan sonra tek doğru kaynak user_favorite_teams'tir.
  Future<List<String>> reconcileFavoriteTeamsFromMirror() async {
    final u = _client.auth.currentUser;
    if (u == null) return [];
    final current = await getFavoriteTeams();
    final merged = <String>[...current];
    final seen = current.map((e) => e.trim().toLowerCase()).toSet();
    try {
      final rows = await _client
          .from('followed_entities')
          .select('entity_key,label')
          .eq('user_id', u.id)
          .eq('entity_type', 'team');
      for (final row in (rows as List)) {
        final map = Map<String, dynamic>.from(row as Map);
        final clean = (map['label'] ?? map['entity_key'] ?? '').toString().trim();
        if (clean.isEmpty) continue;
        final key = clean.toLowerCase();
        if (!seen.add(key)) continue;
        await _client
            .from('user_favorite_teams')
            .delete()
            .eq('user_id', u.id)
            .eq('team', clean);
        await _client.from('user_favorite_teams').insert({
          'user_id': u.id,
          'team': clean,
        });
        merged.add(clean);
      }
      await _client
          .from('followed_entities')
          .delete()
          .eq('user_id', u.id)
          .eq('entity_type', 'team');
    } catch (_) {
      // Eski/eksik backend'de mirror tablosuna erişilemese bile gerçek favoriler
      // kullanılmaya devam eder; kullanıcı teknik hata görmez.
    }
    return merged;
  }

  Future<void> setFavoriteTeam(String team, bool enabled) async {
    final u = _client.auth.currentUser;
    if (u == null) throw const AuthException('Oturum yok');
    final clean = team.trim();
    if (clean.isEmpty) return;

    // Takım bazında yaz. Listeyi komple delete/insert etmek hızlı çoklu
    // seçimlerde race condition oluşturup 3 seçimden yalnızca 1'ini bırakabiliyordu.
    await _client
        .from('user_favorite_teams')
        .delete()
        .eq('user_id', u.id)
        .eq('team', clean);
    if (enabled) {
      await _client.from('user_favorite_teams').insert({
        'user_id': u.id,
        'team': clean,
      });
    }
  }
  Future<List<String>> getFavoriteLeagues() =>
      _list('user_favorite_leagues', 'league');
  Future<void> _saveList(String table, String col, List<String> v) async {
    final u = _client.auth.currentUser;
    if (u == null) throw const AuthException('Oturum yok');
    await _client.from(table).delete().eq('user_id', u.id);
    if (v.isNotEmpty) {
      await _client
          .from(table)
          .insert(v.map((x) => {'user_id': u.id, col: x}).toList());
    }
  }

  Future<void> saveUserInterests(List<String> v) =>
      _saveList('user_interests', 'sport', v);
  Future<void> saveFavoriteTeams(List<String> v) =>
      _saveList('user_favorite_teams', 'team', v);
  Future<void> saveFavoriteLeagues(List<String> v) =>
      _saveList('user_favorite_leagues', 'league', v);
  Future<bool> isUsernameAvailable(
    String username, {
    String? excludeUserId,
  }) async {
    final n = AuthValidators.normalizeUsername(username);
    // Sunucu kendi kullanıcı adını boş sayar; excludeUserId yalnız oturumdaki kişi içindir.
    return await _client.rpc('username_available', params: {'p_username': n}) == true;
  }

  Future<void> updateProfile({
    required String displayName,
    String? username,
    bool? onboardingCompleted,
    String? bio,
    String? avatarUrl,
    String? coverUrl,
    String? avatarFrame,
    String? profileTheme,
    String? mainSport,
    String? position,
    String? city,
  }) async {
    final u = _client.auth.currentUser;
    if (u == null) throw const AuthException('Oturum yok');
    final x = <String, dynamic>{'id': u.id, 'display_name': displayName.trim()};
    if (username != null) {
      x['username'] = AuthValidators.normalizeUsername(username);
    }
    if (bio != null) x['bio'] = bio.trim();
    if (avatarUrl != null) x['avatar_url'] = avatarUrl;
    if (coverUrl != null) x['cover_url'] = coverUrl;
    if (avatarFrame != null) x['avatar_frame'] = avatarFrame;
    if (profileTheme != null) x['profile_theme'] = profileTheme;
    if (mainSport != null) x['main_sport'] = mainSport.trim().isEmpty ? null : mainSport.trim();
    if (position != null) x['position'] = position.trim().isEmpty ? null : position.trim();
    if (city != null) x['city'] = city.trim().isEmpty ? null : city.trim();
    if (onboardingCompleted != null) {
      x['onboarding_completed'] = onboardingCompleted;
    }
    await _client.from('profiles').upsert(x, onConflict: 'id');
    // Keep Auth metadata synchronized with the public profile. The stable user id
    // remains unchanged, so posts/follows/game stats keep their ownership.
    final metadata = <String, dynamic>{'display_name': displayName.trim()};
    if (username != null) metadata['username'] = AuthValidators.normalizeUsername(username);
    await _client.auth.updateUser(UserAttributes(data: metadata));
  }

  Future<String> uploadProfileImage({
    required Uint8List bytes,
    required String extension,
    required bool cover,
  }) async {
    final u = _client.auth.currentUser;
    if (u == null) throw const AuthException('Oturum yok');
    final ext = extension.toLowerCase().replaceAll('.', '');
    final path =
        '${u.id}/${cover ? 'cover' : 'avatar'}_${DateTime.now().millisecondsSinceEpoch}.${ext.isEmpty ? 'jpg' : ext}';
    await _client.storage
        .from('profile-media')
        .uploadBinary(
          path,
          bytes,
          fileOptions: const FileOptions(upsert: true),
        );
    return _client.storage.from('profile-media').getPublicUrl(path);
  }
}
