import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../features/auth/data/auth_repository.dart';
import '../features/auth/data/account_switcher.dart';
import '../providers/app_settings_provider.dart';
import '../providers/user_provider.dart';
import '../features/moderation/moderation_access.dart';
import '../core/localization/app_localizations.dart';
import '../core/app_update/app_update_service.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});
  @override
  Widget build(BuildContext c, WidgetRef r) {
    r.watch(authScopeProvider);
    final s = r.watch(appSettingsProvider);
    final profile = r.watch(userProfileProvider);
    final l = AppLocalizations.of(c);
    return Scaffold(
      appBar: AppBar(title: Text(l.t('settings'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(l.t('appearance'), style: const TextStyle(fontSize:20,fontWeight:FontWeight.w900)),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.language_rounded),
                  title: Text(l.t('language')),
                  subtitle: Text({'tr':'Türkçe','en':'English','de':'Deutsch','es':'Español'}[s.languageCode] ?? 'Türkçe'),
                  trailing: DropdownButton<String>(
                    value: s.languageCode,
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(value:'tr',child:Text('Türkçe')),
                      DropdownMenuItem(value:'en',child:Text('English')),
                      DropdownMenuItem(value:'de',child:Text('Deutsch')),
                      DropdownMenuItem(value:'es',child:Text('Español')),
                    ],
                    onChanged:(v){if(v!=null) r.read(appSettingsProvider.notifier).setLanguage(v);},
                  ),
                ),
                const Divider(height:1),
                ListTile(
                  leading: const Icon(Icons.palette_outlined),
                  title: Text(l.t('theme_personalization')),
                  subtitle: Text(
                       '${ThemePacks.label(s.themePack)} · ${s.themeMode == ThemeMode.system ? l.t('system') : s.themeMode == ThemeMode.light ? l.t('light') : l.t('dark')}' ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => c.push('/settings/appearance'),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.visibility_off_outlined),
                  title: Text(l.t('spoiler_mode')),
                  subtitle: Text(l.t('hide_scores')),
                  value: s.spoilerMode,
                  onChanged: (v) =>
                      r.read(appSettingsProvider.notifier).setSpoilerMode(v),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.data_saver_on_outlined),
                  title: Text(l.t('data_saver')),
                  subtitle: Text(l.t('data_saver_sub')),
                  value: s.dataSaver,
                  onChanged: (v) =>
                      r.read(appSettingsProvider.notifier).setDataSaver(v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(l.t('privacy'), style: const TextStyle(fontSize:20,fontWeight:FontWeight.w900)),
          Card(
            child: ListTile(
              leading: const Icon(Icons.lock_outline),
              title: Text(l.t('privacy_settings')),
              subtitle: Text(l.t('privacy_sub')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => c.push('/settings/privacy'),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.app_settings_alt_outlined),
              title: Text(l.t('permissions')),
              subtitle: Text(l.t('permissions_sub')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => c.push('/settings/permissions'),
            ),
          ),
          const SizedBox(height: 12),
          Text(l.t('preferences'), style: const TextStyle(fontSize:20,fontWeight:FontWeight.w900)),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.star_rounded),
                  title: const Text('Favori Takımlarım', style: TextStyle(fontWeight: FontWeight.w900)),
                  subtitle: Text(profile.favoriteTeams.isEmpty
                      ? 'Takım ekle; Canlı Merkez ve maç bildirimleri buna göre çalışsın.'
                      : '${profile.favoriteTeams.length} takım seçili • yönetmek için dokun'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () async {
                    await c.push('/favorites');
                    await r.read(userProfileProvider.notifier).load();
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.tune_rounded),
                  title: const Text('Spor ve lig takipleri'),
                  subtitle: const Text('Sana Özel akışını spor ve lig seviyesinde ayarla.'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => c.push('/sports-following'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Text('Bildirimler', style: TextStyle(fontSize:20,fontWeight:FontWeight.w900)),
          Card(
            child: ListTile(
              leading: const Icon(Icons.notifications_active_outlined),
              title: const Text('Bildirim Ayarları', style: TextStyle(fontWeight: FontWeight.w900)),
              subtitle: const Text('Sosyal bildirimleri ve favori takım maç olaylarını tek ekrandan yönet.'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => c.push('/settings/notifications'),
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: Text(l.t('notifications')),
                  subtitle: Text(l.t('notifications_sub')),
                  value: s.notifications,
                  onChanged: (_) => r.read(appSettingsProvider.notifier).toggleNotifications(),
                ),
                if (s.notifications) ...[
                  SwitchListTile(
                    title: Text(l.t('new_follower')),
                    value: s.followNotifications,
                    onChanged: (v) => r.read(appSettingsProvider.notifier).setNotification('follow', v),
                  ),
                  SwitchListTile(
                    secondary: const Icon(Icons.campaign_outlined),
                    title: const Text('Takip ettiklerimin yeni paylaşımları'),
                    subtitle: const Text('Takip ettiğin biri gönderi veya Reels paylaştığında bildir.'),
                    value: s.followedPostNotifications,
                    onChanged: (v) => r.read(appSettingsProvider.notifier).setNotification('following_posts', v),
                  ),
                  SwitchListTile(
                    title: Text(l.t('likes')),
                    value: s.likeNotifications,
                    onChanged: (v) => r.read(appSettingsProvider.notifier).setNotification('like', v),
                  ),
                  SwitchListTile(
                    title: Text(l.t('comments')),
                    value: s.commentNotifications,
                    onChanged: (v) => r.read(appSettingsProvider.notifier).setNotification('comment', v),
                  ),
                  SwitchListTile(
                    title: Text(l.t('messages')),
                    value: s.messageNotifications,
                    onChanged: (v) => r.read(appSettingsProvider.notifier).setNotification('message', v),
                  ),
                  SwitchListTile(
                    secondary: const Icon(Icons.sports_score_rounded),
                    title: const Text('Favori takım & maç bildirimleri'),
                    subtitle: const Text('Hangi maç olaylarında bildirim istediğini seç.'),
                    value: s.matchNotifications,
                    onChanged: (v) => r.read(appSettingsProvider.notifier).setNotification('match', v),
                  ),
                  if (s.matchNotifications)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 8, 8),
                      child: Column(
                        children: [
                          SwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Maç başlıyor'),
                            subtitle: const Text('Yaklaşan favori takım maçı hatırlatması'),
                            value: s.matchStartingNotifications,
                            onChanged: (v) => r.read(appSettingsProvider.notifier).setNotification('match_starting', v),
                          ),
                          SwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Maç başladı'),
                            value: s.matchStartedNotifications,
                            onChanged: (v) => r.read(appSettingsProvider.notifier).setNotification('match_started', v),
                          ),
                          SwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Gol'),
                            subtitle: const Text('Favori takımın gol attığında'),
                            value: s.goalNotifications,
                            onChanged: (v) => r.read(appSettingsProvider.notifier).setNotification('goal', v),
                          ),
                          SwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Rakip golü'),
                            value: s.opponentGoalNotifications,
                            onChanged: (v) => r.read(appSettingsProvider.notifier).setNotification('opponent_goal', v),
                          ),
                          SwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Devre arası'),
                            value: s.halftimeNotifications,
                            onChanged: (v) => r.read(appSettingsProvider.notifier).setNotification('halftime', v),
                          ),
                          SwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Kırmızı kart'),
                            value: s.redCardNotifications,
                            onChanged: (v) => r.read(appSettingsProvider.notifier).setNotification('red_card', v),
                          ),
                          SwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Maç bitti'),
                            value: s.matchEndNotifications,
                            onChanged: (v) => r.read(appSettingsProvider.notifier).setNotification('match_end', v),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text('Sürüm & Güncellemeler', style: TextStyle(fontSize:20,fontWeight:FontWeight.w900)),
          Card(
            child: Consumer(builder:(context,ref,_){
              final release=ref.watch(latestAppReleaseProvider).valueOrNull;
              final newer=release?.isNewer==true;
              return ListTile(
                leading:Icon(newer?Icons.system_update_alt_rounded:Icons.verified_rounded,color:newer?Theme.of(context).colorScheme.primary:null),
                title:Text(newer?'Yeni sürüm hazır: v${release!.version}':'BASEBALL ${AppBuildInfo.label}'),
                subtitle:Text(newer?release!.message:'Build ${AppBuildInfo.build} • Güncellemeler yayınlandığında burada ve uygulama üstünde görünür.'),
                trailing:newer?const Icon(Icons.system_update_alt_rounded):const Icon(Icons.check_circle_outline_rounded),
                onTap:newer?()=>startAppUpdate(context,ref,release!):()=>ref.invalidate(latestAppReleaseProvider),
              );
            }),
          ),
          const SizedBox(height: 12),
          Text(l.t('support'), style: const TextStyle(fontSize:20,fontWeight:FontWeight.w900)),
          Card(child: Column(children: [
            ListTile(leading: const Icon(Icons.support_agent), title: Text(l.t('support_center')), subtitle: Text(l.t('support_sub')), trailing: const Icon(Icons.chevron_right), onTap: ()=>c.push('/support-center')),
            Consumer(builder:(context,ref,_){
              final access=ref.watch(moderationAccessProvider);
              return access.valueOrNull==true
                ? ListTile(leading: const Icon(Icons.admin_panel_settings_outlined), title: Text(l.t('moderation_panel')), subtitle: Text(l.t('moderation_sub')), trailing: const Icon(Icons.chevron_right), onTap: ()=>c.push('/moderation'))
                : const SizedBox.shrink();
            }),
          ])),
          const SizedBox(height: 12),
          Text(l.t('account'), style: const TextStyle(fontSize:20,fontWeight:FontWeight.w900)),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.email_outlined),
                  title: Text(l.t('email')),
                  subtitle: Text(
                    Supabase.instance.client.auth.currentUser?.email ?? '-',
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.lock_reset),
                  title: Text(l.t('change_password')),
                  onTap: () async {
                    final e = r.read(authRepositoryProvider).currentUser?.email;
                    if (e != null) {
                      await r.read(authRepositoryProvider).resetPassword(e);
                      if (c.mounted) {
                        ScaffoldMessenger.of(c).showSnackBar(
                          SnackBar(content:Text(l.t('password_mail_sent'))),
                        );
                      }
                    }
                  },
                ),
                Consumer(builder:(context,ref,_){
                  final accounts=ref.watch(savedAccountsProvider).valueOrNull??const <SavedAccount>[];
                  final current=ref.watch(authScopeProvider).valueOrNull ?? Supabase.instance.client.auth.currentUser?.id;
                  return ListTile(
                    leading:const Icon(Icons.switch_account_outlined),
                    title:Text(l.t('quick_switch')),
                    subtitle:Text(accounts.length<=1?l.t('quick_switch_one'):'${accounts.length} ${l.t('saved_accounts')}'),
                    trailing:const Icon(Icons.chevron_right),
                    onTap:() async {
                      await AccountSwitcher.rememberCurrent();
                      if(!context.mounted)return;
                      await showModalBottomSheet(context:context,showDragHandle:true,builder:(sheet)=>Consumer(builder:(context,rr,_){
                        final list=rr.watch(savedAccountsProvider).valueOrNull??accounts;
                        return SafeArea(child:Column(mainAxisSize:MainAxisSize.min,children:[
                          ListTile(title:Text(l.t('accounts'),style:const TextStyle(fontWeight:FontWeight.w900))),
                          ...list.map((a)=>ListTile(
                            leading:CircleAvatar(child:Text(a.label.isEmpty?'?':a.label[0].toUpperCase())),title:Text(a.label),subtitle:Text(a.email),
                            trailing:a.userId==current?const Icon(Icons.check_circle):IconButton(icon:const Icon(Icons.close),onPressed:()async{await AccountSwitcher.remove(a.userId);if(context.mounted)ref.invalidate(savedAccountsProvider);}),
                            onTap:a.userId==current?null:()async{
                              Navigator.pop(sheet);
                              await AccountSwitcher.switchTo(a);
                              ref.invalidate(savedAccountsProvider);
                              ref.invalidate(userProfileProvider);
                              if(context.mounted)context.go('/home');
                            },
                          )),
                          ListTile(leading:const Icon(Icons.add_circle_outline),title:Text(l.t('add_account')),subtitle:Text(l.t('add_account_sub')),onTap:(){Navigator.pop(sheet);context.go('/auth');}),
                          const SizedBox(height:10)
                        ]));
                      }));
                    },
                  );
                }),
                ListTile(
                  leading: const Icon(Icons.logout),
                  title: Text(l.t('logout')),
                  onTap: () async {
                    await r.read(authRepositoryProvider).signOut();
                    if (c.mounted) c.go('/auth');
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.delete_forever, color: Colors.red),
                  title: Text(l.t('delete_account'), style: const TextStyle(color:Colors.red)),
                  subtitle: Text(l.t('irreversible')),
                  onTap: () async {
                    final ok =
                        await showDialog<bool>(
                          context: c,
                          builder: (_) => AlertDialog(
                            title: Text(l.t('delete_account_title')),
                            content: Text(l.t('delete_account_body')),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(c, false),
                                child: Text(l.t('cancel')),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(c, true),
                                child: Text(l.t('delete_account_action')),
                              ),
                            ],
                          ),
                        ) ??
                        false;
                    if (ok) {
                      try {
                        await Supabase.instance.client.rpc('delete_my_account');
                        await r.read(authRepositoryProvider).signOut();
                        if (c.mounted) c.go('/auth');
                      } catch (e) {
                        if (c.mounted) {
                          ScaffoldMessenger.of(c).showSnackBar(
                            SnackBar(content: Text('${l.t('delete_failed')}: $e')),
                          );
                        }
                      }
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
