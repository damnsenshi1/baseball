import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../../core/design/bb.dart';
import '../auth/data/account_switcher.dart';

class Sponsor {
  const Sponsor({required this.id, required this.advertiser, required this.body, this.image = '', this.button = 'İncele', this.target = '', this.places = const ['akis']});
  final String id, advertiser, body, image, button, target;
  final List<String> places;
  static Sponsor from(Map<dynamic, dynamic> r) => Sponsor(
        id: '${r['id']}', advertiser: '${r['advertiser']}', body: '${r['body']}', image: '${r['image'] ?? r['image_url'] ?? ''}',
        button: '${r['button'] ?? 'İncele'}', target: '${r['target'] ?? ''}', places: [for (final x in (r['places'] as List?) ?? const []) '$x'], //
      );
}

class Monetization {
  const Monetization({this.plus = false, this.plusUntil, this.plusOn = false, this.every = 8, this.sponsors = const []});
  final bool plus, plusOn;
  final DateTime? plusUntil;

  /// Kaç paylaşımda bir sponsorlu paylaşım çıkar.
  final int every;
  final List<Sponsor> sponsors;
  List<Sponsor> at(String place) => [for (final s in sponsors) if (s.places.contains(place)) s];
}

final monetizationProvider = FutureProvider<Monetization>((ref) async {
  ref.watch(authScopeProvider);
  final c = Supabase.instance.client;
  if (c.auth.currentUser == null) return const Monetization();
  final r = Map<String, dynamic>.from(await c.rpc('my_monetization') as Map);
  return Monetization(
    plus: r['plus'] == true, plusUntil: DateTime.tryParse('${r['plus_until'] ?? ''}')?.toLocal(), plusOn: r['plus_on'] == true,
    every: (r['every'] as num?)?.toInt() ?? 8, sponsors: [for (final x in (r['sponsors'] as List?) ?? const []) Sponsor.from(x as Map)], //
  );
});

/// Bu oturumda gizlenen ilanlar. Sunucu da bir daha göndermez.
final hiddenSponsorsProvider = StateProvider<Set<String>>((ref) {
  ref.watch(authScopeProvider);
  return const {};
});

/// Paylaşımların arasına ilanları yerleştirir. Aynı ilan bir listede iki kez çıkmaz.
List<Object> withSponsors<T extends Object>(List<T> items, List<Sponsor> sponsors, int every) {
  if (sponsors.isEmpty || every < 1) return items;
  final out = <Object>[];
  var n = 0;
  for (final (i, x) in items.indexed) {
    out.add(x);
    if ((i + 1) % every == 0 && n < sponsors.length) out.add(sponsors[n++]);
  }
  // Akış kısaysa reklam en sona konur; yoksa hiç görünmezdi.
  if (n == 0 && items.isNotEmpty) out.add(sponsors.first);
  return out;
}

List<Sponsor> watchSponsors(WidgetRef ref, String place) {
  final hidden = ref.watch(hiddenSponsorsProvider);
  return [for (final s in ref.watch(monetizationProvider).valueOrNull?.at(place) ?? const <Sponsor>[]) if (!hidden.contains(s.id)) s];
}

void _event(String id, String kind) => unawaited(Supabase.instance.client.rpc('sponsor_event', params: {'p_id': id, 'p_kind': kind}).then<void>((_) {}, onError: (_) {}));

Future<void> _openSponsor(BuildContext context, Sponsor s) async {
  _event(s.id, 'click');
  final ok = await launchUrl(Uri.parse(s.target), mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!ok && context.mounted) showMessage(context, 'Bağlantı açılamadı.');
}

