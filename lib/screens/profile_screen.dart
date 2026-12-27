import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/design/bb.dart';
import '../core/media/profile_image_editor.dart';
import '../features/auth/helpers/auth_validators.dart';
import '../features/profile/data/profile_repository.dart';
import '../features/shared/models/positions.dart';
import '../features/shared/models/sport_category.dart';
import '../providers/user_provider.dart';

/// Profili düzenleme.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});
  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(), _username = TextEditingController(), _bio = TextEditingController(), _city = TextEditingController();
  String _avatar = '', _cover = '', _sport = '', _position = '';
  List<String> _interests = [];
  bool _saving = false, _uploading = false, _loaded = false, _dirty = false;

  @override
  void dispose() {
    for (final c in [_name, _username, _bio, _city]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill() {
    final p = ref.read(userProfileProvider);
    if (_loaded || p.id.isEmpty) return;
    _loaded = true;
    _name.text = p.displayName;
    _username.text = p.username;
    _bio.text = p.bio == 'Sporun olduğu her yerde.' ? '' : p.bio;
    _city.text = p.city;
    _avatar = p.avatarUrl;
    _cover = p.coverUrl;
    _sport = athleteSports.containsKey(p.mainSport) ? p.mainSport : '';
    _position = (athleteSports[_sport] ?? const []).contains(p.position) ? p.position : '';
    _interests = [...p.interests];
    for (final c in [_name, _username, _bio, _city]) {
      c.addListener(() => _dirty = true);
    }
  }

  String _plain(String v) => v.replaceFirst(RegExp(r'^[^\p{L}\d]+\s*', unicode: true), '').trim();

  Future<void> _image(bool cover) async {
    try {
      final f = await ProfileImageEditor.pickAndCrop(context, cover: cover);
      if (f == null || !mounted) return;
      setState(() => _uploading = true);
      final url = await ref.read(profileRepositoryProvider).uploadProfileImage(bytes: f.bytes, extension: f.extension, cover: cover);
      if (mounted) setState(() => cover ? _cover = url : _avatar = url);
      _dirty = true;
    } catch (_) {
      if (mounted) showMessage(context, 'Fotoğraf yüklenemedi. İzinleri ve bağlantını kontrol et.');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _save() async {
    if (_saving || _uploading || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      final p = ref.read(userProfileProvider);
      final user = AuthValidators.normalizeUsername(_username.text);
      if (user != p.username && !await ref.read(profileRepositoryProvider).isUsernameAvailable(user, excludeUserId: p.id)) {
        if (mounted) showMessage(context, 'Bu kullanıcı adı alınmış. Başka bir ad dene.');
        return;
      }
      await ref.read(userProfileProvider.notifier).saveProfile(
            displayName: _name.text.trim(), username: user, teams: p.favoriteTeams, leagues: p.favoriteLeagues, interests: _interests,
            bio: _bio.text.trim(), avatarUrl: _avatar, coverUrl: _cover, mainSport: _sport, position: _position, city: _city.text.trim(),
          );
      _dirty = false;
      if (!mounted) return;
      final m = ScaffoldMessenger.of(context);
      context.canPop() ? context.pop() : context.go('/home');
      m.showSnackBar(const SnackBar(content: Text('Profilin güncellendi.')));
    } catch (_) {
      if (mounted) showMessage(context, 'Kaydedilemedi. Bağlantını kontrol edip tekrar dene.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _exit() async {
    if (_dirty) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('Değişiklikler kaydedilmedi'),
          actions: [TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Kaydetmeden çık')), TextButton(onPressed: () => Navigator.pop(d), child: const Text('Düzenlemeye dön'))],
        ),
      );
      if (leave != true) return;
      _dirty = false;
    }
    if (mounted) context.canPop() ? context.pop() : context.go('/home');
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(userProfileProvider.select((p) => p.id));
    _fill();
    final c = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final positions = athleteSports[_sport] ?? const <String>[];
    final sports = [for (final x in SportCategory.values) if (x != SportCategory.all) x.title];
    final chosen = {for (final x in _interests) _plain(x).toLowerCase()};
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) {
        if (!did) _exit();
      },
      child: Scaffold(
        appBar: PageHeader(
          title: 'Profili düzenle',
          close: true,
          onBack: _exit,
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(92, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))), onPressed: _saving || _uploading ? null : _save, child: Text(_saving ? 'Bekle' : 'Kaydet')),
            ),
          ],
        ),
        body: !_loaded
            ? const Center(child: CircularProgressIndicator())
            : Form(
                key: _form,
                child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
                  if (_saving || _uploading) const LinearProgressIndicator(minHeight: 3),
                  SizedBox(
                    height: 190,
                    child: Stack(children: [
                      Positioned.fill(
                        bottom: 48,
                        child: GestureDetector(
                          onTap: () => _image(true),
                          child: _cover.isEmpty ? const ColoredBox(color: Palet.cream, child: ClipRect(child: CustomPaint(painter: StitchPainter(corner: true)))) : Image.network(_cover, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ColoredBox(color: Palet.cream)),
                        ),
                      ),
                      Positioned(right: 12, top: 12, child: _Camera(label: 'Kapak fotoğrafını değiştir', onTap: () => _image(true))),
                      Positioned(
                        left: 16,
                        bottom: 0,
                        child: Stack(children: [
                          Container(padding: const EdgeInsets.all(4), decoration: BoxDecoration(color: c.surface, shape: BoxShape.circle), child: Avatar(name: _name.text, url: _avatar, size: 96, onTap: () => _image(false))),
                          Positioned(right: 0, bottom: 0, child: _Camera(label: 'Profil fotoğrafını değiştir', onTap: () => _image(false))),
                        ]),
                      ),
                    ]),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      TextFormField(controller: _name, maxLength: 40, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Ad', counterText: ''), validator: (v) => (v ?? '').trim().length < 2 ? 'En az 2 harf yaz.' : null),
                      const SizedBox(height: 14),
                      TextFormField(controller: _username, maxLength: 24, autocorrect: false, decoration: const InputDecoration(labelText: 'Kullanıcı adı', prefixText: '@', counterText: ''), validator: (v) => AuthValidators.validateUsername(v ?? '')),
                      const SizedBox(height: 14),
                      TextFormField(controller: _bio, maxLength: 160, minLines: 2, maxLines: 5, decoration: const InputDecoration(labelText: 'Hakkında', alignLabelWithHint: true)),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        initialValue: _sport.isEmpty ? '' : _sport,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'En sevdiğin spor'),
                        items: [const DropdownMenuItem(value: '', child: Text('Seçilmedi')), for (final x in athleteSports.keys) DropdownMenuItem(value: x, child: Text(x))],
                        onChanged: (v) => setState(() {
                          _sport = v ?? '';
                          _position = '';
                          _dirty = true;
                        }),
                      ),
                      if (positions.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String>(
                          key: ValueKey(_sport),
                          initialValue: _position,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Oynuyorsan mevkin ya da dalın'),
                          items: [const DropdownMenuItem(value: '', child: Text('Seçilmedi')), for (final x in positions) DropdownMenuItem(value: x, child: Text(x))],
                          onChanged: (v) => setState(() {
                            _position = v ?? '';
                            _dirty = true;
                          }),
                        ),
                      ],
                      const SizedBox(height: 14),
                      TextFormField(controller: _city, maxLength: 40, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Şehir', counterText: '')),
                      const SizedBox(height: 26),
                      Text('İlgilendiğin sporlar', style: t.titleLarge),
                      const SizedBox(height: 10),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        for (final x in sports)
                          FilterChip(
                            label: Text(x),
                            selected: chosen.contains(x.toLowerCase()),
                            labelStyle: TextStyle(color: chosen.contains(x.toLowerCase()) ? c.onPrimary : c.onSurface),
                            onSelected: (v) => setState(() {
                              _dirty = true;
                              _interests.removeWhere((y) => _plain(y).toLowerCase() == x.toLowerCase());
                              if (v) _interests.add(x);
                            }),
                          ),
                      ]),
                      const SizedBox(height: 20),
                      const Divider(),
                      ListTile(contentPadding: EdgeInsets.zero, title: const Text('Takımlarım'), trailing: const Icon(Icons.chevron_right_rounded), onTap: () => context.push('/favorites')),
                      ListTile(contentPadding: EdgeInsets.zero, title: const Text('Profil görünümü'), subtitle: const Text('Çerçeve, tema ve rozet'), trailing: const Icon(Icons.chevron_right_rounded), onTap: () => context.push('/profile-customize')),
                    ]),
                  ),
                ]),
              ),
      ),
    );
  }
}

class _Camera extends StatelessWidget {
  const _Camera({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Material(color: c.primary, shape: CircleBorder(side: BorderSide(color: c.surface, width: 2)), clipBehavior: Clip.antiAlias, child: InkWell(onTap: onTap, child: Padding(padding: const EdgeInsets.all(8), child: Icon(Icons.photo_camera_outlined, size: 19, color: c.onPrimary, semanticLabel: label))));
  }
}
