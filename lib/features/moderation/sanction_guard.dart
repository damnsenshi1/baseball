import 'package:supabase_flutter/supabase_flutter.dart';

/// Client-side release guard for write actions.
///
/// The database should remain the ultimate authority, but keeping this check in
/// every composer makes mute/suspend/ban take effect immediately in the UI as
/// well, including older deployments whose policies are still being upgraded.
class SanctionGuard {
  SanctionGuard([SupabaseClient? client])
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  Future<Map<String, dynamic>?> activeWriteSanction() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null || uid.isEmpty) return null;

    try {
      final rows = List<Map<String, dynamic>>.from(
        await _client
            .from('user_sanctions')
            .select('id,user_id,action,reason,active,ends_at,created_at')
            .eq('user_id', uid)
            .eq('active', true)
            .inFilter('action', const ['mute', 'suspend', 'ban'])
            .order('created_at', ascending: false)
            .limit(10) as List,
      );

      final now = DateTime.now().toUtc();
      for (final row in rows) {
        final action = (row['action'] ?? '').toString().toLowerCase();
        final end = DateTime.tryParse((row['ends_at'] ?? '').toString());
        final permanent = action == 'ban' && end == null;
        if (permanent || end == null || end.toUtc().isAfter(now)) return row;

        // Expired rows must not keep a user blocked in the client. Cleanup is
        // best-effort because older RLS policies may not allow the user update.
        try {
          await _client
              .from('user_sanctions')
              .update({'active': false})
              .eq('id', row['id']);
        } catch (_) {}
      }
    } catch (_) {
      // Fail open here: legacy installations can have a different sanctions
      // schema. Server-side RLS/RPC remains authoritative where available.
    }
    return null;
  }

  Future<void> ensureCanWrite() async {
    final sanction = await activeWriteSanction();
    if (sanction == null) return;

    final action = (sanction['action'] ?? '').toString().toLowerCase();
    final reason = (sanction['reason'] ?? '').toString().trim();
    final end = DateTime.tryParse((sanction['ends_at'] ?? '').toString());
    final until = end == null ? '' : ' (${end.toLocal().day}.${end.toLocal().month}.${end.toLocal().year} tarihine kadar)';

    final label = switch (action) {
      'mute' => 'Hesabın geçici olarak susturuldu',
      'suspend' => 'Hesabın geçici olarak askıya alındı',
      'ban' => 'Hesabın kısıtlandı',
      _ => 'Bu işlem şu anda kullanılamıyor',
    };
    throw SanctionWriteException(
      '$label$until${reason.isEmpty ? '' : '. Neden: $reason'}',
      action: action,
    );
  }
}

class SanctionWriteException implements Exception {
  const SanctionWriteException(this.message, {required this.action});
  final String message;
  final String action;

  @override
  String toString() => message;
}
