import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

class ApkUpdateException implements Exception {
  const ApkUpdateException(this.message);
  final String message;
  @override
  String toString() => message;
}

class ApkUpdateDownloader {
  const ApkUpdateDownloader._();

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> downloadAndInstall({
    required String url,
    required void Function(int received, int total) onProgress,
    String expectedSha256 = '',
    int expectedSizeBytes = 0,
  }) async {
    if (!supported) {
      throw const ApkUpdateException(
        'Uygulama içi APK kurulumu yalnız Android’de destekleniyor.',
      );
    }
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      throw const ApkUpdateException('Güncelleme dosyasının bağlantısı geçersiz.');
    }

    // Android 8+ için uygulama bazlı APK kurulum izni. permission_handler
    // bu özel izin için doğrudan ilgili sistem ayarı ekranını açar.
    final installStatus = await Permission.requestInstallPackages.status;
    if (!installStatus.isGranted) {
      final requested = await Permission.requestInstallPackages.request();
      if (!requested.isGranted) {
        throw const ApkUpdateException(
          'BASEBALL güncellemeyi kurabilmek için “Bu kaynaktan uygulama yükle” iznine ihtiyaç duyuyor. İzni açıp tekrar dene.',
        );
      }
    }

    final client = http.Client();
    try {
      final request = http.Request('GET', uri)
        ..headers['Accept'] =
            'application/vnd.android.package-archive,application/octet-stream,*/*';
      final response = await client.send(request).timeout(const Duration(seconds: 25));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApkUpdateException(
          'Güncelleme dosyası indirilemedi (HTTP ${response.statusCode}).',
        );
      }

      final directory = await getTemporaryDirectory();
      final file = File('${directory.path}/BASEBALL-update.apk');
      if (await file.exists()) await file.delete();
      final sink = file.openWrite();
      var received = 0;
      final total = response.contentLength ?? expectedSizeBytes;
      try {
        await for (final chunk in response.stream) {
          sink.add(chunk);
          received += chunk.length;
          onProgress(received, total);
        }
      } finally {
        await sink.flush();
        await sink.close();
      }

      if (received <= 0) {
        throw const ApkUpdateException('İndirilen güncelleme dosyası boş.');
      }
      if (expectedSizeBytes > 0 && received != expectedSizeBytes) {
        await _safeDelete(file);
        throw ApkUpdateException(
          'Güncelleme dosyasının boyutu doğrulanamadı. Beklenen ${_mb(expectedSizeBytes)}, indirilen ${_mb(received)}.',
        );
      }

      final expectedHash = expectedSha256.trim().toLowerCase();
      if (expectedHash.isNotEmpty) {
        final digest = await sha256.bind(file.openRead()).first;
        final actualHash = digest.toString().toLowerCase();
        if (actualHash != expectedHash) {
          await _safeDelete(file);
          throw const ApkUpdateException(
            'Güncelleme dosyası güvenlik doğrulamasından geçemedi. Dosya kurulmadı.',
          );
        }
      }

      final result = await OpenFilex.open(
        file.path,
        type: 'application/vnd.android.package-archive',
      );
      if (result.type != ResultType.done) {
        final detail = result.message.trim();
        throw ApkUpdateException(
          detail.isEmpty
              ? 'Android kurulum ekranı açılamadı. BASEBALL için bilinmeyen uygulama yükleme iznini kontrol et.'
              : 'Android kurulum ekranı açılamadı: $detail',
        );
      }
    } on TimeoutException {
      throw const ApkUpdateException(
        'Güncelleme indirme isteği zaman aşımına uğradı. İnternet bağlantını kontrol edip tekrar dene.',
      );
    } on SocketException {
      throw const ApkUpdateException(
        'Güncelleme indirilemedi. İnternet bağlantını kontrol edip tekrar dene.',
      );
    } finally {
      client.close();
    }
  }

  static Future<void> _safeDelete(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  static String _mb(int bytes) => '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
