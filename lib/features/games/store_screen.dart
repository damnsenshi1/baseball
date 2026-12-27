import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/bb.dart';
import '../../providers/user_provider.dart';
import '../profile/data/game_repository.dart';
import '../profile/data/store_catalog.dart';
import '../profile/profile_dashboard.dart' show ProfileCover, frameColors;

const _covers = {'Tema', 'Takım', 'Arka Plan'};
const _shelves = [
  ('Çerçeveler', {'Çerçeve'}),
  ('Kapaklar', _covers),
  ('Rozetler', {'Takım Logosu', 'Rozet'}),
  ('Kartlar', {'Oyuncu Kartı', 'Kart'}),
];

bool _inUse(StoreItemSpec i, GameStats s) =>
    i.type == 'Çerçeve' ? s.frame == i.id : i.type == 'Takım Logosu' ? s.teamBadge == i.id : i.type == 'Oyuncu Kartı' ? s.featuredCard == i.id : _covers.contains(i.type) && s.theme == i.id;

/// Ürünün kendisi: çerçeve, kapak, rozet ya da kart.
class StoreArt extends ConsumerWidget {
  const StoreArt({super.key, required this.item});
  final StoreItemSpec item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Theme.of(context).colorScheme;
    final me = ref.watch(userProfileProvider);
    final name = me.displayName.isEmpty ? 'B' : me.displayName;
    final fill = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: item.colors);
    if (item.type == 'Çerçeve') {
      return ColoredBox(
        color: c.surfaceContainerLow,
        child: Center(child: Container(padding: const EdgeInsets.all(6), decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: frameColors(item.id))), child: Avatar(name: name, url: me.avatarUrl, size: 78))),
      );
    }
    if (_covers.contains(item.type)) return ProfileCover(theme: item.id);
    if (item.type == 'Oyuncu Kartı') {
      return DecoratedBox(
        decoration: BoxDecoration(gradient: fill),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.rarity, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
            const Spacer(),
            Text(item.label, style: display(58, color: Colors.white, height: .9)),
          ]),
        ),
      );
    }
    return ColoredBox(
      color: c.surfaceContainerLow,
      child: Center(
        child: Container(
          width: 84,
          height: 84,
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, gradient: fill),
          child: item.label.isEmpty ? Icon(item.icon, color: Colors.white, size: 36) : Text(item.label, style: display(30, color: Colors.white)),
        ),
      ),
    );
  }
}

class StoreScreen extends ConsumerStatefulWidget {
  const StoreScreen({super.key});
  @override
  ConsumerState<StoreScreen> createState() => _StoreState();
}

class _StoreState extends ConsumerState<StoreScreen> {
  bool _busy = false;

