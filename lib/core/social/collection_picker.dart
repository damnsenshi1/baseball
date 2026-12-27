import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/v23/v23_social_repository.dart';

/// Opens the universal BASEBALL collection picker. If the account has no
/// collection yet, a default "Kaydedilenler" collection is created once.
Future<Map<String, dynamic>?> pickCollection(BuildContext context, WidgetRef ref) async {
  var collections = await ref.read(v23SocialRepositoryProvider).collections();
  if (collections.isEmpty) {
    await ref.read(v23SocialRepositoryProvider).createCollection('Kaydedilenler');
    collections = await ref.read(v23SocialRepositoryProvider).collections();
  }
  if (!context.mounted || collections.isEmpty) return null;
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * .62),
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
              title: Text('Koleksiyona ekle', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
              subtitle: Text('Post, Reels, haber ve Spor Kültürü aynı koleksiyonda tutulabilir.'),
            ),
            for (final x in collections)
              ListTile(
                leading: const CircleAvatar(child: Icon(Icons.bookmark_outline_rounded)),
                title: Text((x['name'] ?? 'Koleksiyon').toString()),
                subtitle: Text('${x['count'] ?? 0} kayıt'),
                onTap: () => Navigator.pop(sheet, x),
              ),
          ],
        ),
      ),
    ),
  );
}
