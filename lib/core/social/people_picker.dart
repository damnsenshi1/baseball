import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/v23/v23_social_repository.dart';

Future<Map<String, dynamic>?> showPeoplePicker(
  BuildContext context,
  WidgetRef ref, {
  String title = 'Kullanıcı seç',
  String hint = 'Kullanıcı ara…',
}) {
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _PeoplePickerSheet(title: title, hint: hint),
  );
}

class _PeoplePickerSheet extends ConsumerStatefulWidget {
  const _PeoplePickerSheet({required this.title, required this.hint});
  final String title, hint;

  @override
  ConsumerState<_PeoplePickerSheet> createState() => _PeoplePickerSheetState();
}

class _PeoplePickerSheetState extends ConsumerState<_PeoplePickerSheet> {
  final _search = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _rows = const [];
  bool _loading = false;
  int _requestId = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    final q = value.trim();
    if (q.length < 2) {
      setState(() {
        _rows = const [];
        _loading = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 280), () => _run(q));
  }

  Future<void> _run(String q) async {
    final request = ++_requestId;
    if (mounted) setState(() => _loading = true);
    try {
      final rows = await ref.read(v23SocialRepositoryProvider).searchPeople(q);
      if (!mounted || request != _requestId) return;
      setState(() => _rows = rows);
    } catch (e) {
      if (!mounted || request != _requestId) return;
      setState(() => _rows = const []);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Kullanıcı araması başarısız: $e')),
      );
    } finally {
      if (mounted && request == _requestId) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * .68;
    return SafeArea(
      top: false,
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            ListTile(
              title: Text(widget.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
              subtitle: const Text('En az 2 karakter yaz. Son arama sonucu ekranda kalır.'),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _search,
                autofocus: true,
                onChanged: _onChanged,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search_rounded),
                  hintText: widget.hint,
                  suffixIcon: _loading
                      ? const Padding(
                          padding: EdgeInsets.all(13),
                          child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                        )
                      : _search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Temizle',
                              onPressed: () {
                                _search.clear();
                                _onChanged('');
                                setState(() {});
                              },
                              icon: const Icon(Icons.close_rounded),
                            ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _rows.isEmpty
                  ? Center(
                      child: Text(
                        _search.text.trim().length < 2 ? 'Aramak için kullanıcı adı veya isim yaz.' : (_loading ? 'Aranıyor…' : 'Kullanıcı bulunamadı.'),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    )
                  : ListView.builder(
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: _rows.length,
                      itemBuilder: (_, i) {
                        final p = _rows[i];
                        final avatar = (p['avatar_url'] ?? '').toString();
                        final username = (p['username'] ?? '').toString();
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundImage: avatar.isEmpty ? null : NetworkImage(avatar),
                            child: avatar.isEmpty ? const Icon(Icons.person_outline) : null,
                          ),
                          title: Text((p['display_name'] ?? username.ifEmpty('Kullanıcı')).toString()),
                          subtitle: Text('@$username'),
                          onTap: () => Navigator.of(context).pop(Map<String, dynamic>.from(p)),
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

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
