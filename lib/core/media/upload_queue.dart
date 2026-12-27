import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/moderation/sanction_guard.dart';
import '../design/bb.dart';
import 'video_prepare.dart';

/// Arka planda yürüyen bir paylaşım. Kişi bu sırada uygulamada gezebilir.
class UploadTask extends ChangeNotifier {
  UploadTask(this.done, this._run);
  final String done;
  final Future<void> Function(Ref ref, UploadTask task) _run;

  String text = 'Sırada';
  double? progress;
  Uint8List? cover;
  String? error;
  bool cancelled = false, finished = false;

  /// Yüklenen dosyalar; iptal edilirse silinir.
  final uploaded = <String>[];

  void step(String t, [double? p]) {
    text = t;
    progress = p;
    notifyListeners();
  }

  void showCover(Uint8List? bytes) {
    cover = bytes;
    notifyListeners();
  }

  /// İptal edildiyse sonraki adıma geçilmez.
  void check() {
    if (cancelled) throw const VideoCancelled();
  }
}

class UploadQueue extends StateNotifier<List<UploadTask>> {
  UploadQueue(this._ref) : super(const []);
  final Ref _ref;
  bool _running = false;

  void add(UploadTask task) {
    state = [...state, task];
    _next();
  }

  void retry(UploadTask task) {
    task
      ..error = null
      ..uploaded.clear()
      ..step('Sırada');
    _next();
  }

  void cancel(UploadTask task) {
    task.cancelled = true;
    if (task.text.startsWith('Video hazırlanıyor')) cancelVideoPrepare();
    _drop(task);
  }

  void _drop(UploadTask task) => state = [for (final t in state) if (t != task) t];

  Future<void> _next() async {
    if (_running) return;
    final task = state.where((t) => t.error == null && !t.finished).firstOrNull;
    if (task == null) return;
    _running = true;
    try {
      await task._run(_ref, task);
      task
        ..finished = true
        ..step(task.done);
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted) _drop(task);
      });
    } catch (e) {
      if (task.cancelled) {
        _clean(task.uploaded);
      } else {
        task
          ..error = e is VideoTooLarge ? '$e' : e is SanctionWriteException ? e.message : 'Paylaşılamadı. Bağlantını kontrol et.'
          ..step('');
      }
    } finally {
      _running = false;
      if (mounted) _next();
    }
  }

  Future<void> _clean(List<String> urls) async {
    const mark = '/post-media/';
    final paths = [for (final u in urls) if (u.contains(mark)) Uri.decodeComponent(u.split(mark).last)];
    if (paths.isEmpty) return;
    try {
      await Supabase.instance.client.storage.from('post-media').remove(paths);
    } catch (_) {
      // Dosya kalsa da paylaşım yapılmadı.
    }
  }
}

final uploadQueueProvider = StateNotifierProvider<UploadQueue, List<UploadTask>>(UploadQueue.new);

/// Alt çubuğun üstünde duran paylaşım durumu.
class UploadStrip extends ConsumerWidget {
  const UploadStrip({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final task = ref.watch(uploadQueueProvider).firstOrNull;
    if (task == null) return const SizedBox.shrink();
    final c = Theme.of(context).colorScheme, queue = ref.read(uploadQueueProvider.notifier);
    return ListenableBuilder(
      listenable: task,
      builder: (context, _) {
        final failed = task.error != null;
        return Material(
          color: c.surfaceContainerLow,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (!failed) LinearProgressIndicator(value: task.finished ? 1 : task.progress, minHeight: 3),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
              child: Row(children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    width: 36,
                    height: 44,
                    color: Palet.navy,
                    child: task.cover == null ? Icon(task.finished ? Icons.check_rounded : Icons.upload_rounded, color: Palet.cream, size: 20) : Image.memory(task.cover!, fit: BoxFit.cover, cacheWidth: 120),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Semantics(
                    liveRegion: failed || task.finished,
                    child: Text(failed ? task.error! : task.progress == null || task.finished ? task.text : '${task.text}, %${(task.progress! * 100).round()}', maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelLarge?.copyWith(color: failed ? c.error : c.onSurface)),
                  ),
                ),
                if (failed) TextButton(onPressed: () => queue.retry(task), child: const Text('Yeniden dene')),
                if (!task.finished) TextButton(onPressed: () => queue.cancel(task), child: Text(failed ? 'Vazgeç' : 'İptal et')),
              ]),
            ),
          ]),
        );
      },
    );
  }
}
