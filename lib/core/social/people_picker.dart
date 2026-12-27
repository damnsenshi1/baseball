import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/v23/v23_social_repository.dart';
import '../design/bb.dart';

/// Bir sporcu seçtirir; profil satırını döndürür.
Future<Map<String, dynamic>?> showPeoplePicker(BuildContext context, WidgetRef ref, {String title = 'Sporcu seç', String hint = 'Ad ya da kullanıcı adı'}) =>
    showModalBottomSheet<Map<String, dynamic>>(context: context, isScrollControlled: true, builder: (_) => _PeoplePicker(title: title, hint: hint));

class _PeoplePicker extends ConsumerStatefulWidget {
  const _PeoplePicker({required this.title, required this.hint});
  final String title, hint;
  @override
  ConsumerState<_PeoplePicker> createState() => _PeoplePickerState();
}

class _PeoplePickerState extends ConsumerState<_PeoplePicker> {
  Timer? _wait;
  String _q = '';
  Future<List<Map<String, dynamic>>>? _found;

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  void _run() => setState(() {_found = _q.length < 2 ? null : ref.read(v23SocialRepositoryProvider).searchPeople(_q);});

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .55,
            child: Column(children: [
              Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: TextField(
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: widget.hint),
                  onChanged: (v) {
                    _q = v.trim();
                    _wait?.cancel();
                    _wait = Timer(const Duration(milliseconds: 300), _run);
                  },
                ),
              ),
              Expanded(
                child: _found == null
                    ? const EmptyNote(text: 'En az iki harf yaz.')
                    : FutureBuilder(
                        future: _found,
                        builder: (_, s) {
                          if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
                          if (s.hasError) return EmptyNote(text: 'Arama yapılamadı.', action: 'Tekrar dene', onAction: _run);
                          if (s.data!.isEmpty) return const EmptyNote(text: 'Bu adda bir sporcu yok.');
                          return ListView(children: [
                            for (final p in s.data!)
                              Builder(builder: (_) {
                                final user = '${p['username'] ?? ''}', name = '${p['display_name'] ?? ''}'.isEmpty ? user : '${p['display_name']}';
                                return ListTile(leading: Avatar(name: name, url: '${p['avatar_url'] ?? ''}', size: 44), title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis), subtitle: Text('@$user'), onTap: () => Navigator.pop(context, Map<String, dynamic>.from(p)));
                              }),
                          ]);
                        },
                      ),
              ),
            ]),
          ),
        ),
      );
}