Future<void> _sponsorMenu(BuildContext context, WidgetRef ref, Sponsor s) async {
  final v = await showModalBottomSheet<String>(
    context: context,
    builder: (x) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Text('Bu, ${s.advertiser} için ücretli bir reklam. BASEBALL kişisel bilgilerini reklamverenle paylaşmaz.', style: Theme.of(x).textTheme.bodyMedium)),
        ListTile(leading: const Icon(Icons.visibility_off_outlined), title: const Text('Bu reklamı gösterme'), onTap: () => Navigator.pop(x, 'hide')),
      ]),
    ),
  );
  if (v != 'hide') return;
  _event(s.id, 'hide');
  ref.read(hiddenSponsorsProvider.notifier).update((x) => {...x, s.id});
  if (context.mounted) showMessage(context, 'Bu reklam sana bir daha gösterilmeyecek.');
}

/// İlan ekranda yarısı görünür halde bir saniye kalınca görüntülenme sayılır.
class _Seen extends StatefulWidget {
  const _Seen({required this.sponsor, required this.child});
  final Sponsor sponsor;
  final Widget child;
  @override
  State<_Seen> createState() => _SeenState();
}

class _SeenState extends State<_Seen> {
  Timer? _timer;
  bool _sent = false;
  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => VisibilityDetector(
        key: ValueKey('sponsor-${widget.sponsor.id}-${identityHashCode(this)}'),
        onVisibilityChanged: (v) {
          if (_sent || !mounted) return;
          if (v.visibleFraction < .5) {
            _timer?.cancel();
            _timer = null;
          } else {
            _timer ??= Timer(const Duration(seconds: 1), () {
              _sent = true;
              _event(widget.sponsor.id, 'view');
            });
          }
        },
        child: widget.child,
      );
}

/// Akıştaki reklam. Paylaşımla karışmasın diye "Reklam" yazısı her zaman görünür.
class SponsorCard extends ConsumerWidget {
  const SponsorCard(this.sponsor, {super.key, this.preview = false});
  final Sponsor sponsor;

  /// Yönetimdeki önizleme: sayılmaz, menüsü yoktur.
  final bool preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    void open() => preview ? null : _openSponsor(context, sponsor);
    final card = Container(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.outlineVariant))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 10),
          child: Row(children: [
            Avatar(name: sponsor.advertiser, size: 44),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(sponsor.advertiser, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium?.copyWith(height: 1.2)),
                const SizedBox(height: 2),
                Text('Reklam', style: t.bodySmall?.copyWith(height: 1.2, fontWeight: FontWeight.w600)),
              ]),
            ),
            if (preview) const SizedBox(height: 48) else IconButton(tooltip: 'Reklam seçenekleri', onPressed: () => _sponsorMenu(context, ref, sponsor), icon: const Icon(Icons.more_horiz_rounded)),
          ]),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: Text(sponsor.body, style: const TextStyle(fontSize: 17, height: 1.4))),
        if (sponsor.image.isNotEmpty)
          GestureDetector(onTap: open, child: AspectRatio(aspectRatio: 1.2, child: CachedNetworkImage(imageUrl: sponsor.image, fit: BoxFit.cover, width: double.infinity, errorWidget: (_, __, ___) => ColoredBox(color: c.surfaceContainerLow)))),
        Material(
          color: c.surfaceContainerLow,
          child: InkWell(
            onTap: open,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
              child: Row(children: [Expanded(child: Text(sponsor.button, style: t.titleMedium)), const Icon(Icons.chevron_right_rounded)]),
            ),
          ),
        ),
      ]),
    );
    return preview ? card : _Seen(sponsor: sponsor, child: card);
  }
}

