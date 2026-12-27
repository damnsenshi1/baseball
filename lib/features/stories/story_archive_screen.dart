import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/media/post_media_view.dart';

import '../v23/v23_social_repository.dart';

class StoryArchiveScreen extends ConsumerStatefulWidget {
  const StoryArchiveScreen({super.key});

  @override
  ConsumerState<StoryArchiveScreen> createState() => _StoryArchiveScreenState();
}

class _StoryArchiveScreenState extends ConsumerState<StoryArchiveScreen> {
  Future<List<Map<String, dynamic>>>? _future;

  String get _uid => Supabase.instance.client.auth.currentUser?.id ?? '';

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = _load();
    if (mounted) setState(() {});
  }

  Future<List<Map<String, dynamic>>> _load() async {
    if (_uid.isEmpty) return const [];
    try {
      final rows = await Supabase.instance.client
          .from('stories')
          .select('id,media_url,caption,media_type,created_at,expires_at,location_label,music_label')
          .eq('user_id', _uid)
          .order('created_at', ascending: false)
          .limit(300);
      return List<Map<String, dynamic>>.from(rows as List);
    } catch (_) {
      final rows = await Supabase.instance.client
          .from('stories')
          .select('id,media_url,caption,created_at')
          .eq('user_id', _uid)
          .order('created_at', ascending: false)
          .limit(300);
      return List<Map<String, dynamic>>.from(rows as List);
    }
  }

  bool _expired(Map<String, dynamic> row) {
    final expires = DateTime.tryParse((row['expires_at'] ?? '').toString());
    final created = DateTime.tryParse((row['created_at'] ?? '').toString());
    final end = expires ?? created?.add(const Duration(hours: 24));
    return end != null && end.toUtc().isBefore(DateTime.now().toUtc());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Story Arşivi', style: TextStyle(fontWeight: FontWeight.w900)),
        actions: [IconButton(onPressed: _reload, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Story arşivi açılamadı: ${snapshot.error}', textAlign: TextAlign.center)));
          }
          final rows = snapshot.data ?? const [];
          if (rows.isEmpty) {
            return const Center(child: Padding(padding: EdgeInsets.all(30), child: Text('Henüz arşivlenecek hikâyen yok.', textAlign: TextAlign.center)));
          }
          final width = MediaQuery.sizeOf(context).width;
          final columns = width >= 900 ? 5 : width >= 620 ? 4 : 3;
          return RefreshIndicator(
            onRefresh: () async {
              final next = await _load();
              if (mounted) setState(() => _future = Future.value(next));
            },
            child: GridView.builder(
              padding: const EdgeInsets.all(12),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                childAspectRatio: 9 / 16,
              ),
              itemCount: rows.length,
              itemBuilder: (_, i) => _card(rows[i]),
            ),
          );
        },
      ),
    );
  }

  Widget _card(Map<String, dynamic> row) {
    final media = (row['media_url'] ?? '').toString();
    final text = _cleanCaption((row['caption'] ?? '').toString());
    final type = (row['media_type'] ?? '').toString();
    final expired = _expired(row);
    final created = DateTime.tryParse((row['created_at'] ?? '').toString())?.toLocal();
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _preview(row),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (media.isNotEmpty && type != 'video' && !looksLikeVideoUrl(media))
              Image.network(media, fit: BoxFit.cover, errorBuilder: (_, __, ___) => _fallback(text))
            else
              _fallback(text),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black87]))),
            if (type == 'video' || looksLikeVideoUrl(media)) const Center(child: CircleAvatar(backgroundColor: Colors.black54, child: Icon(Icons.play_arrow_rounded, color: Colors.white))),
            Positioned(
              top: 7,
              left: 7,
              right: 7,
              child: Row(children: [
                Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4), decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(99)), child: Text(expired ? 'ARŞİV' : 'AKTİF', style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900))),
                const Spacer(),
                PopupMenuButton<String>(
                  color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  icon: const Icon(Icons.more_horiz_rounded, color: Colors.white),
                  onSelected: (v) => v == 'highlight' ? _addToHighlight(row['id'].toString()) : _delete(row['id'].toString()),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'highlight', child: Text('Öne çıkanlara ekle')),
                    PopupMenuItem(value: 'delete', child: Text('Hikâyeyi sil')),
                  ],
                ),
              ]),
            ),
            Positioned(left: 9, right: 9, bottom: 9, child: Text(created == null ? '' : '${created.day}.${created.month}.${created.year} • ${created.hour.toString().padLeft(2, '0')}:${created.minute.toString().padLeft(2, '0')}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w700))),
          ],
        ),
      ),
    );
  }

  Widget _fallback(String text) => DecoratedBox(
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xff312e81), Color(0xff0f172a)])),
        child: Center(child: Padding(padding: const EdgeInsets.all(12), child: Text(text.isEmpty ? 'Hikâye' : text, maxLines: 7, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)))),
      );

  String _cleanCaption(String raw) {
    final v = raw.trim();
    if (v.length > 220) return '${v.substring(0, 217)}…';
    return v;
  }

  Future<void> _preview(Map<String, dynamic> row) async {
    final media = (row['media_url'] ?? '').toString();
    final type = (row['media_type'] ?? '').toString();
    final text = _cleanCaption((row['caption'] ?? '').toString());
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Arşiv hikâyesi', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            AspectRatio(
              aspectRatio: 9 / 13,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: media.isNotEmpty ? PostMediaView(url: media, mediaType: type.isEmpty ? 'auto' : type) : _fallback(text),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(onPressed: () { Navigator.pop(sheet); _addToHighlight(row['id'].toString()); }, icon: const Icon(Icons.auto_awesome_rounded), label: const Text('Öne çıkanlara ekle')),
          ]),
        ),
      ),
    );
  }

  Future<void> _addToHighlight(String storyId) async {
    var highlights = await ref.read(v23SocialRepositoryProvider).highlights();
    if (!mounted) return;
    if (highlights.isEmpty) {
      final controller = TextEditingController();
      final title = await showDialog<String>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Öne çıkan oluştur'),
          content: TextField(controller: controller, autofocus: true, maxLength: 40, decoration: const InputDecoration(hintText: 'Örn. Maç günleri')),
          actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Vazgeç')), FilledButton(onPressed: () => Navigator.pop(dialog, controller.text.trim()), child: const Text('Oluştur'))],
        ),
      );
      controller.dispose();
      if (title == null || title.isEmpty) return;
      await ref.read(v23SocialRepositoryProvider).createHighlight(title);
      highlights = await ref.read(v23SocialRepositoryProvider).highlights();
    }
    if (!mounted || highlights.isEmpty) return;
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(child: ListView(shrinkWrap: true, children: [
        const ListTile(title: Text('Öne çıkan seç', style: TextStyle(fontWeight: FontWeight.w900))),
        for (final h in highlights) ListTile(leading: const CircleAvatar(child: Icon(Icons.auto_awesome_rounded)), title: Text((h['title'] ?? 'Öne çıkan').toString()), onTap: () => Navigator.pop(sheet, h)),
      ])),
    );
    if (picked == null) return;
    await ref.read(v23SocialRepositoryProvider).addStoryToHighlight(picked['id'].toString(), storyId);
    ref.invalidate(highlightsProvider);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Hikâye öne çıkanlara eklendi.')));
  }

  Future<void> _delete(String id) async {
    final ok = await showDialog<bool>(
          context: context,
          builder: (d) => AlertDialog(title: const Text('Hikâye silinsin mi?'), content: const Text('Arşivden de kalıcı olarak kaldırılacak.'), actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Vazgeç')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Sil'))]),
        ) ??
        false;
    if (!ok) return;
    await Supabase.instance.client.from('stories').delete().eq('id', id).eq('user_id', _uid);
    _reload();
  }
}
