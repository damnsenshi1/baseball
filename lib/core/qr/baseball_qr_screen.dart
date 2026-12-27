import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../providers/user_provider.dart';

class BaseballQrScreen extends ConsumerWidget {
  const BaseballQrScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProfileProvider);
    final username = user.username.isEmpty ? 'baseball' : user.username;
    final data = 'baseball://user/${user.id}?username=$username';
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('BASEBALL Kartım'),
        actions: [
          IconButton(
            tooltip: 'QR tara',
            onPressed: () => context.push('/qr/scan'),
            icon: const Icon(Icons.qr_code_scanner_rounded),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      scheme.primaryContainer,
                      scheme.surfaceContainerHighest,
                    ],
                  ),
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 42,
                      backgroundImage: user.avatarUrl.isEmpty
                          ? null
                          : NetworkImage(user.avatarUrl),
                      child: user.avatarUrl.isEmpty
                          ? Text(
                              user.displayName.isEmpty
                                  ? 'B'
                                  : user.displayName.substring(0, 1).toUpperCase(),
                              style: const TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w900,
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      user.displayName.isEmpty ? 'BASEBALL kullanıcısı' : user.displayName,
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w900,
                          ),
                    ),
                    Text('@$username', style: TextStyle(color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 16),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        if (user.level.isNotEmpty)
                          Chip(
                            avatar: const Icon(Icons.bolt_rounded, size: 17),
                            label: Text(user.level),
                          ),
                        for (final interest in user.interests.take(3)) Chip(label: Text(interest)),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(28),
                      ),
                      child: QrImageView(
                        data: data,
                        version: QrVersions.auto,
                        size: 235,
                        eyeStyle: const QrEyeStyle(
                          eyeShape: QrEyeShape.square,
                          color: Color(0xFF111827),
                        ),
                        dataModuleStyle: const QrDataModuleStyle(
                          dataModuleShape: QrDataModuleShape.square,
                          color: Color(0xFF111827),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'BASEBALL’da beni bul',
                      style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'QR kodu tarat veya kartını arkadaşlarınla paylaş.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () => Share.share(
                  'BASEBALL’da @$username profilime gel: $data',
                  subject: 'BASEBALL profilim',
                ),
                icon: const Icon(Icons.ios_share_rounded),
                label: const Text('Profilimi paylaş'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => context.push('/qr/scan'),
                icon: const Icon(Icons.qr_code_scanner_rounded),
                label: const Text('QR kodu tara'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class BaseballQrScannerScreen extends StatefulWidget {
  const BaseballQrScannerScreen({super.key});

  @override
  State<BaseballQrScannerScreen> createState() => _BaseballQrScannerScreenState();
}

class _BaseballQrScannerScreenState extends State<BaseballQrScannerScreen> {
  bool _handled = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('QR Tara')),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            onDetect: (capture) {
              if (_handled || capture.barcodes.isEmpty) return;
              final raw = capture.barcodes.first.rawValue?.trim() ?? '';
              if (raw.isEmpty) return;
              _handled = true;
              _open(raw);
            },
          ),
          IgnorePointer(
            child: Center(
              child: Container(
                width: 245,
                height: 245,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.primary,
                    width: 3,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            bottom: 36,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  'BASEBALL profil, topluluk veya oda QR kodunu çerçevenin içine getir.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _open(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != 'baseball') {
      _showInvalid();
      return;
    }
    String? route;
    if (uri.host == 'user' && uri.pathSegments.isNotEmpty) {
      route = '/user/${uri.pathSegments.first}';
    } else if (uri.host == 'community' && uri.pathSegments.isNotEmpty) {
      route = '/communities/${uri.pathSegments.first}';
    } else if (uri.host == 'match-room' && uri.pathSegments.isNotEmpty) {
      route = '/match-room/${uri.pathSegments.first}';
    }
    if (route == null) {
      _showInvalid();
      return;
    }
    context.go(route);
  }

  void _showInvalid() {
    if (!mounted) return;
    setState(() => _handled = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Bu QR kodu BASEBALL bağlantısı değil.')),
    );
  }
}
