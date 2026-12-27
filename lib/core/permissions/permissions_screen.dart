import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

/// Modül 14 — Uygulama izinleri (bildirim, kamera, mikrofon, galeri, konum).
class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key});

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionItem {
  const _PermissionItem(this.permission, this.icon, this.title, this.subtitle);
  final Permission permission;
  final IconData icon;
  final String title;
  final String subtitle;
}

class _PermissionsScreenState extends State<PermissionsScreen> {
  static const _items = [
    _PermissionItem(Permission.notification, Icons.notifications_outlined,
        'Bildirimler', 'Maç, mesaj ve etkileşim bildirimleri'),
    _PermissionItem(Permission.camera, Icons.camera_alt_outlined, 'Kamera',
        'Story ve gönderi çekimi'),
    _PermissionItem(Permission.microphone, Icons.mic_outlined, 'Mikrofon',
        'Sesli mesaj ve watch party'),
    _PermissionItem(Permission.photos, Icons.photo_library_outlined, 'Galeri',
        'Fotoğraf paylaşımı'),
    _PermissionItem(Permission.locationWhenInUse, Icons.location_on_outlined,
        'Konum', 'Yakındaki taraftar eşleşmesi'),
  ];

  final Map<Permission, PermissionStatus> _status = {};

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (kIsWeb) return;
    for (final i in _items) {
      final s = await i.permission.status;
      if (mounted) setState(() => _status[i.permission] = s);
    }
  }

  Future<void> _request(Permission p) async {
    final s = await p.request();
    if (!mounted) return;
    setState(() => _status[p] = s);
    if (s.isPermanentlyDenied) {
      final go = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('İzin kapalı'),
          content: const Text(
              'Bu izin sistem ayarlarından kapatılmış. Ayarlardan açabilirsin.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Vazgeç')),
            FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Ayarları aç')),
          ],
        ),
      );
      if (go == true) await openAppSettings();
    }
  }

  String _label(PermissionStatus? s) {
    if (s == null) return '';
    if (s.isGranted) return 'Verildi';
    if (s.isPermanentlyDenied) return 'Kapalı';
    if (s.isDenied) return 'Verilmedi';
    return s.name;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('İzinler')),
      body: kIsWeb
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'İzinler tarayıcı tarafından yönetilir. '
                  'Mobil uygulamada buradan yönetebilirsin.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              children: [
                for (final i in _items)
                  ListTile(
                    leading: Icon(i.icon),
                    title: Text(i.title),
                    subtitle: Text(i.subtitle),
                    trailing: _status[i.permission]?.isGranted == true
                        ? const Icon(Icons.check_circle, color: Colors.green)
                        : FilledButton.tonal(
                            onPressed: () => _request(i.permission),
                            child: Text(
                              _label(_status[i.permission]).isEmpty
                                  ? 'İste'
                                  : _label(_status[i.permission]),
                            ),
                          ),
                  ),
              ],
            ),
    );
  }
}
