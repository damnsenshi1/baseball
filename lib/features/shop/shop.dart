import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/design/bb.dart';
import '../../providers/user_provider.dart';
import '../auth/data/account_switcher.dart';
import '../profile/data/game_repository.dart';
import '../profile/profile_dashboard.dart' show ProfileCover;
import 'shop_art.dart';

class ShopItem {
  const ShopItem({required this.code, required this.slot, required this.name, this.desc = '', this.rarity = 'standart', this.price = 0, this.full = 0, this.deal = false, this.plus = false, this.owned = false});
  final String code, slot, name, desc, rarity;
  final int price, full;
  final bool deal, plus, owned;

  static ShopItem from(Map<dynamic, dynamic> r) => ShopItem(
        code: '${r['code']}', slot: '${r['slot']}', name: '${r['name']}', desc: '${r['desc'] ?? ''}', rarity: '${r['rarity']}',
        price: (r['price'] as num?)?.toInt() ?? 0, full: (r['full'] as num?)?.toInt() ?? 0, deal: r['deal'] == true, plus: r['plus'] == true, owned: r['owned'] == true, //
      );

  /// Çizimi olmayan (daha yeni sürümde eklenmiş) ürün gösterilmez.
  bool get drawable => switch (slot) { 'cerceve' => FramedAvatar.has(code), 'kapak' => CoverArt.has(code), 'rozet' => BadgeArt.has(code), 'kart' => CardArt.has(code), _ => false };
}

class Shop {
  const Shop({this.bp = 0, this.items = const [], this.endsAt});
  final int bp;
  final List<ShopItem> items;
  final DateTime? endsAt;
  List<ShopItem> get deals => [for (final i in items) if (i.deal && !i.owned) i];
}

final shopProvider = FutureProvider<Shop>((ref) async {
  ref.watch(authScopeProvider);
  final r = Map<String, dynamic>.from(await Supabase.instance.client.rpc('shop') as Map);
  return Shop(bp: (r['bp'] as num?)?.toInt() ?? 0, endsAt: DateTime.tryParse('${r['ends_at']}'), items: [for (final x in (r['items'] as List?) ?? const []) ShopItem.from(x as Map)].where((i) => i.drawable).toList());
});

Future<void> wearItem(WidgetRef ref, String slot, String code) async {
  await Supabase.instance.client.rpc('shop_wear', params: {'p_slot': slot, 'p_code': code});
  ref.invalidate(gameStatsProvider);
  await ref.read(userProfileProvider.notifier).load();
}

String wornIn(GameStats s, String slot) => switch (slot) { 'cerceve' => s.frame, 'kapak' => s.theme, 'rozet' => s.teamBadge, _ => s.featuredCard };

const shopSlots = [('cerceve', 'Çerçeveler'), ('kapak', 'Kapaklar'), ('rozet', 'Rozetler'), ('kart', 'Kartlar')];
const _rarities = {'standart': ('Standart', Color(0xFF52657A)), 'nadir': ('Nadir', Color(0xFF1F6FB8)), 'destansi': ('Destansı', Color(0xFF7B3FC4)), 'efsane': ('Efsane', Color(0xFFA36A08))};

/// Ürünün kendisi, kendi resminle.
class ShopArt extends ConsumerWidget {
  const ShopArt(this.item, {super.key, this.animate = false});
  final ShopItem item;
  final bool animate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Theme.of(context).colorScheme, me = ref.watch(userProfileProvider);
    final name = me.displayName.isEmpty ? me.username : me.displayName;
    return LayoutBuilder(builder: (context, box) {
      final side = box.biggest.shortestSide;
      return switch (item.slot) {
        'cerceve' => ColoredBox(color: c.surfaceContainerLow, child: Center(child: FramedAvatar(frame: item.code, size: side * .56, animate: animate, child: Avatar(name: name, url: me.avatarUrl, size: side * .56)))),
        'kapak' => CoverArt(item.code),
        'rozet' => ColoredBox(color: c.surfaceContainerLow, child: Center(child: BadgeArt(item.code, size: side * .6))),
        _ => ColoredBox(
            color: c.surfaceContainerLow,
            child: Center(
              child: SizedBox(
                height: side * .86,
                width: side * .62,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(side * .05),
                  child: Stack(fit: StackFit.expand, children: [
                    CardArt(item.code),
                    Positioned(left: side * .05, bottom: side * .05, right: side * .04, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Avatar(name: name, url: me.avatarUrl, size: side * .2), SizedBox(height: side * .03), Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(side * .085, color: CardArt.ink(item.code)))])),
                  ]),
                ),
              ),
            ),
          ),
      };
    });
  }
}

