import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../features/social/data/social_repository.dart';
import '../features/social/data/messages_repository.dart';
import '../features/news/espn_news.dart';
import 'package:url_launcher/url_launcher.dart';

class NewsDetailScreen extends StatelessWidget {
  final EspnNewsItem? item;
  const NewsDetailScreen({super.key, this.item});
  String _date(DateTime? d){if(d==null)return 'ESPN';return '${d.day.toString().padLeft(2,'0')}.${d.month.toString().padLeft(2,'0')}.${d.year} · ESPN';}
  @override
  Widget build(BuildContext context) {
    final n=item;
    if(n==null)return const Scaffold(body:Center(child:Text('Haber bulunamadı.')));
    return Scaffold(
      appBar:AppBar(title:const Text('Haber Detayı'),actions:[IconButton(tooltip:'Kaynakta aç',icon:const Icon(Icons.open_in_new_rounded),onPressed:n.link.isEmpty?null:()=>launchUrl(Uri.parse(n.link),mode:LaunchMode.externalApplication))]),
      body:SelectionArea(child:SingleChildScrollView(padding:const EdgeInsets.only(bottom:40),child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:860),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        if(n.imageUrl.isNotEmpty)AspectRatio(aspectRatio:16/9,child:ClipRRect(borderRadius:const BorderRadius.vertical(bottom:Radius.circular(24)),child:Image.network(n.imageUrl,fit:BoxFit.cover,errorBuilder:(_,__,___)=>const SizedBox.shrink()))),
        Padding(padding:const EdgeInsets.fromLTRB(22,22,22,0),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Wrap(spacing:8,crossAxisAlignment:WrapCrossAlignment.center,children:[Chip(avatar:const Icon(Icons.sports_rounded,size:16),label:Text(n.category)),Text(_date(n.published),style:Theme.of(context).textTheme.bodySmall)]),
          const SizedBox(height:14),Text(n.title,style:Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight:FontWeight.w900,height:1.12)),
          if(n.description.trim().isNotEmpty)...[const SizedBox(height:18),Text(n.description,style:Theme.of(context).textTheme.titleMedium?.copyWith(height:1.65,fontWeight:FontWeight.w500))],
          const SizedBox(height:26),Card(child:Padding(padding:const EdgeInsets.all(16),child:Row(children:[const CircleAvatar(child:Text('E')),const SizedBox(width:12),const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('ESPN',style:TextStyle(fontWeight:FontWeight.w900)),Text('Haberin orijinal kaynağı')])),FilledButton.icon(onPressed:n.link.isEmpty?null:()=>launchUrl(Uri.parse(n.link),mode:LaunchMode.externalApplication),icon:const Icon(Icons.open_in_new_rounded,size:18),label:const Text('Kaynakta oku'))]))),
          const SizedBox(height:12),Text('Not: BASEBALL, ESPN tarafından sağlanan başlık ve özeti Türkçe gösterir. Kaynak tam metni API üzerinden sunmuyorsa haberin tamamı için kaynak bağlantısı açılır.',style:Theme.of(context).textTheme.bodySmall),
        ]))
      ]))))),
    );
  }
}

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  String _filter = 'all';

  String _time(DateTime? date) {
    if (date == null) return '';
    final d = DateTime.now().difference(date);
    if (d.inMinutes < 1) return 'Şimdi';
    if (d.inMinutes < 60) return '${d.inMinutes} dk';
    if (d.inHours < 24) return '${d.inHours} sa';
    if (d.inDays < 7) return '${d.inDays} gün';
    return '${date.day}.${date.month}.${date.year}';
  }

  String _section(DateTime? d) {
    if (d == null) return 'Daha eski';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    final days = today.difference(day).inDays;
    if (days == 0) return 'Bugün';
    if (days == 1) return 'Dün';
    if (days < 7) return 'Bu hafta';
    return 'Daha eski';
  }

  String _category(AppNotification n) {
    final t = n.type.toLowerCase();
    if (t.contains('community_message')) return 'community';
    if (['community', 'invite', 'request'].any(t.contains) && !t.contains('follow')) return 'community';
    if (['match', 'live', 'score', 'prediction', 'fixture', 'race'].any(t.contains)) return 'sports';
    if (['system', 'app_update', 'achievement', 'reward', 'moderation', 'sanction', 'warning'].any(t.contains)) return 'system';
    return 'social';
  }

  String _text(AppNotification n) {
    switch (n.type) {
      case 'follow': return '${n.actorName} seni takip etmeye başladı';
      case 'following_post': return '${n.actorName} yeni bir gönderi paylaştı';
      case 'following_reel': return '${n.actorName} yeni bir Reels paylaştı';
      case 'follow_request': return '${n.actorName} sana takip isteği gönderdi';
      case 'follow_accept':
      case 'follow_accepted': return '${n.actorName} takip isteğini kabul etti';
      case 'comment': return '${n.actorName} gönderine yorum yaptı';
      case 'reply': return '${n.actorName} yorumuna yanıt verdi';
      case 'mention':
      case 'post_mention': return '${n.actorName} senden bir gönderide bahsetti';
      case 'reel_mention': return '${n.actorName} senden bir Reels içeriğinde bahsetti';
      case 'comment_mention': return '${n.actorName} senden bir yorumda bahsetti';
      case 'story_mention': return '${n.actorName} senden bir hikâyede bahsetti';
      case 'repost':
      case 'rt': return '${n.actorName} gönderini yeniden paylaştı';
      case 'like': return '${n.actorName} gönderini beğendi';
      case 'collab_invite': return '${n.actorName} seni ortak gönderiye davet etti';
      case 'community_invite': return '${n.actorName} seni bir topluluğa davet etti';
      case 'app_update': return n.message.trim().isNotEmpty ? n.message : 'Yeni BASEBALL güncellemesi hazır';
      default: return n.message.trim().isNotEmpty ? n.message : '${n.actorName} yeni bir etkileşimde bulundu';
    }
  }

  IconData _icon(String t) {
    switch (t) {
      case 'follow':
      case 'follow_request':
      case 'follow_accept':
      case 'follow_accepted': return Icons.person_add_alt_1_rounded;
      case 'following_post': return Icons.article_outlined;
      case 'following_reel': return Icons.play_circle_outline_rounded;
      case 'comment':
      case 'reply': return Icons.chat_bubble_rounded;
      case 'repost':
      case 'rt': return Icons.repeat_rounded;
      case 'mention':
      case 'post_mention':
      case 'reel_mention':
      case 'comment_mention':
      case 'story_mention': return Icons.alternate_email_rounded;
      case 'collab_invite': return Icons.group_work_rounded;
      case 'community_invite': return Icons.groups_rounded;
      case 'app_update': return Icons.system_update_alt_rounded;
      default: return Icons.favorite_rounded;
    }
  }

  Future<void> _openNotification(AppNotification n) async {
    if (!n.read) {
      await ref.read(socialRepositoryProvider).markNotificationRead(n.id);
      ref.invalidate(notificationsProvider);
    }
    if (!mounted) return;
    if (n.type == 'app_update') {
      context.push('/settings');
    } else if (n.type == 'collab_invite') {
      context.push('/collaborations');
    } else if (n.type == 'community_invite') {
      context.push('/communities');
    } else if (['sanction','warning','moderation','moderation_reply'].contains(n.type)) {
      context.push('/support-center');
    } else if (n.postId.isNotEmpty) {
      context.push('/post/${n.postId}');
    } else if (n.actorId.isNotEmpty) {
      context.push('/user/${n.actorId}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(notificationsProvider);
    const filters = <(String, String, IconData)>[
      ('all', 'Tümü', Icons.notifications_none_rounded),
      ('social', 'Sosyal', Icons.favorite_border_rounded),
      ('community', 'Topluluk', Icons.groups_outlined),
      ('sports', 'Spor', Icons.sports_score_outlined),
      ('system', 'Sistem', Icons.shield_outlined),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bildirim Merkezi', style: TextStyle(fontWeight: FontWeight.w900)),
        actions: [
          Consumer(builder: (context, ref, _) {
            final unreadDm = ref.watch(unreadMessagesProvider).valueOrNull ?? 0;
            return IconButton(
              tooltip: 'Mesajlar',
              onPressed: () => context.push('/messages'),
              icon: unreadDm > 0
                  ? Badge(label: Text(unreadDm > 99 ? '99+' : '$unreadDm'), child: const Icon(Icons.chat_bubble_outline_rounded))
                  : const Icon(Icons.chat_bubble_outline_rounded),
            );
          }),
          IconButton(
            tooltip: 'Tümünü okundu yap',
            onPressed: () async {
              await ref.read(socialRepositoryProvider).markAllRead();
              ref.invalidate(notificationsProvider);
            },
            icon: const Icon(Icons.done_all_rounded),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'clear') {
                await ref.read(socialRepositoryProvider).clearNotifications();
                ref.invalidate(notificationsProvider);
              }
            },
            itemBuilder: (_) => const [PopupMenuItem(value: 'clear', child: Text('Bildirimleri temizle'))],
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 58,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              scrollDirection: Axis.horizontal,
              itemCount: filters.length,
              separatorBuilder: (_, __) => const SizedBox(width: 7),
              itemBuilder: (_, i) {
                final f = filters[i];
                return FilterChip(
                  selected: _filter == f.$1,
                  avatar: Icon(f.$3, size: 17),
                  label: Text(f.$2),
                  onSelected: (_) => setState(() => _filter = f.$1),
                );
              },
            ),
          ),
          Expanded(
            child: async.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Bildirimler yüklenemedi: $e')),
              data: (allItems) {
                final items = _filter == 'all'
                    ? allItems
                    : allItems.where((n) => _category(n) == _filter).toList();
                if (items.isEmpty) {
                  return RefreshIndicator(
                    onRefresh: () async => ref.invalidate(notificationsProvider),
                    child: ListView(children: const [SizedBox(height: 180), Center(child: Text('Bu bölümde yeni bildirimin yok.'))]),
                  );
                }
                final grouped = <String, List<AppNotification>>{};
                for (final n in items) {
                  (grouped[_section(n.createdAt)] ??= <AppNotification>[]).add(n);
                }
                const order = ['Bugün', 'Dün', 'Bu hafta', 'Daha eski'];
                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(notificationsProvider),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(14, 2, 14, 30),
                    children: [
                      for (final section in order)
                        if (grouped[section]?.isNotEmpty == true) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
                            child: Text(section, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900)),
                          ),
                          for (final n in grouped[section]!)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Material(
                                color: n.read
                                    ? Theme.of(context).colorScheme.surfaceContainerLow
                                    : Theme.of(context).colorScheme.primaryContainer.withValues(alpha: .18),
                                borderRadius: BorderRadius.circular(18),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () => _openNotification(n),
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Row(
                                      children: [
                                        Stack(
                                          clipBehavior: Clip.none,
                                          children: [
                                            CircleAvatar(
                                              radius: 25,
                                              backgroundImage: n.actorAvatar.isEmpty ? null : NetworkImage(n.actorAvatar),
                                              child: n.actorAvatar.isEmpty ? Icon(_icon(n.type)) : null,
                                            ),
                                            Positioned(
                                              right: -2,
                                              bottom: -2,
                                              child: CircleAvatar(
                                                radius: 10,
                                                backgroundColor: Theme.of(context).colorScheme.primary,
                                                child: Icon(_icon(n.type), size: 11, color: Theme.of(context).colorScheme.onPrimary),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(_text(n), maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: n.read ? FontWeight.w600 : FontWeight.w800, height: 1.25)),
                                              const SizedBox(height: 4),
                                              Text(_time(n.createdAt), style: Theme.of(context).textTheme.bodySmall),
                                              if (n.type == 'follow_request') ...[
                                                const SizedBox(height: 10),
                                                Row(children:[
                                                  Expanded(child:OutlinedButton(
                                                    style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10), minimumSize: const Size(0, 40)),
                                                    onPressed: () async {
                                                      try {
                                                        await ref.read(socialRepositoryProvider).resolveFollowRequestFrom(n.actorId, false);
                                                        ref.invalidate(notificationsProvider);
                                                        ref.invalidate(profileStatsProvider);
                                                      } catch (e) {
                                                        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('İstek reddedilemedi: $e')));
                                                      }
                                                    },
                                                    child: const Text('Reddet', maxLines: 1),
                                                  )),
                                                  const SizedBox(width:8),
                                                  Expanded(child:FilledButton(
                                                    style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10), minimumSize: const Size(0, 40)),
                                                    onPressed: () async {
                                                      try {
                                                        await ref.read(socialRepositoryProvider).resolveFollowRequestFrom(n.actorId, true);
                                                        ref.invalidate(notificationsProvider);
                                                        ref.invalidate(profileStatsProvider);
                                                      } catch (e) {
                                                        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('İstek kabul edilemedi: $e')));
                                                      }
                                                    },
                                                    child: const Text('Kabul', maxLines: 1),
                                                  )),
                                                ]),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
