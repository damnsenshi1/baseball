import 'dart:typed_data';

import 'package:crop_your_image/crop_your_image.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

class ProfileImageSelection {
  const ProfileImageSelection({required this.bytes, required this.extension});

  final Uint8List bytes;
  final String extension;
}

/// Kamera/galeri seçiminden sonra kullanıcıya gerçek bir kırpma ekranı sunar.
/// Avatar 1:1, banner 8:3 oranında hazırlanır. Kaynak dosya uzantısına göre
/// filtre uygulamaz; ImagePicker/Crop tarafından okunabilen görseller kabul edilir.
class ProfileImageEditor {
  ProfileImageEditor._();

  static final ImagePicker _picker = ImagePicker();

  static Future<ProfileImageSelection?> pickAndCrop(
    BuildContext context, {
    required bool cover,
  }) async {
    final source = await _chooseSource(context, cover: cover);
    if (source == null || !context.mounted) return null;

    try {
      final picked = await _picker.pickImage(
        source: source,
        imageQuality: 92,
        maxWidth: cover ? 2400 : 1400,
        maxHeight: cover ? 1400 : 1400,
        preferredCameraDevice: cover ? CameraDevice.rear : CameraDevice.front,
      );
      if (picked == null || !context.mounted) return null;

      final originalBytes = await picked.readAsBytes();
      if (!context.mounted) return null;

      final cropped = await Navigator.of(context).push<Uint8List>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => _ProfileCropScreen(
            bytes: originalBytes,
            cover: cover,
          ),
        ),
      );
      if (cropped == null) return null;

      return ProfileImageSelection(
        bytes: cropped,
        extension: _detectExtension(cropped, fallback: _safeExtension(picked.name)),
      );
    } catch (error) {
      debugPrint('Profile image picker error: $error');
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              source == ImageSource.camera
                  ? 'Kamera açılamadı. Kamera iznini kontrol edip tekrar deneyebilirsin.'
                  : 'Galeri açılamadı. Fotoğraf erişimini kontrol edip tekrar deneyebilirsin.',
            ),
          ),
        );
      }
      return null;
    }
  }

  static Future<ImageSource?> _chooseSource(
    BuildContext context, {
    required bool cover,
  }) {
    return showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(cover ? 'Galeriden banner seç' : 'Galeriden fotoğraf seç'),
              subtitle: const Text('Seçtikten sonra kırpıp konumlandırabilirsin.'),
              onTap: () => Navigator.pop(sheet, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: Text(cover ? 'Kamerayla banner çek' : 'Kamerayla fotoğraf çek'),
              subtitle: const Text('Kamera izni yalnız bu seçeneği kullandığında istenir.'),
              onTap: () => Navigator.pop(sheet, ImageSource.camera),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  static String _detectExtension(Uint8List bytes, {required String fallback}) {
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47) {
      return 'png';
    }
    if (bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return 'jpg';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x46 &&
        bytes[8] == 0x57 && bytes[9] == 0x45 && bytes[10] == 0x42 && bytes[11] == 0x50) {
      return 'webp';
    }
    if (bytes.length >= 3 && bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46) {
      return 'gif';
    }
    return fallback;
  }

  static String _safeExtension(String name) {
    final clean = name.split('?').first;
    final dot = clean.lastIndexOf('.');
    if (dot < 0 || dot == clean.length - 1) return 'jpg';
    final ext = clean.substring(dot + 1).toLowerCase();
    if (!RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext)) return 'jpg';
    return ext;
  }
}

class _ProfileCropScreen extends StatefulWidget {
  const _ProfileCropScreen({required this.bytes, required this.cover});

  final Uint8List bytes;
  final bool cover;

  @override
  State<_ProfileCropScreen> createState() => _ProfileCropScreenState();
}

class _ProfileCropScreenState extends State<_ProfileCropScreen> {
  final CropController _controller = CropController();
  bool _cropping = false;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.cover ? 'Bannerı ayarla' : 'Profil fotoğrafını ayarla'),
        actions: [
          TextButton(
            onPressed: _cropping
                ? null
                : () {
                    setState(() {
                      _cropping = true;
                      _error = null;
                    });
                    _controller.crop();
                  },
            child: const Text('Kullan'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: widget.cover ? 8 : 20,
                  vertical: 12,
                ),
                child: Crop(
                  image: widget.bytes,
                  controller: _controller,
                  aspectRatio: widget.cover ? 8 / 3 : 1,
                  withCircleUi: !widget.cover,
                  interactive: true,
                  fixCropRect: true,
                  baseColor: Colors.black,
                  maskColor: Colors.black.withValues(alpha: .68),
                  progressIndicator: const Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  ),
                  filterQuality: FilterQuality.high,
                  scrollZoomSensitivity: .05,
                  onCropped: (result) {
                    switch (result) {
                      case CropSuccess(:final croppedImage):
                        if (mounted) Navigator.of(context).pop(croppedImage);
                      case CropFailure(:final cause):
                        if (mounted) {
                          setState(() {
                            _cropping = false;
                            _error = 'Görsel kırpılamadı. Başka bir fotoğraf deneyebilirsin.';
                          });
                          debugPrint('Profile crop error: $cause');
                        }
                    }
                  },
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton.filledTonal(
                        tooltip: 'Geri al',
                        onPressed: _cropping ? null : _controller.undo,
                        icon: const Icon(Icons.undo_rounded),
                      ),
                      const SizedBox(width: 10),
                      IconButton.filledTonal(
                        tooltip: 'Yinele',
                        onPressed: _cropping ? null : _controller.redo,
                        icon: const Icon(Icons.redo_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.cover
                        ? 'Sürükleyip yakınlaştırarak bannerın kadrajını ayarla.'
                        : 'Sürükle ve yakınlaştır. Daire içinde kalan bölüm profil fotoğrafın olur.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.error),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
