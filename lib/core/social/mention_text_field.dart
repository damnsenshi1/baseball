import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Shared @mention composer used by posts, reels, comments and stories.
/// It deliberately stores the visible @username in text; repositories can
/// resolve usernames to profile ids when persisting notifications/relations.
class MentionTextField extends StatefulWidget {
  const MentionTextField({
    super.key,
    required this.controller,
    this.focusNode,
    this.hintText = 'Bir şeyler yaz…',
    this.enabled = true,
    this.minLines = 1,
    this.maxLines = 5,
    this.maxLength,
    this.autofocus = false,
    this.decoration,
    this.onChanged,
    this.textInputAction,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String hintText;
  final bool enabled;
  final int minLines;
  final int? maxLines;
  final int? maxLength;
  final bool autofocus;
  final InputDecoration? decoration;
  final ValueChanged<String>? onChanged;
  final TextInputAction? textInputAction;

  @override
  State<MentionTextField> createState() => _MentionTextFieldState();
}

class _MentionTextFieldState extends State<MentionTextField> {
  Timer? _debounce;
  List<Map<String, dynamic>> _results = const [];
  String _query = '';
  bool _loading = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_inspect);
  }

  @override
  void didUpdateWidget(covariant MentionTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_inspect);
      widget.controller.addListener(_inspect);
    }
  }

  @override
  void dispose() {
    _generation++;
    _debounce?.cancel();
    widget.controller.removeListener(_inspect);
    super.dispose();
  }

  String _activeMention() {
    final selection = widget.controller.selection;
    final text = widget.controller.text;
    final cursor = selection.isValid ? selection.baseOffset.clamp(0, text.length).toInt() : text.length;
    final before = text.substring(0, cursor);
    final match = RegExp(r'(?:^|\s)@([A-Za-z0-9_.]{0,32})$').firstMatch(before);
    if (match == null) return '';
    final value = match.group(1) ?? '';
    return value.isEmpty ? '__all__' : value;
  }

  void _inspect() {
    final q = _activeMention();
    if (q == _query) return;
    _query = q;
    _debounce?.cancel();
    if (q.isEmpty) {
      if (mounted) setState(() { _results = const []; _loading = false; });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 220), () => _search(q));
  }

  Future<void> _search(String q) async {
    final generation = ++_generation;
    if (mounted) setState(() => _loading = true);
    try {
      final uid = Supabase.instance.client.auth.currentUser?.id ?? '';
      final client = Supabase.instance.client;
      List<Map<String,dynamic>> result=[];
      if(q=='__all__'){
        var req=client.from('profiles').select('id,display_name,username,avatar_url');
        if(uid.isNotEmpty)req=req.neq('id',uid);
        result=List<Map<String,dynamic>>.from(await req.limit(8) as List);
      }else{
        // Avoid PostgREST .or() parser edge cases with punctuation/Turkish names.
        var byUser=client.from('profiles').select('id,display_name,username,avatar_url').ilike('username','%$q%');
        var byName=client.from('profiles').select('id,display_name,username,avatar_url').ilike('display_name','%$q%');
        if(uid.isNotEmpty){byUser=byUser.neq('id',uid);byName=byName.neq('id',uid);}
        final a=List<Map<String,dynamic>>.from(await byUser.limit(8) as List);
        final b=List<Map<String,dynamic>>.from(await byName.limit(8) as List);
        final seen=<String>{};
        result=[for(final r in [...a,...b])if(seen.add((r['id']??'').toString()))r].take(8).toList();
      }
      if (!mounted || generation != _generation || q != _query) return;
      setState(() => _results = result);
    } catch (_) {
      if (mounted && generation == _generation) setState(() => _results = const []);
    } finally {
      if (mounted && generation == _generation) setState(() => _loading = false);
    }
  }

  void _choose(Map<String, dynamic> user) {
    final username = (user['username'] ?? '').toString().trim();
    if (username.isEmpty) return;
    final text = widget.controller.text;
    final selection = widget.controller.selection;
    final cursor = selection.isValid ? selection.baseOffset.clamp(0, text.length).toInt() : text.length;
    final before = text.substring(0, cursor);
    final match = RegExp(r'(?:^|\s)@([A-Za-z0-9_.]{0,32})$').firstMatch(before);
    if (match == null) return;
    final at = before.lastIndexOf('@', cursor - 1);
    if (at < 0) return;
    final next = '${text.substring(0, at)}@$username ${text.substring(cursor)}';
    widget.controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: (at + username.length + 2).clamp(0, next.length).toInt()),
    );
    _query = '';
    setState(() => _results = const []);
    widget.onChanged?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final field = TextField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      enabled: widget.enabled,
      minLines: widget.minLines,
      maxLines: widget.maxLines,
      maxLength: widget.maxLength,
      autofocus: widget.autofocus,
      textInputAction: widget.textInputAction,
      onChanged: widget.onChanged,
      decoration: (widget.decoration ?? InputDecoration(hintText: widget.hintText)).copyWith(
        hintText: widget.decoration?.hintText ?? widget.hintText,
      ),
    );

    if (_query.isEmpty) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        field,
        AnimatedSize(
          duration: const Duration(milliseconds: 120),
          child: _loading && _results.isEmpty
              ? const LinearProgressIndicator(minHeight: 2)
              : _results.isEmpty
                  ? const SizedBox.shrink()
                  : Container(
                      constraints: const BoxConstraints(maxHeight: 220),
                      margin: const EdgeInsets.only(top: 4),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                      ),
                      child: ListView.builder(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        itemCount: _results.length,
                        itemBuilder: (_, i) {
                          final p = _results[i];
                          final avatar = (p['avatar_url'] ?? '').toString();
                          final username = (p['username'] ?? '').toString();
                          return ListTile(
                            dense: true,
                            leading: CircleAvatar(
                              radius: 17,
                              backgroundImage: avatar.isEmpty ? null : NetworkImage(avatar),
                              child: avatar.isEmpty ? const Icon(Icons.person_outline, size: 18) : null,
                            ),
                            title: Text((p['display_name'] ?? username).toString(), maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text('@$username'),
                            onTap: () => _choose(p),
                          );
                        },
                      ),
                    ),
        ),
      ],
    );
  }
}

