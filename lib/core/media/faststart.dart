import 'dart:io';
import 'dart:typed_data';

/// MP4'ün dizini (moov) dosyanın sonundaysa başa taşır. Telefonların ürettiği
/// videolarda dizin sondadır; oynatıcı ilk kareyi göstermeden önce dosyanın
/// sonunu da indirmek zorunda kalır, video geç açılır.
///
/// Görüntü ve ses yeniden işlenmez. Beklenmedik bir yapı görülürse dosyaya
/// dokunulmaz ve aynı dosya döner.
Future<File> faststart(File input, String outputPath) async {
  final f = await input.open();
  try {
    final total = await f.length();
    final atoms = <({String type, int start, int size})>[];
    var at = 0;
    while (at + 8 <= total) {
      await f.setPosition(at);
      final h = ByteData.sublistView(await f.read(16));
      if (h.lengthInBytes < 8) return input;
      var size = h.getUint32(0);
      if (size == 1) {
        if (h.lengthInBytes < 16) return input;
        size = h.getUint64(8);
      } else if (size == 0) {
        size = total - at;
      }
      if (size < 8 || at + size > total) return input;
      atoms.add((type: String.fromCharCodes(h.buffer.asUint8List(h.offsetInBytes + 4, 4)), start: at, size: size));
      at += size;
    }
    final moovAt = atoms.indexWhere((a) => a.type == 'moov'), mdatAt = atoms.indexWhere((a) => a.type == 'mdat');
    if (atoms.isEmpty || atoms.first.type != 'ftyp' || moovAt < 0 || mdatAt < 0 || moovAt < mdatAt || moovAt != atoms.length - 1 || atoms[moovAt].size > 24 << 20) return input;
    await f.setPosition(atoms[moovAt].start);
    final moov = Uint8List.fromList(await f.read(atoms[moovAt].size));
    if (moov.length != atoms[moovAt].size || !_shift(ByteData.sublistView(moov), 8, moov.length, moov.length)) return input;

    final out = await File(outputPath).open(mode: FileMode.write);
    try {
      Future<void> copy(int from, int to) async {
        await f.setPosition(from);
        for (var left = to - from; left > 0;) {
          final b = await f.read(left < 1 << 20 ? left : 1 << 20);
          if (b.isEmpty) throw const FileSystemException('Video okunamadı');
          await out.writeFrom(b);
          left -= b.length;
        }
      }

      await copy(0, atoms.first.size);
      await out.writeFrom(moov);
      await copy(atoms.first.size, atoms[moovAt].start);
    } finally {
      await out.close();
    }
    return File(outputPath);
  } catch (_) {
    return input;
  } finally {
    await f.close();
  }
}

const _boxes = {'trak', 'mdia', 'minf', 'stbl', 'edts'};

/// Dizindeki veri konumlarını [by] kadar öteler. Çözemezse false döner.
bool _shift(ByteData d, int from, int to, int by) {
  var at = from;
  while (at + 8 <= to) {
    final size = d.getUint32(at);
    final type = String.fromCharCodes([for (var i = 4; i < 8; i++) d.getUint8(at + i)]);
    if (size < 8 || at + size > to || type == 'cmov') return false;
    if (_boxes.contains(type)) {
      if (!_shift(d, at + 8, at + size, by)) return false;
    } else if (type == 'stco' || type == 'co64') {
      final wide = type == 'co64' ? 8 : 4, n = d.getUint32(at + 12);
      if (16 + n * wide > size) return false;
      for (var i = 0; i < n; i++) {
        final p = at + 16 + i * wide;
        if (wide == 8) {
          d.setUint64(p, d.getUint64(p) + by);
        } else {
          final v = d.getUint32(p) + by;
          if (v > 0xFFFFFFFF) return false;
          d.setUint32(p, v);
        }
      }
    }
    at += size;
  }
  return true;
}
