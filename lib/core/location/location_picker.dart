import 'dart:async';

import 'package:flutter/material.dart';

import 'location_service.dart';

Future<PlaceSuggestion?> showLocationPicker(BuildContext context, {String initialQuery = ''}) {
  return showModalBottomSheet<PlaceSuggestion>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _LocationPickerSheet(initialQuery: initialQuery),
  );
}

class _LocationPickerSheet extends StatefulWidget {
  const _LocationPickerSheet({required this.initialQuery});
  final String initialQuery;

  @override
  State<_LocationPickerSheet> createState() => _LocationPickerSheetState();
}

class _LocationPickerSheetState extends State<_LocationPickerSheet> {
  late final TextEditingController _query;
  Timer? _debounce;
  List<PlaceSuggestion> _results = const [];
  bool _loading = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _query = TextEditingController(text: widget.initialQuery);
    if (widget.initialQuery.trim().length >= 2) _search(widget.initialQuery);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _changed(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(value));
  }

  Future<void> _search(String value) async {
    if (value.trim().length < 2) {
      if (mounted) setState(() => _results = const []);
      return;
    }
    setState(() { _loading = true; _error = ''; });
    try {
      final result = await LocationService.instance.search(value);
      if (mounted) setState(() => _results = result);
    } catch (_) {
      if (mounted) setState(() => _error = 'Konum araması şu an yanıt vermiyor.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _nearMe() async {
    setState(() { _loading = true; _error = ''; });
    try {
      final place = await LocationService.instance.currentPlace();
      if (!mounted) return;
      if (place == null) {
        setState(() => _error = 'Mevcut konum çözümlenemedi.');
      } else {
        Navigator.pop(context, place);
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Konum izni kapalı veya konum servisine ulaşılamadı.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height * .72;
    return SafeArea(
      child: SizedBox(
        height: h,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Konum ekle', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
                const SizedBox(height: 4),
                Text('Tam koordinat paylaşılmaz; yalnız seçtiğin mekan/şehir etiketi görünür.', style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 14),
                TextField(
                  controller: _query,
                  autofocus: true,
                  onChanged: _changed,
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Stadyum, mekan veya şehir ara…'),
                ),
              ]),
            ),
            ListTile(
              leading: CircleAvatar(backgroundColor: Theme.of(context).colorScheme.primaryContainer, child: const Icon(Icons.my_location_rounded)),
              title: const Text('Yakınımdaki konumu kullan', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: const Text('Cihaz konumu yalnızca mekan etiketini bulmak için kullanılır.'),
              trailing: _loading ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.chevron_right_rounded),
              onTap: _loading ? null : _nearMe,
            ),
            if (_error.isNotEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(_error, style: TextStyle(color: Theme.of(context).colorScheme.error))),
            const Divider(height: 1),
            Expanded(
              child: _results.isEmpty
                  ? Center(child: Text(_query.text.trim().length < 2 ? 'Aramaya başla veya mevcut konumunu kullan.' : (_loading ? 'Aranıyor…' : 'Sonuç bulunamadı.')))
                  : ListView.separated(
                      itemCount: _results.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final p = _results[i];
                        return ListTile(
                          leading: const Icon(Icons.location_on_outlined),
                          title: Text(p.label, maxLines: 2, overflow: TextOverflow.ellipsis),
                          subtitle: p.type.isEmpty ? null : Text(p.type),
                          onTap: () => Navigator.pop(context, p),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
