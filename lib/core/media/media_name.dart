import 'dart:math';

final _random = Random.secure();

/// Tahmin edilemeyen dosya adı. Bağlantıyı bilmeyen, dosyayı deneyerek bulamaz.
String mediaName() => '${DateTime.now().millisecondsSinceEpoch}-${[for (var i = 0; i < 16; i++) _random.nextInt(256).toRadixString(16).padLeft(2, '0')].join()}';
