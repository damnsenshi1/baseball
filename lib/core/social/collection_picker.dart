import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/v23/v23_social_repository.dart';
import '../design/bb.dart';

/// Koleksiyon seçtirir; hiç yoksa "Kaydedilenler" açılır, yenisi de eklenebilir.
Future<Map<String, dynamic>?> pickCollection(BuildContext context, WidgetRef ref) async {
  final repo = ref.read(v23SocialRepositoryProvider);
  var list = await repo.collections();
  if (list.isEmpty) {
    await repo.createCollection('Kaydedilenler');
    list = await repo.collections();
  }
  if (!context.mounted || list.isEmpty) return null;
  final picked = await showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * .62),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Koleksiyona ekle', style: Theme.of(sheet).textTheme.titleLarge),
          const SizedBox(height: 8),
          Flexible(
            child: ListView(shrinkWrap: true, children: [
              for (final x in list) ListTile(leading: const Icon(Icons.bookmark_border_rounded), title: Text('${x['name'] ?? 'Koleksiyon'}'), subtitle: Text('${x['count'] ?? 0} kayıt'), onTap: () => Navigator.pop(sheet, x)),
              ListTile(leading: const Icon(Icons.add_rounded), title: const Text('Yeni koleksiyon'), onTap: () => Navigator.pop(sheet, const {'id': ''})),
            ]),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    ),
  );
  if (picked == null || '${picked['id']}'.isNotEmpty || !context.mounted) return picked;
  final name = await askText(context, title: 'Yeni koleksiyon', hint: 'Örneğin: Serbest vuruşlar', yes: 'Oluştur');
  if (name == null) return null;
  return {'id': await repo.createCollection(name), 'name': name};
}
