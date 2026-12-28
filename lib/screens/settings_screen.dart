import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_update/app_update_service.dart';
import '../core/design/bb.dart';
import '../features/auth/data/account_switcher.dart';
import '../features/auth/data/auth_repository.dart';
import '../features/moderation/moderation_access.dart';
import '../features/monetization/monetization.dart';
import '../features/v23/v23_social_repository.dart';
import '../providers/app_settings_provider.dart';
import '../providers/user_provider.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(authScopeProvider);
    final s = ref.watch(appSettingsProvider);
    final n = ref.read(appSettingsProvider.notifier);
    final me = ref.watch(userProfileProvider);
    final follows = ref.watch(followedEntitiesProvider).valueOrNull?.length ?? 0;
    final c = Theme.of(context).colorScheme;
    final name = me.displayName.isEmpty ? me.username : me.displayName;
    void go(String path) => context.push(path);
    return Scaffold(
      appBar: const PageHeader(title: 'Ayarlar'),
      body: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Material(
            color: c.tertiaryContainer,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => go('/settings/account'),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  Avatar(name: name, url: me.avatarUrl, size: 56),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(23, color: c.onTertiaryContainer)),
                      Text('Hesap, e-posta ve şifre', style: TextStyle(fontSize: 15, color: c.onTertiaryContainer)),
                    ]),
                  ),
                  Icon(Icons.chevron_right_rounded, color: c.onTertiaryContainer),
                ]),
              ),
            ),
          ),
        ),
        SettingRow('Görünüm', value: switch (s.themeMode) { ThemeMode.dark => 'Koyu', ThemeMode.system => 'Telefonla aynı', _ => 'Açık' }, onTap: () => go('/settings/appearance')),
        SettingRow('Bildirimler', value: s.notifications ? 'Açık' : 'Kapalı', onTap: () => go('/settings/notifications')),
        SettingRow('Gizlilik ve engellenenler', onTap: () => go('/settings/privacy')),
        SettingRow('Güvenlik ve oturumlar', onTap: () => go('/settings/security')),
        SettingRow('Sporlarım ve takımlarım', value: '${follows + me.favoriteTeams.length}', onTap: () => go('/sports-following')),
        SettingRow('Telefon izinleri', onTap: () => go('/settings/permissions')),
        if (ref.watch(monetizationProvider).valueOrNull case final m? when m.plusOn || m.plus) SettingRow('BASEBALL Plus', value: m.plus ? 'Açık' : '', onTap: () => go('/plus')),
        SettingRow('Yardım ve destek', onTap: () => go('/support-center')),
        const _Version(),
        if (ref.watch(moderationAccessProvider).valueOrNull == true) SettingRow('Yönetim', onTap: () => go('/moderation')),
        SwitchListTile(title: const Text('Maç skorlarını gizle'), subtitle: const Text('Skorlar, sen dokunana kadar kapalı kalır.'), value: s.spoilerMode, onChanged: n.setSpoilerMode),
        const Divider(indent: 16, endIndent: 16),
        SwitchListTile(title: const Text('Veri tasarrufu'), subtitle: const Text('Videolar kendiliğinden oynamaz.'), value: s.dataSaver, onChanged: n.setDataSaver),
        const SectionTitle('Profilin ve kaydettiklerin'),
        SettingRow('Kare kodum', onTap: () => go('/qr')),
        SettingRow('Arkadaşını davet et', onTap: () => go('/referral')),
        SettingRow('Taslaklar', onTap: () => go('/drafts')),
        SettingRow('Koleksiyonlar', onTap: () => go('/collections')),
        SettingRow('Yakın arkadaşlar', onTap: () => go('/close-friends')),
        SettingRow('Öne çıkan hikâyeler', onTap: () => go('/highlights')),
        SettingRow('Hikâye arşivi', onTap: () => go('/story-archive')),
        SettingRow('Ortak gönderiler', onTap: () => go('/collaborations')),
        SettingRow('Paylaşım istatistiklerin', onTap: () => go('/creator-insights')),
        const SizedBox(height: 18),
        SettingRow('Çıkış yap', danger: true, onTap: () => _signOut(context, ref)),
      ]),
    );
  }

  static Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    if (!await askConfirm(context, title: 'Çıkış yapılsın mı?', yes: 'Çıkış yap') || !context.mounted) return;
    try {
      await ref.read(authRepositoryProvider).signOut();
      if (context.mounted) context.go('/auth');
    } catch (_) {
      if (context.mounted) showMessage(context, 'Çıkış yapılamadı. Bağlantını kontrol edip tekrar dene.');
    }
  }
}