class _Price extends StatelessWidget {
  const _Price(this.item, {this.worn = false, this.color});
  final ShopItem item;
  final bool worn;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final main = color ?? c.onSurface;
    if (worn || item.owned) return Text(worn ? 'Kullanıyorsun' : 'Senin', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color ?? c.primary));
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: '${item.price} puan', style: TextStyle(fontWeight: FontWeight.w700, color: main)),
        if (item.deal) const TextSpan(text: '   '),
        if (item.deal) TextSpan(text: '${item.full}', style: TextStyle(color: main.withValues(alpha: .65), decoration: TextDecoration.lineThrough)),
      ]),
      maxLines: 1,
      style: const TextStyle(fontSize: 15),
    );
  }
}

class StoreScreen extends ConsumerStatefulWidget {
  const StoreScreen({super.key});
  @override
  ConsumerState<StoreScreen> createState() => _StoreState();
}

class _StoreState extends ConsumerState<StoreScreen> {
  /// Boş: hepsi. 'benim': satın alınanlar.
  String _slot = '';

  static String _left(DateTime? end) {
    if (end == null) return '';
    final d = end.difference(DateTime.now());
    return d.inDays > 0 ? '${d.inDays} gün sonra değişir' : '${d.inHours.clamp(1, 24)} saat sonra değişir';
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme, t = Theme.of(context).textTheme;
    final shop = ref.watch(shopProvider), s = ref.watch(gameStatsProvider).valueOrNull ?? const GameStats();
    final data = shop.valueOrNull;
    void open(ShopItem i) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ShopItemScreen(item: i)));
    if (data == null) {
      return Scaffold(
        appBar: const PageHeader(title: 'Mağaza'),
        body: shop.hasError ? EmptyNote(text: 'Mağaza yüklenemedi. Bağlantını kontrol et.', action: 'Tekrar dene', onAction: () => ref.invalidate(shopProvider)) : const Center(child: CircularProgressIndicator()),
      );
    }
    final list = [for (final i in data.items) if (_slot.isEmpty || (_slot == 'benim' ? i.owned && i.full > 0 : i.slot == _slot)) i];
    final owned = data.items.where((i) => i.owned).length;
    return Scaffold(
      appBar: PageHeader(title: 'Mağaza', actions: [TextButton(onPressed: () => context.push('/profile-customize'), child: const Text('Görünümüm'))]),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(shopProvider.future),
        child: CustomScrollView(slivers: [
          SliverToBoxAdapter(
            child: Container(
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              padding: const EdgeInsets.fromLTRB(20, 14, 14, 14),
              decoration: BoxDecoration(color: Palet.navy, borderRadius: BorderRadius.circular(24)),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    FittedBox(child: Text('${data.bp} puan', style: display(40, color: Palet.cream, height: 1.05))),
                    Text('$owned / ${data.items.length} ürün sende', style: const TextStyle(color: Colors.white, fontSize: 15)),
                  ]),
                ),
                const SizedBox(width: 10),
                FilledButton(style: FilledButton.styleFrom(backgroundColor: Palet.cream, foregroundColor: Palet.navy, minimumSize: const Size(0, 46)), onPressed: () => context.push('/missions'), child: const Text('Puan kazan')),
              ]),
            ),
          ),
          if (data.deals.isNotEmpty && _slot.isEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 22, 16, 10),
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: Text('Haftanın vitrini', style: t.titleLarge)), Text(_left(data.endsAt), style: t.bodySmall)]),
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 216,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: data.deals.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (_, n) => _Deal(item: data.deals[n], onTap: () => open(data.deals[n])),
                ),
              ),
            ),
          ],
          SliverToBoxAdapter(
            child: SizedBox(
              height: 70,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 16, 8, 6), children: [
                for (final (k, label) in [('', 'Hepsi'), ...shopSlots, ('benim', 'Bende olanlar')])
                  Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(label), selected: _slot == k, onSelected: (_) => setState(() => _slot = k))),
              ]),
            ),
          ),
          if (list.isEmpty)
            const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(30), child: EmptyNote(text: 'Henüz bir ürün almadın.')))
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 18, crossAxisSpacing: 12, mainAxisExtent: 150 + MediaQuery.textScalerOf(context).scale(66)),
                itemCount: list.length,
                itemBuilder: (_, n) {
                  final i = list[n], worn = wornIn(s, i.slot) == i.code, rare = _rarities[i.rarity]!;
                  return Semantics(
                    button: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => open(i),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(
                          child: Container(
                            width: double.infinity,
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(borderRadius: BorderRadius.circular(20)),
                            foregroundDecoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: Border.all(color: worn ? c.primary : rare.$2.withValues(alpha: i.rarity == 'standart' ? .18 : .75), width: worn ? 3 : 1.6)),
                            child: ShopArt(i),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(i.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
                        Text(i.plus ? '${rare.$1}, Plus' : rare.$1, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Theme.of(context).brightness == Brightness.dark ? Color.lerp(rare.$2, Colors.white, .45) : rare.$2)),
                        _Price(i, worn: worn),
                      ]),
                    ),
                  );
                },
              ),
            ),
        ]),
      ),
    );
  }
}

