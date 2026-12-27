import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/design/bb.dart';
import '../../core/social/share_sheet.dart' show appDownloadUrl;
import '../../providers/user_provider.dart';
import '../profile/data/game_repository.dart';
import '../profile/data/store_catalog.dart';
import '../profile/profile_dashboard.dart' show frameColors;
import '../social/data/social_repository.dart';

/// Ekrandaki parçayı resim olarak paylaşır.
Future<void> _shareImage(BuildContext context, GlobalKey key, String text) async {
  try {
    final box = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await box.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await Share.shareXFiles([XFile.fromData(data!.buffer.asUint8List(), mimeType: 'image/png', name: 'baseball-kart.png')], text: text);
  } catch (_) {
    if (context.mounted) showMessage(context, 'Kart paylaşılamadı. Tekrar dene.');
  }
}

/// Kart gibi paylaşılan sporcu kimliği.
class AthleteCardScreen extends ConsumerWidget {
  AthleteCardScreen({super.key});
  final _key = GlobalKey();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(userProfileProvider);
    final g = ref.watch(gameStatsProvider).valueOrNull ?? const GameStats();
    final n = ref.watch(profileStatsProvider).valueOrNull ?? const ProfileStats();
    final name = me.displayName.isEmpty ? me.username : me.displayName;
    final badge = storeItemById(g.teamBadge), card = storeItemById(g.featuredCard);
    final facts = [('Spor', me.mainSport), ('Mevki', me.position), ('Şehir', me.city), ('Takım', me.favoriteTeams.take(2).join(', '))].where((x) => x.$2.isNotEmpty);
    Widget number(int v, String l) => Expanded(child: Column(children: [Text(compactCount(v), style: display(30, color: Palet.navy)), Text(l, style: const TextStyle(fontSize: 14, color: Palet.navy))]));
    return Scaffold(
      appBar: const PageHeader(title: 'Sporcu kartım'),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 28), children: [
        RepaintBoundary(
          key: _key,
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.1,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(26),
              child: ColoredBox(
                color: Palet.cream,
                child: Stack(children: [
                  const Positioned(left: 0, right: 0, top: 0, height: 210, child: CustomPaint(painter: StitchPainter(corner: true))),
                  Padding(
                    padding: const EdgeInsets.all(22),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Text('BASEBALL', style: display(24, color: Palet.navy)),
                        const Spacer(),
                        if (badge != null) Container(width: 46, height: 46, alignment: Alignment.center, decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: badge.colors)), child: Text(badge.label, style: display(18, color: Colors.white))),
                      ]),
                      const SizedBox(height: 26),
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white, gradient: g.frame == 'classic' ? null : LinearGradient(colors: frameColors(g.frame))),
                        child: Avatar(name: name, url: me.avatarUrl, size: 124),
                      ),
                      const SizedBox(height: 16),
                      Text(name, style: display(44, color: Palet.navy, height: 1)),
                      const SizedBox(height: 4),
                      Text('@${me.username}, seviye ${g.level}', style: const TextStyle(fontSize: 16, color: Palet.navy)),
                      if (facts.isNotEmpty) const SizedBox(height: 18),
                      for (final f in facts)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 72, child: Text(f.$1, style: const TextStyle(fontSize: 16, color: Palet.navy))), Expanded(child: Text(f.$2, style: const TextStyle(fontSize: 16, color: Palet.navy, fontWeight: FontWeight.w700)))]),
                        ),
                      const SizedBox(height: 18),
                      Row(children: [number(n.posts, 'gönderi'), number(n.followers, 'takipçi'), number(g.streak, 'gün seri')]),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        FilledButton(onPressed: () => _shareImage(context, _key, 'BASEBALL sporcu kartım: @${me.username}\n$appDownloadUrl'), child: const Text('Kartımı paylaş')),
        const SizedBox(height: 10),
        SettingRow('Rozet', value: badge?.name ?? 'Seç', onTap: () => context.push('/store')),
        SettingRow('Koleksiyon kartı', value: card?.name ?? 'Seç', onTap: () => context.push('/store')),
        SettingRow('Profil görünümü', onTap: () => context.push('/profile-customize')),
      ]),
    );
  }
}

class BaseballQrScreen extends ConsumerWidget {
  BaseballQrScreen({super.key});
  final _key = GlobalKey();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(userProfileProvider);
    final link = 'baseball://user/${me.id}';
    final name = me.displayName.isEmpty ? me.username : me.displayName;
    return Scaffold(
      appBar: const PageHeader(title: 'Kare kodum'),
      body: ListView(padding: const EdgeInsets.fromLTRB(28, 12, 28, 28), children: [
        RepaintBoundary(
          key: _key,
          child: Container(
            padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
            decoration: BoxDecoration(color: Palet.cream, borderRadius: BorderRadius.circular(26)),
            child: Column(children: [
              Avatar(name: name, url: me.avatarUrl, size: 76),
              const SizedBox(height: 10),
              Text(name, textAlign: TextAlign.center, style: display(30, color: Palet.navy)),
              Text('@${me.username}', style: const TextStyle(fontSize: 16, color: Palet.navy)),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: me.id.isEmpty
                      ? const Center(child: CircularProgressIndicator())
                      : QrImageView(data: link, padding: EdgeInsets.zero, eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Palet.navy), dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Palet.navy)),
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 18),
        FilledButton.icon(onPressed: () => context.push('/qr/scan'), icon: const Icon(Icons.qr_code_scanner_rounded), label: const Text('Kod tara')),
        const SizedBox(height: 10),
        OutlinedButton(onPressed: me.id.isEmpty ? null : () => _shareImage(context, _key, 'BASEBALL’da beni bul: @${me.username}\n$link\n$appDownloadUrl'), child: const Text('Kodumu paylaş')),
      ]),
    );
  }
}

