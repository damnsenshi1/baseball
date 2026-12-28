import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image_picker/image_picker.dart';
import 'package:video_compress/video_compress.dart';

import 'faststart.dart';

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

class VideoCancelled implements Exception {
  const VideoCancelled();
}

bool _cancelled = false;

/// Telefonda çekilen büyük videoyu yüklemeden önce 720p'ye küçültür, kapak karesi alır.
Future<PreparedVideo> prepareVideo(XFile source, {void Function(double)? onProgress}) async {
  _cancelled = false;
  final sub = VideoCompress.compressProgress$.subscribe((p) => onProgress?.call((p / 100).clamp(0, 1).toDouble()));
  try {
    final info = await VideoCompress.getMediaInfo(source.path);
    // Bir dakikayı geçen video 540p'ye iner; yoksa mobil internette geç açılıyor.
    final long = (info.duration ?? 0) > 60000;
    final size = await source.length();
    var file = source;
    // Zaten küçükse kaliteyi boşuna düşürmeyiz.
    if (size > 20 * 1024 * 1024 || !source.path.toLowerCase().endsWith('.mp4')) {
      final out = await VideoCompress.compressVideo(source.path, quality: long ? VideoQuality.Res960x540Quality : VideoQuality.Res1280x720Quality, includeAudio: true, deleteOrigin: false);
      if (_cancelled || out?.isCancel == true) throw const VideoCancelled();
      final path = out?.path;
      if (path != null && await File(path).exists()) {
        final small = XFile(path, name: 'video.mp4');
        if (await small.length() < size) file = small;
      }
    }
    if (_cancelled) throw const VideoCancelled();
    final left = await file.length();
    if (left > maxVideoBytes) throw VideoTooLarge((left / 1024 / 1024).round());
    final cover = await VideoCompress.getByteThumbnail(file.path, quality: 70, position: 300);
    if (!file.path.toLowerCase().endsWith('.mov')) {
      final fast = await faststart(File(file.path), '${Directory.systemTemp.path}/hizli-${DateTime.now().microsecondsSinceEpoch}.mp4');
      if (fast.path != file.path) file = XFile(fast.path, name: 'video.mp4');
    }
    return PreparedVideo(file, cover, await _ratioOf(cover));
  } finally {
    sub.unsubscribe();
  }
}

/// Boy en oranı kapaktan okunur: döndürülmüş telefon videosunda dosyadaki en ve
/// boy, ekranda görünenle aynı olmayabiliyor.
Future<double?> _ratioOf(Uint8List? cover) async {
  if (cover == null) return null;
  try {
    final b = await ui.ImmutableBuffer.fromUint8List(cover), d = await ui.ImageDescriptor.encoded(b);
    final r = d.width / d.height;
    d.dispose();
    b.dispose();
    return r;
  } catch (_) {
    return null;
  }
}

Future<void> cancelVideoPrepare() async {
  _cancelled = true;
  if (VideoCompress.isCompressing) await VideoCompress.cancelCompression();
}
