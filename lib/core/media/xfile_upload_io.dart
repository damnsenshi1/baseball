import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'media_name.dart';

String _contentType(String ext) => switch (ext.toLowerCase()) {
  'mp4' => 'video/mp4',
  'mov' => 'video/quicktime',
  'm4v' => 'video/x-m4v',
  'webm' => 'video/webm',
  'png' => 'image/png',
  'webp' => 'image/webp',
  'gif' => 'image/gif',
  _ => 'image/jpeg',
};

Future<String> uploadXFileToStorage({
  required XFile file,
  required String bucket,
  required String folder,
  required String extension,
  required int maxBytes,
}) async {
  final nativeFile = File(file.path);
  if (!await nativeFile.exists()) throw StateError('Seçilen dosya artık erişilebilir değil.');
  final size = await nativeFile.length();
  if (size > maxBytes) throw StateError('Dosya izin verilen boyutu aşıyor.');
  final client = Supabase.instance.client;
  final user = client.auth.currentUser;
  if (user == null) throw const AuthException('Kullanıcı oturumu bulunamadı.');
  final ext = extension.replaceAll('.', '').toLowerCase();
  final path = '${folder.trim().isEmpty ? user.id : folder}/${mediaName()}.$ext';
  await client.storage.from(bucket).upload(
    path,
    nativeFile,
    fileOptions: FileOptions(upsert: false, contentType: _contentType(ext), cacheControl: '31536000'),
  );
  return client.storage.from(bucket).getPublicUrl(path);
}
