import 'package:flutter/material.dart';

class ReportInput {
  const ReportInput(this.reason, this.details);
  final String reason, details;
}

/// Mobilde AlertDialog yerine genişleyebilen premium bir bottom-sheet kullanır.
/// Küçük ekran/klavye durumunda taşma yapmaz.
Future<ReportInput?> showReportDialog(
  BuildContext context, {
  required String target,
  required List<String> reasons,
}) async {
  if (reasons.isEmpty) return null;
  return showModalBottomSheet<ReportInput>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => _ReportSheet(target: target, reasons: reasons),
  );
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({required this.target, required this.reasons});
  final String target;
  final List<String> reasons;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  late String reason = widget.reasons.first;
  final details = TextEditingController();

  @override
  void dispose() {
    details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return AnimatedPadding(
      duration: const Duration(milliseconds: 180),
      padding: EdgeInsets.fromLTRB(16, 4, 16, 16 + keyboard),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(Icons.shield_outlined, color: scheme.error),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${widget.target} bildir', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                      Text('Moderasyon ekibi inceleyecek', style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Text('Neden bildiriyorsun?', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in widget.reasons)
                  ChoiceChip(
                    label: Text(item),
                    selected: reason == item,
                    onSelected: (_) => setState(() => reason = item),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            TextField(
              controller: details,
              minLines: 3,
              maxLines: 6,
              maxLength: 1200,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Ek açıklama (isteğe bağlı)',
                hintText: 'Sorunun nerede olduğunu veya inceleme için yararlı ayrıntıyı yaz…',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.lock_outline_rounded, size: 18),
                  SizedBox(width: 8),
                  Expanded(child: Text('Bildirim durumu Destek & Taleplerim bölümünden takip edilebilir.')),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Vazgeç'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => Navigator.pop(context, ReportInput(reason, details.text.trim())),
                    icon: const Icon(Icons.send_rounded),
                    label: const Text('Gönder'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