Future<Map<String, dynamic>?> showMentionPicker(BuildContext context, {String initialQuery = ''}) {
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _MentionPickerSheet(initialQuery: initialQuery),
  );
}

/// Owns its controller and async search generation for the full bottom-sheet
/// lifecycle. This prevents "TextEditingController used after being disposed"
/// / setState-after-dispose crashes while a mobile sheet is animating closed.
class _MentionPickerSheet extends StatefulWidget {
  const _MentionPickerSheet({required this.initialQuery});
  final String initialQuery;

  @override
  State<_MentionPickerSheet> createState() => _MentionPickerSheetState();
}

class _MentionPickerSheetState extends State<_MentionPickerSheet> {
  late final TextEditingController _controller;
  Timer? _debounce;
  List<Map<String, dynamic>> _rows = const [];
  bool _busy = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialQuery.replaceFirst(RegExp(r'^@'), ''));
    WidgetsBinding.instance.addPostFrameCallback((_) => _search(_controller.text));
  }

  @override
  void dispose() {
    _generation++;
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _schedule(String raw) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), () => _search(raw));
  }

  Future<void> _search(String raw) async {
    final generation = ++_generation;
    final q = raw.trim().replaceFirst(RegExp(r'^@'), '');
    if (mounted) setState(() => _busy = true);
    try {
      final uid = Supabase.instance.client.auth.currentUser?.id ?? '';
      final client = Supabase.instance.client;
      List<Map<String, dynamic>> result = [];
      if (q.isEmpty) {
        var req = client.from('profiles').select('id,display_name,username,avatar_url');
        if (uid.isNotEmpty) req = req.neq('id', uid);
        result = List<Map<String, dynamic>>.from(await req.limit(30) as List);
      } else {
        var byUser = client.from('profiles').select('id,display_name,username,avatar_url').ilike('username', '%$q%');
        var byName = client.from('profiles').select('id,display_name,username,avatar_url').ilike('display_name', '%$q%');
        if (uid.isNotEmpty) {
          byUser = byUser.neq('id', uid);
          byName = byName.neq('id', uid);
        }
        final a = List<Map<String, dynamic>>.from(await byUser.limit(30) as List);
        final b = List<Map<String, dynamic>>.from(await byName.limit(30) as List);
        final seen = <String>{};
        result = [for (final r in [...a, ...b]) if (seen.add((r['id'] ?? '').toString())) r].take(30).toList();
      }
      if (!mounted || generation != _generation) return;
      setState(() => _rows = result);
    } catch (_) {
      if (mounted && generation == _generation) setState(() => _rows = const []);
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .62,
          child: Column(
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('Kişiden bahset', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _controller,
                autofocus: true,
                onChanged: _schedule,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.alternate_email_rounded),
                  hintText: '@kullanıcı ara',
                  suffixIcon: _busy
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                        )
                      : null,
                ),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: _rows.isEmpty
                    ? Center(child: Text(_busy ? 'Aranıyor…' : 'Kullanıcı bulunamadı.'))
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
                            title: Text((p['display_name'] ?? username).toString(), style: const TextStyle(fontWeight: FontWeight.w800)),
                            subtitle: Text('@$username'),
                            onTap: () => Navigator.pop(context, p),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
