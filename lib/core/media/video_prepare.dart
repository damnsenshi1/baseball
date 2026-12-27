import 'dart:io';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:video_compress/video_compress.dart';

/// Depolama tek dosyada 50 MB kabul ediyor; pay bırakılır.
const maxVideoBytes = 48 * 1024 * 1024;

class PreparedVideo {
  const PreparedVideo(this.file, this.cover, this.ratio);
  final XFile file;
  final Uint8List? cover;
  final double? ratio;
}

class VideoTooLarge implements Exception {
  const VideoTooLarge(this.megabytes);
  final int megabytes;
  @override
  String toString() => 'Video küçültüldükten sonra da $megabytes MB. Daha kısa bir video seç.';
}

/// Telefonda çekilen büyük videoyu yüklemeden önce 720p'ye küçültür, kapak karesi alır.
Future<PreparedVideo> prepareVideo(XFile source, {void Function(double)? onProgress}) async {
  final sub = VideoCompress.compressProgress$.subscribe((p) => onProgress?.call((p / 100).clamp(0, 1).toDouble()));
  try {
    final info = await VideoCompress.getMediaInfo(source.path);
    var w = (info.width ?? 0).toDouble(), h = (info.height ?? 0).toDouble();
    final turned = (info.orientation ?? 0) % 180 != 0;
    if (turned) (w, h) = (h, w);
    final size = await source.length();
    var file = source;
    // Zaten küçükse kaliteyi boşuna düşürmeyiz.
    if (size > 12 * 1024 * 1024 || !source.path.toLowerCase().endsWith('.mp4')) {
      final out = await VideoCompress.compressVideo(source.path, quality: VideoQuality.Res1280x720Quality, includeAudio: true, deleteOrigin: false);
      final path = out?.path;
      if (path != null && out?.isCancel != true && await File(path).exists()) {
        final small = XFile(path, name: 'video.mp4');
        if (await small.length() < size) file = small;
      }
    }
    final left = await file.length();
    if (left > maxVideoBytes) throw VideoTooLarge((left / 1024 / 1024).round());
    final cover = await VideoCompress.getByteThumbnail(file.path, quality: 70, position: 300);
    return PreparedVideo(file, cover, w > 0 && h > 0 ? w / h : null);
  } finally {
    sub.unsubscribe();
  }
}

Future<void> cancelVideoPrepare() async {
  if (VideoCompress.isCompressing) await VideoCompress.cancelCompression();
}
