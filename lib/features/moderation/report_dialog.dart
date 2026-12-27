import 'package:flutter/material.dart';

import '../../core/design/bb.dart';
import 'report_service.dart';

class ReportInput {
  const ReportInput(this.reason, this.details);
  final String reason, details;
}

const _general = ['İstenmeyen içerik', 'Taciz ya da hakaret', 'Nefret söylemi', 'Uygunsuz içerik', 'Dolandırıcılık', 'Başka bir neden'];

/// Nedeni sorar, ekibe iletir ve sonucu söyler.
Future<void> reportContent(BuildContext context, {required String target, required String type, required String id, Map<String, dynamic>? snapshot}) async {
  final r = await showReportDialog(context, target: target, reasons: _general);
  if (r == null) return;
  String? ok;
  try {
    ok = await ReportService().submit(targetType: type, targetId: id, reason: r.reason, details: r.details, snapshot: snapshot);
  } catch (_) {}
  if (context.mounted) showMessage(context, ok == null ? 'Şikâyet gönderilemedi. Bağlantını kontrol et.' : 'Şikâyetin ekibe ulaştı.');
}

Future<ReportInput?> showReportDialog(BuildContext context, {required String target, required List<String> reasons}) async =>
    reasons.isEmpty ? null : showModalBottomSheet<ReportInput>(context: context, isScrollControlled: true, useSafeArea: true, builder: (_) => _ReportSheet(target: target, reasons: reasons));

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({required this.target, required this.reasons});
  final String target;
  final List<String> reasons;
  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  String? _reason;
  final _details = TextEditingController();

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Sorun nedir?', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text('Şikâyetini yalnızca ekibimiz görür. Sonucu Yardım ve destek ekranından izlersin.', style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 8),
            for (final r in widget.reasons) ListTile(contentPadding: EdgeInsets.zero, title: Text(r), trailing: Icon(r == _reason ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded), onTap: () => setState(() => _reason = r)),
            const SizedBox(height: 8),
            TextField(controller: _details, minLines: 2, maxLines: 5, maxLength: 1000, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(hintText: 'Eklemek istediğin bir şey varsa yaz', counterText: '')),
            const SizedBox(height: 16),
            FilledButton(onPressed: _reason == null ? null : () => Navigator.pop(context, ReportInput(_reason!, _details.text.trim())), child: const Text('Şikâyeti gönder')),
          ]),
        ),
      );
}