class _Deal extends StatelessWidget {
  const _Deal({required this.item, required this.onTap});
  final ShopItem item;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: SizedBox(
          width: 268,
          child: Material(
            color: Palet.navy,
            borderRadius: BorderRadius.circular(24),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: ShopArt(item)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.15,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(23, color: Colors.white)), _Price(item, color: Palet.cream)]),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );
}

/// Profilinin seçili ürünlerle nasıl görüneceği.
class ProfileLook extends ConsumerWidget {
  const ProfileLook({super.key, this.wear});

  /// Üzerinde denenen ürün.
  final ShopItem? wear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Theme.of(context).colorScheme, me = ref.watch(userProfileProvider), s = ref.watch(gameStatsProvider).valueOrNull ?? const GameStats();
    final name = me.displayName.isEmpty ? me.username : me.displayName;
    String at(String slot) => wear?.slot == slot ? wear!.code : wornIn(s, slot);
    final card = at('kart'), badge = at('rozet'), ink = CardArt.has(card) ? CardArt.ink(card) : Palet.navy;
    if (wear?.slot == 'kart') {
      return Center(
        child: SizedBox(
          width: 236,
          height: 330,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Stack(fit: StackFit.expand, children: [
              CardArt(card),
              Padding(
                padding: const EdgeInsets.all(20),
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.1,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('BASEBALL', style: display(20, color: ink)),
                    const Spacer(),
                    FramedAvatar(frame: at('cerceve'), size: 92, child: Avatar(name: name, url: me.avatarUrl, size: 92)),
                    const SizedBox(height: 8),
                    Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: display(32, color: ink, height: 1)),
                    Text('Seviye ${s.level}', style: TextStyle(color: ink, fontSize: 16)),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      );
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(24), border: Border.all(color: c.outlineVariant)),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          height: 218,
          child: Stack(children: [
            Positioned.fill(bottom: 66, child: ProfileCover(url: wear?.slot == 'kapak' ? '' : me.coverUrl, theme: at('kapak'))),
            Positioned(left: 8, bottom: 0, child: FramedAvatar(frame: at('cerceve'), size: 104, child: Avatar(name: name, url: me.avatarUrl, size: 104))),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 2, 18, 18),
          child: Row(children: [
            Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(30, color: c.onSurface))),
            if (BadgeArt.has(badge)) Padding(padding: const EdgeInsets.only(left: 9), child: BadgeArt(badge, size: wear?.slot == 'rozet' ? 38 : 28)),
          ]),
        ),
      ]),
    );
  }
}

