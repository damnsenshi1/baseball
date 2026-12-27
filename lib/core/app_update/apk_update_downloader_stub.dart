class ApkUpdateException implements Exception {
  const ApkUpdateException(this.message);
  final String message;
  @override
  String toString() => message;
}

class ApkUpdateDownloader {
  const ApkUpdateDownloader._();
  static bool get supported => false;

  static Future<void> downloadAndInstall({
    required String url,
    required void Function(int received, int total) onProgress,
    String expectedSha256 = '',
    int expectedSizeBytes = 0,
  }) async {
    throw const ApkUpdateException(
      'Uygulama içi APK kurulumu bu platformda desteklenmiyor.',
    );
  }
}
