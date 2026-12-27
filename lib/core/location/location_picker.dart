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
        setState(() => _error = 'Bulunduğun yerin adı bulunamadı.');
      } else {
        Navigator.pop(context, place);
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Konum alınamadı. Telefonun konum iznini kontrol et.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .56,
            child: Column(children: [
              Text('Konum ekle', style: Theme.of(context).textTheme.titleLarge),
              Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 4), child: TextField(controller: _query, autofocus: true, onChanged: _changed, decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Stadyum, salon ya da şehir'))),
              if (_loading) const LinearProgressIndicator(),
              Expanded(
                child: ListView(children: [
                  ListTile(leading: const Icon(Icons.my_location_rounded), title: const Text('Bulunduğum yer'), subtitle: const Text('Yalnızca yerin adı görünür.'), onTap: _loading ? null : _nearMe),
                  if (_error.isNotEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(_error, style: TextStyle(color: Theme.of(context).colorScheme.error))),
                  for (final p in _results) ListTile(leading: const Icon(Icons.location_on_outlined), title: Text(p.label, maxLines: 2, overflow: TextOverflow.ellipsis), onTap: () => Navigator.pop(context, p)),
                  if (_results.isEmpty && !_loading && _query.text.trim().length >= 2 && _error.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Bu adda bir yer bulunamadı.', textAlign: TextAlign.center)),
                ]),
              ),
            ]),
          ),
        ),
      );
}