class ShopItemScreen extends ConsumerStatefulWidget {
  const ShopItemScreen({super.key, required this.item});
  final ShopItem item;
  @override
  ConsumerState<ShopItemScreen> createState() => _ShopItemState();
}

class _ShopItemState extends ConsumerState<ShopItemScreen> with SingleTickerProviderStateMixin {
  late final _party = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));
  bool _busy = false;

  @override
  void dispose() {
    _party.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
    } on PostgrestException catch (e) {
      ref.invalidate(shopProvider);
      if (mounted) {
        showMessage(context, e.message.contains('fiyat_degisti') ? 'Vitrin yenilendi, güncel fiyata bak.' : e.message.contains('puan_yetersiz') ? 'Puanın bu ürüne yetmiyor.' : e.message.contains('plus_gerekli') ? 'Bu ürün Plus üyeler için.' : 'İşlem tamamlanamadı. Puanın eksilmedi.');
      }
    } catch (_) {
      if (mounted) showMessage(context, 'Bağlantı kurulamadı. Tekrar dene.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _buy(ShopItem i, int bp) async {
    if (!await askConfirm(context, title: '${i.name} alınsın mı?', text: '${i.price} puan harcanacak, ${bp - i.price} puanın kalacak.', yes: 'Al')) return;
    await _run(() async {
      await Supabase.instance.client.rpc('shop_buy', params: {'p_code': i.code, 'p_price': i.price});
      await wearItem(ref, i.slot, i.code);
      ref.invalidate(shopProvider);
      await ref.read(shopProvider.future);
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      if (!MediaQuery.disableAnimationsOf(context)) _party.forward(from: 0);
      showMessage(context, '${i.name} artık senin ve profilinde.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme, shop = ref.watch(shopProvider).valueOrNull ?? const Shop();
    final i = shop.items.where((x) => x.code == widget.item.code).firstOrNull ?? widget.item;
    final s = ref.watch(gameStatsProvider).valueOrNull ?? const GameStats();
    final worn = wornIn(s, i.slot) == i.code, short = !i.owned && shop.bp < i.price, rare = _rarities[i.rarity]!;
    return Scaffold(
      appBar: const PageHeader(title: 'Üzerinde dene'),
      body: Stack(children: [
        ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 24), children: [
          ProfileLook(wear: i),
          const SizedBox(height: 22),
          Text(i.name, style: t.headlineMedium),
          const SizedBox(height: 4),
          Text('${rare.$1}. ${i.desc}', style: t.bodyLarge),
          if (i.deal && !i.owned) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Bu hafta ${i.full} yerine ${i.price} puan.', style: t.titleMedium)),
          if (short) ...[
            const SizedBox(height: 18),
            ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: (shop.bp / i.price).clamp(0, 1).toDouble(), minHeight: 10)),
            const SizedBox(height: 7),
            Text('${shop.bp} / ${i.price} puan. ${i.price - shop.bp} puan daha gerekiyor.', style: t.bodyMedium),
          ],
        ]),
        IgnorePointer(child: AnimatedBuilder(animation: _party, builder: (_, __) => _party.isAnimating ? CustomPaint(size: Size.infinite, painter: _Confetti(_party.value)) : const SizedBox.shrink())),
      ]),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: worn
            ? OutlinedButton(onPressed: _busy ? null : () => _run(() => wearItem(ref, i.slot, '')), child: const Text('Profilinden çıkar'))
            : i.owned
                ? FilledButton(onPressed: _busy ? null : () => _run(() async {
                      await wearItem(ref, i.slot, i.code);
                      if (context.mounted) showMessage(context, '${i.name} profilinde.');
                    }), child: const Text('Kullan'))
                : short
                    ? FilledButton(onPressed: () => context.push('/missions'), child: const Text('Puan kazan'))
                    : FilledButton(onPressed: _busy ? null : () => _buy(i, shop.bp), child: Text(_busy ? 'Bekle' : '${i.price} puana al')),
      ),
    );
  }
}

