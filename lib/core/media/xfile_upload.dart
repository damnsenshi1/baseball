import 'package:image_picker/image_picker.dart';

import 'xfile_upload_stub.dart'
    if (dart.library.io) 'xfile_upload_io.dart' as implementation;

/// Uploads an [XFile] without forcing native Android/iOS files into one huge
/// Uint8List. On web the browser API still provides bytes, but native builds
/// stream the file from disk through the Supabase storage client.
Future<String> uploadXFileToStorage({
  required XFile file,
  required String bucket,
  required String folder,
  required String extension,
  required int maxBytes,
}) => implementation.uploadXFileToStorage(
      file: file,
      bucket: bucket,
      folder: folder,
      extension: extension,
      maxBytes: maxBytes,
    );