  Future<void> _run(Future<void> Function(GameRepository) job, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job(ref.read(gameRepositoryProvider));
      if (mounted) showMessage(context, done);
    } catch (_) {
      if (mounted) showMessage(context, 'İşlem tamamlanamadı. Puanın eksilmediyse tekrar deneyebilirsin.');
    } finally {
      ref.invalidate(inventoryProvider);
      ref.invalidate(gameStatsProvider);
      ref.read(userProfileProvider.notifier).load();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _wear(GameRepository repo, StoreItemSpec i) async {
    if (i.type == 'Takım Logosu') return repo.equipTeamBadge(i.id);
    if (i.type == 'Oyuncu Kartı') return repo.equipFeaturedCard(i.id);
    final s = await repo.get();
    await (i.type == 'Çerçeve' ? repo.saveStyle(s.theme, i.id) : repo.saveStyle(i.id, s.frame));
  }

  Future<void> _open(StoreItemSpec i, GameStats s, bool owned) async {
    final use = _inUse(i, s), short = !owned && s.bp < i.price;
    final label = use ? 'Kullanıyorsun' : owned ? (i.isEquipable ? 'Kullan' : 'Koleksiyonunda') : short ? '${i.price - s.bp} puan daha gerekiyor' : '${i.price} puana al';
    final go = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(borderRadius: BorderRadius.circular(18), child: SizedBox(height: 190, width: double.infinity, child: StoreArt(item: i))),
            const SizedBox(height: 16),
            Text(i.name, style: Theme.of(sheet).textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text(i.desc, style: Theme.of(sheet).textTheme.bodyLarge),
            const SizedBox(height: 18),
            SizedBox(width: double.infinity, child: FilledButton(onPressed: use || short || (owned && !i.isEquipable) ? null : () => Navigator.pop(sheet, true), child: Text(label))),
          ]),
        ),
      ),
    );
    if (go != true || !mounted) return;
    if (owned) {
      await _run((r) => _wear(r, i), '${i.name} profiline uygulandı.');
    } else {
      await _run((r) async {
        await r.purchaseStoreItem(i.id);
        if (i.isEquipable) await _wear(r, i);
      }, i.isEquipable ? '${i.name} senin. Profiline uygulandı.' : '${i.name} koleksiyonuna eklendi.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final s = ref.watch(gameStatsProvider).valueOrNull ?? const GameStats();
    final mine = ref.watch(inventoryProvider).valueOrNull ?? const <String>[];
    return DefaultTabController(
      length: _shelves.length,
      child: Scaffold(
        appBar: PageHeader(title: 'Mağaza', actions: [
          Container(padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7), decoration: BoxDecoration(color: c.tertiaryContainer, borderRadius: BorderRadius.circular(20)), child: Text('${s.bp} puan', style: TextStyle(color: c.onTertiaryContainer, fontWeight: FontWeight.w700, fontSize: 15))),
          const SizedBox(width: 8),
        ]),
        body: Column(children: [
          if (_busy) const LinearProgressIndicator(),
          TabBar(isScrollable: true, tabs: [for (final x in _shelves) Tab(text: x.$1)]),
          Expanded(
            child: TabBarView(children: [
              for (final shelf in _shelves)
                Builder(builder: (_) {
                  final items = [for (final i in storeCatalog) if (shelf.$2.contains(i.type)) i];
                  return GridView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 16, crossAxisSpacing: 12, mainAxisExtent: 176 + MediaQuery.textScalerOf(context).scale(40)),
                    itemCount: items.length,
                    itemBuilder: (_, n) {
                      final i = items[n], owned = i.isFree || mine.contains(i.id), use = _inUse(i, s);
                      return GestureDetector(
                        onTap: () => _open(i, s, owned),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(18), child: SizedBox(width: double.infinity, child: StoreArt(item: i)))),
                          const SizedBox(height: 8),
                          Text(i.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
                          Text(use ? 'Kullanıyorsun' : owned ? 'Senin' : '${i.price} puan', style: TextStyle(fontSize: 14, color: use ? c.primary : c.onSurfaceVariant, fontWeight: use ? FontWeight.w700 : FontWeight.w500)),
                        ]),
                      );
                    },
                  );
                }),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Profil kapağı ve resim çerçevesi seçimi.
class ProfileCustomizeScreen extends ConsumerStatefulWidget {
  const ProfileCustomizeScreen({super.key});
  @override
  ConsumerState<ProfileCustomizeScreen> createState() => _CustomizeState();
}

class _CustomizeState extends ConsumerState<ProfileCustomizeScreen> {
  String? _theme, _frame;
  bool _busy = false;

  Future<void> _save(String theme, String frame) async {
    setState(() => _busy = true);
    try {
      await ref.read(gameRepositoryProvider).saveStyle(theme, frame);
      ref.invalidate(gameStatsProvider);
      ref.read(userProfileProvider.notifier).load();
      if (!mounted) return;
      showMessage(context, 'Profil görünümün kaydedildi.');
      Navigator.pop(context);
    } catch (_) {
      if (mounted) showMessage(context, 'Kaydedilemedi. Bağlantını kontrol edip tekrar dene.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final s = ref.watch(gameStatsProvider).valueOrNull ?? const GameStats();
    final mine = ref.watch(inventoryProvider).valueOrNull ?? const <String>[];
    final me = ref.watch(userProfileProvider);
    final theme = _theme ?? s.theme, frame = _frame ?? s.frame;
    final themes = {'night_stand', 'stadium_lights', 'pulse_bg', s.theme, for (final i in storeCatalog) if (_covers.contains(i.type) && mine.contains(i.id)) i.id};
    final frames = {'classic', 'streak_frame', 'champ_frame', 'fire_frame', s.frame, for (final i in storeCatalog) if (i.type == 'Çerçeve' && mine.contains(i.id)) i.id};
    Widget pick(Widget art, String label, bool on, VoidCallback tap) => Semantics(
          button: true,
          selected: on,
          child: GestureDetector(
            onTap: tap,
            child: SizedBox(
              width: 100,
              child: Column(children: [
                Container(width: 92, height: 74, clipBehavior: Clip.antiAlias, decoration: BoxDecoration(borderRadius: BorderRadius.circular(16)), foregroundDecoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: on ? c.primary : c.outlineVariant, width: on ? 3 : 1)), child: art),
                const SizedBox(height: 6),
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: on ? FontWeight.w700 : FontWeight.w500)),
              ]),
            ),
          ),
        );
    Widget shelf(List<Widget> list) => SizedBox(height: 84 + MediaQuery.textScalerOf(context).scale(22), child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: list));
    return Scaffold(
      appBar: const PageHeader(title: 'Profil görünümü'),
      body: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        SizedBox(
          height: 226,
          child: Stack(children: [
            Positioned.fill(bottom: 70, child: ProfileCover(theme: theme)),
            Positioned(
              left: 16,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(shape: BoxShape.circle, color: c.surface, gradient: frame == 'classic' ? null : LinearGradient(colors: frameColors(frame))),
                child: Avatar(name: me.displayName.isEmpty ? me.username : me.displayName, url: me.avatarUrl, size: 110),
              ),
            ),
          ]),
        ),
        const SectionTitle('Kapak'),
        shelf([for (final t in themes) pick(ProfileCover(theme: t), t == 'night_stand' ? 'Klasik' : GameRepository.themeLabel(t), theme == t, () => setState(() => _theme = t))]),
        const SectionTitle('Resim çerçevesi'),
        shelf([
          for (final f in frames)
            pick(
              Center(child: Container(padding: const EdgeInsets.all(4), decoration: BoxDecoration(shape: BoxShape.circle, gradient: f == 'classic' ? null : LinearGradient(colors: frameColors(f))), child: Avatar(name: me.displayName.isEmpty ? 'B' : me.displayName, url: me.avatarUrl, size: 48))),
              GameRepository.frameLabel(f),
              frame == f,
              () => setState(() => _frame = f),
            ),
        ]),
        const SizedBox(height: 10),
        SettingRow('Mağazada daha fazlası', onTap: () => context.push('/store')),
      ]),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton(onPressed: _busy || (theme == s.theme && frame == s.frame) ? null : () => _save(theme, frame), child: Text(_busy ? 'Kaydediliyor' : 'Kaydet')),
      ),
    );
  }
}
