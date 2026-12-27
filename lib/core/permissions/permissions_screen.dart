import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../design/bb.dart';

class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key});
  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen> with WidgetsBindingObserver {
  static const _items = [
    (Permission.notification, Icons.notifications_none_rounded, 'Bildirimler', 'Beğeni, yorum, mesaj ve maç haberleri'),
    (Permission.camera, Icons.photo_camera_outlined, 'Kamera', 'Fotoğraf, video ve hikâye çekmek için'),
    (Permission.microphone, Icons.mic_none_rounded, 'Mikrofon', 'Sesli mesaj ve sesli video için'),
    (Permission.photos, Icons.photo_library_outlined, 'Fotoğraflar', 'Galeriden paylaşmak için'),
    (Permission.locationWhenInUse, Icons.location_on_outlined, 'Konum', 'Yakınındaki sporseverleri görmek için'),
  ];
  final _status = <Permission, PermissionStatus>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Telefon ayarlarından dönünce güncel durum görünsün.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    for (final i in _items) {
      try {
        final s = await i.$1.status;
        if (mounted) setState(() => _status[i.$1] = s);
      } catch (_) {
        // Bu telefonda karşılığı olmayan izin "İzin ver" olarak kalır.
      }
    }
  }

  Future<void> _tap(Permission p) async {
    if (_status[p]?.isGranted == true) {
      await openAppSettings();
      return;
    }
    final s = await p.request();
    if (!mounted) return;
    setState(() => _status[p] = s);
    if (s.isPermanentlyDenied && await askConfirm(context, title: 'Bu izin kapatılmış', text: 'Telefonun ayarlarından açabilirsin.', yes: 'Ayarları aç')) await openAppSettings();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const PageHeader(title: 'Telefon izinleri'),
        body: ListView(children: [
          for (final i in _items)
            SettingRow(
              i.$3,
              note: i.$4,
              icon: i.$2,
              trailing: _status[i.$1]?.isGranted == true
                  ? const Text('Açık', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))
                  : OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)), onPressed: () => _tap(i.$1), child: const Text('İzin ver')),
              onTap: () => _tap(i.$1),
            ),
        ]),
      );
}