/// Kısa videoların arasındaki tam ekran reklam. Kaydırınca geçilir, bekletmez.
class SponsorReel extends ConsumerWidget {
  const SponsorReel(this.sponsor, {super.key});
  final Sponsor sponsor;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Seen(
        sponsor: sponsor,
        child: Stack(fit: StackFit.expand, children: [
          if (sponsor.image.isEmpty) const ColoredBox(color: Palet.navy) else CachedNetworkImage(imageUrl: sponsor.image, fit: BoxFit.cover, errorWidget: (_, __, ___) => const ColoredBox(color: Palet.navy)),
          const IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment(0, -.1), end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xD9000000)])))),
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(sponsor.advertiser, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(28, color: Colors.white)),
                        const Text('Reklam', style: TextStyle(color: Palet.cream, fontSize: 15, fontWeight: FontWeight.w700)),
                      ]),
                    ),
                    IconButton(tooltip: 'Reklam seçenekleri', onPressed: () => _sponsorMenu(context, ref, sponsor), icon: const Icon(Icons.more_horiz_rounded, color: Colors.white)),
                  ]),
                  const SizedBox(height: 8),
                  Text(sponsor.body, maxLines: 5, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 17, height: 1.35)),
                  const SizedBox(height: 14),
                  FilledButton(onPressed: () => _openSponsor(context, sponsor), child: Text(sponsor.button)),
                ]),
              ),
            ),
          ),
        ]),
      );
}

/// Oyun merkezindeki ince reklam satırı.
class SponsorStrip extends ConsumerWidget {
  const SponsorStrip({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = watchSponsors(ref, 'oyun').firstOrNull;
    if (s == null) return const SizedBox.shrink();
    final c = Theme.of(context).colorScheme;
    return _Seen(
      sponsor: s,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        child: Material(
          color: c.surfaceContainerLow,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _openSponsor(context, s),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 0, 12),
              child: Row(children: [
                if (s.image.isNotEmpty) Padding(padding: const EdgeInsets.only(right: 12), child: ClipRRect(borderRadius: BorderRadius.circular(12), child: CachedNetworkImage(imageUrl: s.image, width: 56, height: 56, fit: BoxFit.cover, errorWidget: (_, __, ___) => const SizedBox(width: 56, height: 56)))),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Reklam, ${s.advertiser}', maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(s.body, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyLarge),
                  ]),
                ),
                IconButton(tooltip: 'Reklam seçenekleri', onPressed: () => _sponsorMenu(context, ref, s), icon: const Icon(Icons.more_horiz_rounded)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Plus üyelik. Satın alma, uygulama Google Play'e çıkınca bağlanacak.
class PlusScreen extends ConsumerWidget {
  const PlusScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(monetizationProvider).valueOrNull ?? const Monetization();
    final d = m.plusUntil;
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: const PageHeader(title: 'BASEBALL Plus'),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 28), children: [
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(color: Palet.navy, borderRadius: BorderRadius.circular(24)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(m.plus ? 'Plus üyesisin' : 'Daha az reklam, daha çok spor', style: display(34, color: Palet.cream)),
            const SizedBox(height: 6),
            Text(m.plus && d != null ? '${d.day}.${d.month.toString().padLeft(2, '0')}.${d.year} gününe kadar geçerli.' : 'Üyeliğin BASEBALL’un büyümesine destek olur.', style: const TextStyle(color: Colors.white, fontSize: 17)),
          ]),
        ),
        const SizedBox(height: 18),
        for (final (icon, title, text) in const [
          (Icons.block_rounded, 'Reklamsız', 'Akışta, videolarda ve oyunlarda reklam görmezsin.'),
          (Icons.verified_outlined, 'Plus rozeti', 'Profilinde adının altında görünür.'),
        ])
          ListTile(contentPadding: EdgeInsets.zero, leading: Icon(icon, size: 30), title: Text(title), subtitle: Text(text)),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.auto_awesome_outlined, size: 30),
          title: const Text('Özel çerçeve'),
          subtitle: Text(m.plus ? 'Kuyruklu Yıldız çerçevesi Mağaza’da sana açıldı.' : 'Kuyruklu Yıldız çerçevesini yalnızca Plus üyeleri takabilir.'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => context.push('/store'),
        ),
        const SizedBox(height: 10),
        Text('Maç skorları, gol bildirimleri, mesajlar, oyunlar ve gizlilik ayarları herkese ücretsiz kalır.', style: t.bodyMedium),
        if (!m.plus) ...[
          const SizedBox(height: 18),
          const FilledButton(onPressed: null, child: Text('Yakında')),
        ],
      ]),
    );
  }
}