class _Confetti extends CustomPainter {
  const _Confetti(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size s) {
    const colors = [Color(0xFFF2C94C), Palet.red, Palet.navy, Color(0xFF3FA7E0), Color(0xFF2F9E5B)];
    for (var i = 0; i < 90; i++) {
      final a = (i * 137.5) % 360 / 57.3, speed = .35 + (i * 53 % 100) / 130;
      final x = s.width / 2 + s.width * .75 * speed * t * (i.isEven ? 1 : -1) * (.2 + (i * 29 % 80) / 100), y = s.height * .42 - s.height * .75 * speed * t + s.height * 1.15 * t * t;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(a + t * 9);
      canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: 11, height: 6), Paint()..color = colors[i % 5].withValues(alpha: (1.6 - t * 1.6).clamp(0, 1)));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Confetti old) => old.t != t;
}

/// Sahip olduklarından profil görünümünü seçme.
class ProfileCustomizeScreen extends ConsumerStatefulWidget {
  const ProfileCustomizeScreen({super.key});
  @override
  ConsumerState<ProfileCustomizeScreen> createState() => _CustomizeState();
}

class _CustomizeState extends ConsumerState<ProfileCustomizeScreen> {
  bool _busy = false;

  Future<void> _pick(String slot, String code) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await wearItem(ref, slot, code);
    } catch (_) {
      if (mounted) showMessage(context, 'Kaydedilemedi. Bağlantını kontrol edip tekrar dene.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme, s = ref.watch(gameStatsProvider).valueOrNull ?? const GameStats();
    final shop = ref.watch(shopProvider), items = shop.valueOrNull?.items ?? const <ShopItem>[];
    Widget pick(Widget art, String label, bool on, VoidCallback tap) => Semantics(
          button: true,
          selected: on,
          child: GestureDetector(
            onTap: tap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: SizedBox(
                width: 104,
                child: Column(children: [
                  Container(width: 104, height: 92, clipBehavior: Clip.antiAlias, decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: c.surfaceContainerLow), foregroundDecoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: on ? c.primary : c.outlineVariant, width: on ? 3 : 1)), child: art),
                  const SizedBox(height: 6),
                  Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: on ? FontWeight.w700 : FontWeight.w500)),
                ]),
              ),
            ),
          ),
        );
    return Scaffold(
      appBar: PageHeader(title: 'Profil görünümü', actions: [TextButton(onPressed: () => context.push('/store'), child: const Text('Mağaza'))]),
      body: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
        const Padding(padding: EdgeInsets.fromLTRB(16, 4, 16, 0), child: ProfileLook()),
        if (_busy) const LinearProgressIndicator(),
        if (shop.hasError && items.isEmpty) EmptyNote(text: 'Ürünlerin yüklenemedi.', action: 'Tekrar dene', onAction: () => ref.invalidate(shopProvider)),
        for (final (slot, title) in shopSlots) ...[
          SectionTitle(title),
          SizedBox(
            height: 100 + MediaQuery.textScalerOf(context).scale(22),
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
              pick(const Icon(Icons.block_rounded), 'Yok', !items.any((i) => i.code == wornIn(s, slot)), () => _pick(slot, '')),
              for (final i in items) if (i.slot == slot && i.owned) pick(ShopArt(i), i.name, wornIn(s, slot) == i.code, () => _pick(slot, i.code)),
              pick(const Icon(Icons.add_rounded), 'Mağaza', false, () => context.push('/store')),
            ]),
          ),
        ],
      ]),
    );
  }
}