class BaseballQrScannerScreen extends StatefulWidget {
  const BaseballQrScannerScreen({super.key});
  @override
  State<BaseballQrScannerScreen> createState() => _ScannerState();
}

class _ScannerState extends State<BaseballQrScannerScreen> {
  final _c = MobileScannerController();
  String _last = '';
  bool _done = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _found(BarcodeCapture capture) {
    final raw = capture.barcodes.isEmpty ? '' : capture.barcodes.first.rawValue?.trim() ?? '';
    if (_done || raw.isEmpty || raw == _last) return;
    _last = raw;
    final uri = Uri.tryParse(raw);
    final id = uri?.pathSegments.isNotEmpty == true ? uri!.pathSegments.first : '';
    final route = uri?.scheme != 'baseball' || id.isEmpty ? null : switch (uri!.host) { 'user' => '/user/$id', 'post' => '/post/$id', 'community' => '/communities/$id', 'match-room' => '/match-room/$id', _ => null };
    if (route == null) return showMessage(context, 'Bu kod BASEBALL’a ait değil.');
    _done = true;
    HapticFeedback.mediumImpact();
    context.pushReplacement(route);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        extendBodyBehindAppBar: true,
        appBar: AppBar(backgroundColor: Colors.transparent, foregroundColor: Colors.white, title: Text('Kod tara', style: display(26, color: Colors.white))),
        body: Stack(fit: StackFit.expand, children: [
          MobileScanner(
            controller: _c,
            onDetect: _found,
            errorBuilder: (_, __) => Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Kamera açılamadı. Kamera iznini kontrol et.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 17)),
                  const SizedBox(height: 14),
                  FilledButton(style: FilledButton.styleFrom(backgroundColor: Palet.cream, foregroundColor: Palet.navy), onPressed: () => context.push('/settings/permissions'), child: const Text('İzinlere git')),
                ]),
              ),
            ),
          ),
          Center(child: IgnorePointer(child: Container(width: 250, height: 250, decoration: BoxDecoration(borderRadius: BorderRadius.circular(28), border: Border.all(color: Palet.cream, width: 4))))),
          const Positioned(left: 24, right: 24, bottom: 56, child: Text('Arkadaşının profil kodunu çerçeveye getir.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600))),
        ]),
      );
}

class ReferralScreen extends StatefulWidget {
  const ReferralScreen({super.key});
  @override
  State<ReferralScreen> createState() => _ReferralState();
}

class _ReferralState extends State<ReferralScreen> {
  late var _code = _load();
  final _c = TextEditingController();
  bool _busy = false;

  Future<String> _load() async => '${await Supabase.instance.client.rpc('my_referral_code') ?? ''}';

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _redeem() async {
    final code = _c.text.trim();
    if (code.isEmpty) return;
    setState(() => _busy = true);
    try {
      final ok = await Supabase.instance.client.rpc('redeem_referral_code', params: {'p_code': code}) == true;
      if (!mounted) return;
      showMessage(context, ok ? 'Davet kodu hesabına bağlandı.' : 'Bu kod geçerli değil ya da daha önce bir kod kullandın.');
      if (ok) _c.clear();
    } catch (_) {
      if (mounted) showMessage(context, 'Kod kaydedilemedi. Bağlantını kontrol et.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const PageHeader(title: 'Arkadaşını davet et'),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 28), children: [
          FutureBuilder(
            future: _code,
            builder: (_, s) {
              if (s.connectionState != ConnectionState.done) return const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()));
              final code = s.data ?? '';
              if (code.isEmpty) return EmptyNote(text: 'Davet kodun yüklenemedi.', action: 'Tekrar dene', onAction: () => setState(() {_code = _load();}));
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                NavyPanel(
                  padding: const EdgeInsets.all(22),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Davet kodun', style: TextStyle(fontSize: 16)),
                    FittedBox(fit: BoxFit.scaleDown, child: Text(code, style: display(52, color: Palet.cream))),
                    const Text('Arkadaşın üye olunca bu kodu Ayarlar içindeki bu ekrana yazar.', style: TextStyle(fontSize: 15)),
                  ]),
                ),
                const SizedBox(height: 14),
                FilledButton(onPressed: () => Share.share('Sporcuların buluştuğu BASEBALL’a gel. Davet kodum: $code\n$appDownloadUrl'), child: const Text('Daveti gönder')),
                TextButton(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: code));
                    showMessage(context, 'Kod kopyalandı.');
                  },
                  child: const Text('Kodu kopyala'),
                ),
              ]);
            },
          ),
          const SectionTitle('Seni biri mi davet etti?', padding: EdgeInsets.fromLTRB(0, 24, 0, 10)),
          TextField(controller: _c, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(hintText: 'Arkadaşının davet kodu'), onSubmitted: (_) => _redeem()),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: _busy ? null : _redeem, child: const Text('Kodu kullan')),
        ]),
      );
}
