import 'package:supabase_flutter/supabase_flutter.dart';

/// Şikâyet oluşturma için tek giriş noktası.
///
/// Eski/yeni backend şemaları arasında özellikle `reports.status` CHECK
/// kısıtları farklı olabildiği için status değeri client tarafından zorlanmaz;
/// veritabanının kendi default'u kullanılır. Böylece kullanıcı rapor gönderirken
/// kırmızı hata ekranına düşmez. Rapor tablosu yazılamazsa destek ticket'ı
/// güvenli fallback olarak yine oluşturulur.
class ReportService {
  ReportService([SupabaseClient? client]) : c = client ?? Supabase.instance.client;
  final SupabaseClient c;

  Future<String?> submit({
    required String targetType,
    required String targetId,
    required String reason,
    String details = '',
    Map<String, dynamic>? snapshot,
  }) async {
    final uid = c.auth.currentUser?.id;
    if (uid == null || targetId.trim().isEmpty) return null;

    final cleanType = targetType.trim().isEmpty ? 'content' : targetType.trim();
    final cleanReason = reason.trim().isEmpty ? 'Diğer' : reason.trim();
    final cleanDetails = details.trim();

    String? reportId;

    // V24.1 backend provides a security-definer report RPC so the client does
    // not have to guess legacy reports.status CHECK values or INSERT policies.
    // Keep direct inserts below as compatibility fallback for installations
    // where the SQL patch has not been applied yet.
    try {
      final value = await c.rpc('submit_content_report', params: {
        'p_target_type': cleanType,
        'p_target_id': targetId,
        'p_reason': cleanReason,
        'p_details': cleanDetails,
        'p_snapshot': snapshot ?? const <String, dynamic>{},
      });
      final parsed = value?.toString().trim() ?? '';
      if (parsed.isNotEmpty && parsed != 'null') reportId = parsed;
    } catch (_) {}

    final reportPayloads = <Map<String, dynamic>>[
      {
        'reporter_id': uid,
        'target_type': cleanType,
        'target_id': targetId,
        'reason': cleanReason,
        'details': cleanDetails,
        if (snapshot != null && snapshot.isNotEmpty) 'target_snapshot': snapshot,
      },
      {
        'reporter_id': uid,
        'target_type': cleanType,
        'target_id': targetId,
        'reason': cleanReason,
        'details': cleanDetails,
      },
      {
        'reporter_id': uid,
        'target_type': cleanType,
        'target_id': targetId,
        'reason': cleanReason,
      },
    ];

    if (reportId == null || reportId.isEmpty) {
      for (final payload in reportPayloads) {
        try {
          final row = await c.from('reports').insert(payload).select('id').single();
          reportId = row['id']?.toString();
          if (reportId != null && reportId.isNotEmpty) break;
        } catch (_) {
          // Opsiyonel kolon/RLS farkında bir sonraki daha küçük payload denenir.
        }
      }
    }

    final body = <String>[
      'Hedef: $cleanType • $targetId',
      'Sebep: $cleanReason',
      if (cleanDetails.isNotEmpty) 'Açıklama: $cleanDetails',
      if (snapshot != null && snapshot.isNotEmpty) 'İçerik özeti: ${_summary(snapshot)}',
    ].join('\n');

    // Yeni backend rapor insertinden sonra ticket'ı trigger ile oluşturabiliyor.
    // Önce bunu bul; yoksa aynı şikâyet için ikinci/üçüncü ticket üretme.
    String? ticketId;
    if (reportId != null) {
      try {
        final existing = await c
            .from('support_tickets')
            .select('id')
            .eq('report_id', reportId)
            .order('created_at', ascending: false)
            .limit(1)
            .maybeSingle();
        ticketId = existing?['id']?.toString();
      } catch (_) {
        // Eski şemada report_id olmayabilir.
      }
    }

    if (ticketId == null || ticketId.isEmpty) {
      final ticketPayloads = <Map<String, dynamic>>[
        {
          'user_id': uid,
          'category': 'Moderasyon',
          'subject': '$cleanType şikâyeti • $cleanReason',
          'body': body,
          'status': 'waiting_staff',
          'last_message_at': DateTime.now().toIso8601String(),
          if (reportId != null) 'report_id': reportId,
        },
        {
          'user_id': uid,
          'category': 'Moderasyon',
          'subject': '$cleanType şikâyeti • $cleanReason',
          'body': body,
          'status': 'waiting_staff',
          if (reportId != null) 'report_id': reportId,
        },
        {
          'user_id': uid,
          'category': 'Moderasyon',
          'subject': '$cleanType şikâyeti • $cleanReason',
          'body': body,
          'status': 'waiting_staff',
        },
      ];

      for (final payload in ticketPayloads) {
        try {
          final row = await c.from('support_tickets').insert(payload).select('id').single();
          ticketId = row['id']?.toString();
          if (ticketId != null && ticketId.isNotEmpty) break;
        } catch (_) {
          // Eski support şeması için fallback.
        }
      }

      if (ticketId != null && ticketId.isNotEmpty) {
        try {
          await c.from('support_ticket_messages').insert({
            'ticket_id': ticketId,
            'sender_id': uid,
            'body': body,
          });
        } catch (_) {}
      }
    }

    return reportId ?? (ticketId == null ? null : 'ticket:$ticketId');
  }

  String _summary(Map<String, dynamic> s) {
    for (final k in ['content', 'caption', 'bio', 'display_name', 'username', 'media_url']) {
      final v = s[k]?.toString().trim() ?? '';
      if (v.isNotEmpty) return v.length > 240 ? '${v.substring(0, 240)}…' : v;
    }
    return 'Bağlı içerik';
  }
}
