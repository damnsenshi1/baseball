import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/data/account_switcher.dart';
import '../qa/qa_diagnostics.dart';
import 'user_prefs.dart';

/// Aktif kullanıcının id'si. Auth durumu değiştikçe güncellenir.
final currentUserIdProvider = Provider<String?>((ref) {
  final auth = ref.watch(authScopeProvider);
  return auth.valueOrNull ?? Supabase.instance.client.auth.currentUser?.id;
});

/// Auth değişimini yalnız gözlemler. Kullanıcıya özel provider'lar doğrudan
/// [authScopeProvider]'ı izlediği için burada büyük bir provider grafiğini
/// manuel invalidate etmiyoruz.
///
/// Önceki toplu invalidation, route/Overlay teardown ile aynı frame'e denk
/// geldiğinde Flutter'ın `_dependents.isEmpty` assertion'ını tetikleyebiliyordu.
/// Auth-scope bağımlılığı Riverpod'un provider'ları doğal sırayla yeniden
/// kurmasını sağlar ve aynı zamanda hesaplar arası cache sızıntısını önler.
final userScopeGuardProvider = Provider<UserScopeGuard>((ref) {
  final guard = UserScopeGuard();
  guard.start();
  ref.onDispose(guard.dispose);
  return guard;
});

class UserScopeGuard {
  StreamSubscription<AuthState>? _sub;
  String? _lastUserId;

  void start() {
    _lastUserId = Supabase.instance.client.auth.currentUser?.id;
    UserPrefs.clearLegacyGlobalKeys();
    _sub = Supabase.instance.client.auth.onAuthStateChange.listen((event) {
      final userId = event.session?.user.id;
      if (userId == _lastUserId) return;
      QaDiagnostics.markEvent(
        'auth scope: ${_lastUserId ?? 'null'} → ${userId ?? 'null'}',
      );
      _lastUserId = userId;
      // Provider'lar authScopeProvider üzerinden kendileri yeniden hesaplanır.
      // Burada ref.invalidate çağrısı özellikle yapılmaz.
    });
  }

  void dispose() {
    _sub?.cancel();
  }
}