class _Version extends ConsumerWidget {
  const _Version();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final latest = ref.watch(latestAppReleaseProvider);
    final release = latest.valueOrNull;
    if (release?.isNewer == true) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SettingRow('Sürüm ve güncelleme', value: AppBuildInfo.version, trailing: SizedBox.shrink()),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: FilledButton(onPressed: () => startAppUpdate(context, ref, release), child: Text('BASEBALL ${release!.version} sürümüne güncelle')),
        ),
      ]);
    }
    return SettingRow(
      'Sürüm ve güncelleme',
      value: AppBuildInfo.version,
      note: latest.isLoading ? 'Bakılıyor…' : latest.hasError ? 'Bakılamadı. Yeniden denemek için dokun.' : 'En yeni sürümdesin. Yeniden bakmak için dokun.',
      onTap: () => ref.invalidate(latestAppReleaseProvider),
    );
  }
}

/// E-posta, şifre, kayıtlı hesaplar ve hesap silme.
class AccountScreen extends ConsumerStatefulWidget {
  const AccountScreen({super.key});
  @override
  ConsumerState<AccountScreen> createState() => _AccountState();
}

class _AccountState extends ConsumerState<AccountScreen> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() job, String failed) async {
    setState(() => _busy = true);
    try {
      await job();
    } catch (_) {
      if (mounted) showMessage(context, failed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _password() => context.push('/forgot-password', extra: ref.read(authRepositoryProvider).currentUser?.email ?? '');

  Future<void> _switch(SavedAccount a) => _run(() async {
        await AccountSwitcher.switchTo(a);
        ref.invalidate(savedAccountsProvider);
        ref.invalidate(userProfileProvider);
        if (mounted) context.go('/home');
      }, 'Hesaba geçilemedi. O hesapla yeniden giriş yapman gerekiyor.');

  Future<void> _freeze() async {
    if (!await askConfirm(context, title: 'Hesabın dondurulsun mu?', text: 'Profilin, gönderilerin, hikâyelerin ve yorumların kimseye görünmez. Hiçbir şey silinmez, yeniden giriş yapınca geri gelir.', yes: 'Dondur')) return;
    await _run(() async {
      final c = Supabase.instance.client;
      await c.from('profiles').update({'frozen_at': DateTime.now().toUtc().toIso8601String()}).eq('id', c.auth.currentUser!.id);
      await ref.read(authRepositoryProvider).signOut(everywhere: true);
      if (mounted) context.go('/auth');
    }, 'Hesap dondurulamadı. Bağlantını kontrol edip tekrar dene.');
  }

  Future<void> _delete() async {
    if (!await askConfirm(context, title: 'Hesabın silinsin mi?', text: 'Profilin, gönderilerin, mesajların ve takipçilerin kalıcı olarak silinir. Bu işlem geri alınamaz.', yes: 'Hesabımı sil', danger: true)) return;
    await _run(() async {
      await Supabase.instance.client.rpc('delete_my_account');
      await ref.read(authRepositoryProvider).signOut();
      if (mounted) context.go('/auth');
    }, 'Hesap silinemedi. Bağlantını kontrol edip tekrar dene.');
  }

  @override
  Widget build(BuildContext context) {
    final uid = ref.watch(authScopeProvider).valueOrNull ?? Supabase.instance.client.auth.currentUser?.id;
    final others = [for (final a in ref.watch(savedAccountsProvider).valueOrNull ?? const <SavedAccount>[]) if (a.userId != uid) a];
    return Scaffold(
      appBar: const PageHeader(title: 'Hesap'),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(children: [
          if (_busy) const LinearProgressIndicator(),
          SettingRow('Profili düzenle', onTap: () => context.push('/profile-edit')),
          SettingRow('E-posta', note: Supabase.instance.client.auth.currentUser?.email ?? 'Kayıtlı e-posta yok', onTap: () => context.push('/settings/email').then((_) => mounted ? setState(() {}) : null)),
          SettingRow('Şifreyi değiştir', note: 'E-postana bir kod göndeririz.', onTap: _password),
          const SectionTitle('Bu telefondaki diğer hesaplar'),
          for (final a in others)
            ListTile(
              leading: Avatar(name: a.label, size: 42),
              title: Text(a.label, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(a.email, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                tooltip: 'Listeden çıkar',
                icon: const Icon(Icons.close_rounded),
                onPressed: () async {
                  await AccountSwitcher.remove(a.userId);
                  ref.invalidate(savedAccountsProvider);
                },
              ),
              onTap: () => _switch(a),
            ),
          SettingRow('Hesap ekle', icon: Icons.add_rounded, onTap: () async {
            await AccountSwitcher.rememberCurrent();
            if (context.mounted) context.push('/auth');
          }),
          const SizedBox(height: 24),
          SettingRow('Hesabımı dondur', note: 'Profilin ve paylaşımların gizlenir. Yeniden girince açılır.', onTap: _freeze),
          SettingRow('Hesabımı sil', danger: true, onTap: _delete),
        ]),
      ),
    );
  }
}
