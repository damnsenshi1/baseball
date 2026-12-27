import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../feed/data/posts_repository.dart';
import '../feed/models/feed_item.dart';
import '../feed/widgets/feed_item_card.dart';
import '../social/data/social_repository.dart';
import '../../providers/user_provider.dart';
import 'data/game_repository.dart';
import 'data/store_catalog.dart';
import '../stories/stories_providers.dart';
import '../stories/story_widgets.dart';
import '../v23/v23_social_repository.dart';
import '../../core/qa/qa_diagnostics.dart';


final foundingFanProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  try {
    final value = await Supabase.instance.client.rpc('my_founding_fan');
    if (value is Map) return Map<String, dynamic>.from(value);
  } catch (_) {}
  return const {'founder': false};
});

class ProfileDashboard extends ConsumerStatefulWidget {
  const ProfileDashboard({super.key});

  @override
  ConsumerState<ProfileDashboard> createState() => _ProfileDashboardState();
}

class _ProfileDashboardState extends ConsumerState<ProfileDashboard> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    QaDiagnostics.markArea('Profil');
    final u = ref.watch(userProfileProvider);
    final stats = ref.watch(profileStatsProvider);
    final frame = GameRepository.normalizeFrame(u.avatarFrame);
    final badge = storeItemById(u.teamBadge);
    final founder = ref.watch(foundingFanProvider).valueOrNull ?? const <String,dynamic>{'founder': false};

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980),
        child: RefreshIndicator(
        onRefresh: () async {
          await ref.read(userProfileProvider.notifier).load();
          ref.invalidate(profileStatsProvider);
          ref.invalidate(myPostsProvider);
          ref.invalidate(myLikedPostsProvider);
          ref.invalidate(myBookmarkedPostsProvider);
          ref.invalidate(myRepostsProvider);
          ref.invalidate(pendingFollowRequestsProvider);
          ref.invalidate(highlightsProvider);
          ref.invalidate(gameStatsProvider);
          ref.invalidate(foundingFanProvider);
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _profileCover(context, ref, u, frame),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 48, 16, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    u.displayName.isEmpty ? 'BASEBALL kullanıcısı' : u.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                                  ),
                                  if (u.username.isNotEmpty)
                                    Row(children:[
                                      Flexible(child:Text('@${u.username}', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),overflow:TextOverflow.ellipsis)),
                                      if(badge!=null)...[
                                        const SizedBox(width:8),
                                        Container(
                                          padding:const EdgeInsets.symmetric(horizontal:8,vertical:3),
                                          decoration:BoxDecoration(gradient:LinearGradient(colors:badge.colors),borderRadius:BorderRadius.circular(999)),
                                          child:Text(badge.label,style:const TextStyle(color:Colors.white,fontSize:11,fontWeight:FontWeight.w900)),
                                        ),
                                      ],
                                    ]),
                                ],
                              ),
                            ),
                            IconButton.filledTonal(
                              tooltip: 'BASEBALL QR',
                              onPressed: () => context.push('/qr'),
                              icon: const Icon(Icons.qr_code_2_rounded),
                            ),
                            const SizedBox(width: 7),
                            IconButton.filledTonal(
                              tooltip: 'Profili düzenle',
                              onPressed: () => context.push('/profile-edit'),
                              icon: const Icon(Icons.edit_outlined),
                            ),
                          ],
                        ),
                        if (u.bio.isNotEmpty) ...[
                          const SizedBox(height: 9),
                          Text(u.bio, maxLines: 3, overflow: TextOverflow.ellipsis),
                        ],
                        if (u.interests.isNotEmpty) ...[
                          const SizedBox(height: 9),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: u.interests.take(4).map((e) => Chip(
                              visualDensity: VisualDensity.compact,
                              label: Text(e),
                            )).toList(),
                          ),
                        ],
                        const SizedBox(height: 14),
                        _fanIdentityStrip(context, u, founder),
                        const SizedBox(height: 10),
                        Card(
                          margin: EdgeInsets.zero,
                          child: ListTile(
                            leading: Icon(Icons.star_rounded, color: Theme.of(context).colorScheme.primary),
                            title: const Text('Favori Takımlarım', style: TextStyle(fontWeight: FontWeight.w900)),
                            subtitle: Text(
                              u.favoriteTeams.isEmpty
                                  ? 'Takım ekle; Canlı Merkez ve maç bildirimlerini kişiselleştir.'
                                  : '${u.favoriteTeams.length} takım seçili • yönetmek için dokun',
                            ),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () => context.push('/favorites'),
                          ),
                        ),
                        const SizedBox(height: 12),
                        stats.when(
                          data: (s) => Row(
                            children: [
                              Expanded(child: _stat('${s.posts}', 'Gönderi')),
                              Expanded(
                                child: InkWell(
                                  onTap: () => context.push('/connections/${u.id}/followers'),
                                  child: _stat('${s.followers}', 'Takipçi'),
                                ),
                              ),
                              Expanded(
                                child: InkWell(
                                  onTap: () => context.push('/connections/${u.id}/following'),
                                  child: _stat('${s.following}', 'Takip'),
                                ),
                              ),
                            ],
                          ),
                          loading: () => const LinearProgressIndicator(),
                          error: (_, __) => const Text('Profil sayaçları yüklenemedi.', style: TextStyle(color: Colors.grey)),
                        ),
                        const SizedBox(height: 12),
                        Consumer(
                          builder: (context, ref, _) {
                            final pending = ref.watch(pendingFollowRequestsProvider);
                            final count = pending.valueOrNull?.length ?? 0;
                            if (count == 0) return const SizedBox.shrink();
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  onPressed: () => _showFollowRequests(context, ref),
                                  icon: Badge(label: Text('$count'), child: const Icon(Icons.person_add_alt_1_rounded)),
                                  label: Text('$count takip isteği'),
                                ),
                              ),
                            );
                          },
                        ),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () => _showProfileTools(context),
                            icon: const Icon(Icons.dashboard_customize_outlined),
                            label: const Text('Profil araçları'),
                          ),
                        ),
                        const SizedBox(height: 12),
                        _highlights(context, ref),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 48,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      children: [
                        _profileTab('Gönderiler', 0),
                        _profileTab('Beğeniler', 1),
                        _profileTab('Kaydedilenler', 2),
                        _profileTab('RT', 3),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SliverFillRemaining(
              hasScrollBody: true,
              child: switch (_tab) {
                1 => _PostList(provider: myLikedPostsProvider, empty: 'Henüz beğendiğin gönderi yok.'),
                2 => _PostList(provider: myBookmarkedPostsProvider, empty: 'Kaydettiğin gönderiler burada görünecek.'),
                3 => _PostList(provider: myRepostsProvider, empty: 'Yeniden paylaştığın gönderiler burada görünecek.'),
                _ => _PostList(provider: myPostsProvider, empty: 'Henüz gönderin yok. İlk gönderini Oluştur sekmesinden paylaş.'),
              },
            ),
          ],
        ),
      ),
    ));
  }

  Widget _fanIdentityStrip(BuildContext context, dynamic u, Map<String, dynamic> founder) {
    final scheme = Theme.of(context).colorScheme;
    final accuracy = u.totalPredictions == 0 ? '—' : '%${u.accuracy.toStringAsFixed(0)}';
    final sports = (u.interests as List<String>).take(2).join(' • ');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            scheme.primary.withValues(alpha: .14),
            scheme.tertiary.withValues(alpha: .09),
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.primary.withValues(alpha: .20)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.badge_rounded, color: scheme.primary, size: 19),
            const SizedBox(width: 7),
            const Text('Fan Identity', style: TextStyle(fontWeight: FontWeight.w900)),
            const Spacer(),
            Text(u.level.toString(), style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w900)),
          ]),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _identityPill(context, Icons.bolt_rounded, '${u.points} BP'),
              _identityPill(context, Icons.gps_fixed_rounded, '$accuracy tahmin'),
              if (sports.isNotEmpty) _identityPill(context, Icons.sports_soccer_rounded, sports),
              if (founder['founder'] == true)
                _identityPill(
                  context,
                  Icons.workspace_premium_rounded,
                  'Founding Fan #${(founder['number'] ?? '').toString().padLeft(4, '0')}',
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _identityPill(BuildContext context, IconData icon, String label) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: .72),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: .55)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 15, color: scheme.primary),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
      ]),
    );
  }

  Widget _profileTab(String label, int index) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: _tab == index,
          onSelected: (_) => setState(() => _tab = index),
        ),
      );

  Widget _profileCover(BuildContext context, WidgetRef ref, dynamic u, String frame) {
    final activeStories=ref.watch(storiesProvider).valueOrNull?.where((story)=>story.userId==u.id).toList()??const <Story>[];
    final hasStory=activeStories.isNotEmpty;
    return SizedBox(
      height: 145,
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          if (u.coverUrl.isNotEmpty)
            Image.network(u.coverUrl, fit: BoxFit.cover, alignment: Alignment.center, filterQuality: FilterQuality.high, errorBuilder: (_, __, ___) => _coverFallback(u.profileTheme))
          else
            _coverFallback(u.profileTheme),
          Positioned(
            left: 16,
            bottom: -34,
            child: GestureDetector(
              onTap: () => _avatarAction(context, ref, u),
              child: Container(
                padding: EdgeInsets.all(hasStory ? 4 : (frame == 'classic' ? 3 : 5)),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: hasStory ? [Theme.of(context).colorScheme.primary, Theme.of(context).colorScheme.tertiary] : _frameColors(frame)),
                  boxShadow: const [BoxShadow(blurRadius: 14, color: Colors.black38)],
                ),
                child: Container(
                  padding: EdgeInsets.all(hasStory ? 2 : 0),
                  decoration: BoxDecoration(shape:BoxShape.circle,gradient:hasStory?LinearGradient(colors:_frameColors(frame)):null),
                  child: CircleAvatar(
                  radius: 39,
                  backgroundColor: Theme.of(context).colorScheme.surface,
                  backgroundImage: u.avatarUrl.isNotEmpty ? NetworkImage(u.avatarUrl) : null,
                  child: u.avatarUrl.isEmpty
                      ? Text(u.displayName.isEmpty ? '?' : u.displayName[0].toUpperCase(), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900))
                      : null,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _avatarAction(BuildContext context, WidgetRef ref, dynamic u) async {
    final stories = ref.read(storiesProvider).valueOrNull?.where((story) => story.userId == u.id).toList() ?? const <Story>[];
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (stories.isNotEmpty)
              ListTile(leading: const Icon(Icons.auto_stories_rounded), title: const Text('Hikâyeyi görüntüle'), onTap: () => Navigator.pop(sheet, 'story')),
            if (u.avatarUrl.isNotEmpty)
              ListTile(leading: const Icon(Icons.zoom_out_map_rounded), title: const Text('Profil fotoğrafını büyüt'), onTap: () => Navigator.pop(sheet, 'photo')),
            ListTile(leading: const Icon(Icons.edit_rounded), title: const Text('Profili düzenle'), onTap: () => Navigator.pop(sheet, 'edit')),
          ],
        ),
      ),
    );
    if (!context.mounted || action == null) return;
    if (action == 'story') {
      Navigator.push(context, MaterialPageRoute(builder: (_) => StoryViewerScreen(stories: stories)));
    } else if (action == 'photo') {
      showDialog<void>(
        context: context,
        builder: (_) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(24),
          child: GestureDetector(
            onTap: () => Navigator.pop(context),
            child: InteractiveViewer(
              child: ClipRRect(borderRadius: BorderRadius.circular(28), child: Image.network(u.avatarUrl, fit: BoxFit.contain)),
            ),
          ),
        ),
      );
    } else if (action == 'edit') {
      context.push('/profile-edit');
    }
  }

  Widget _highlights(BuildContext context, WidgetRef ref) {
    final highlights = ref.watch(highlightsProvider).valueOrNull ?? const <Map<String, dynamic>>[];
    if (highlights.isEmpty) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => context.push('/highlights'),
          icon: const Icon(Icons.add_circle_outline_rounded),
          label: const Text('Öne çıkan ekle'),
        ),
      );
    }
    return SizedBox(
      height: 86,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: highlights.length + 1,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          if (i == highlights.length) {
            return InkWell(
              onTap: () => context.push('/highlights'),
              borderRadius: BorderRadius.circular(18),
              child: const SizedBox(
                width: 64,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [Icon(Icons.add_circle_outline_rounded), SizedBox(height:4), Text('Yeni', style:TextStyle(fontSize:10.5,fontWeight:FontWeight.w800))],
                ),
              ),
            );
          }
          final item = highlights[i];
          return InkWell(
            onTap: () => _viewHighlight(context, ref, item),
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(
              width: 68,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _highlightAvatar(context, item),
                  const SizedBox(height:3),
                  Text(item['title'].toString(),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:10.5,fontWeight:FontWeight.w800)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _highlightAvatar(BuildContext context, Map<String, dynamic> item) {
    final url = (item['cover_url'] ?? item['preview_url'] ?? '').toString();
    final type = (item['preview_media_type'] ?? 'image').toString();
    return Container(
      width: 52,
      height: 52,
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(colors: [
          Theme.of(context).colorScheme.primary,
          Theme.of(context).colorScheme.tertiary,
        ]),
      ),
      child: ClipOval(
        child: url.isEmpty
            ? ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerHigh,
                child: const Icon(Icons.auto_awesome_rounded, size: 20),
              )
            : type == 'video'
                ? ColoredBox(
                    color: Theme.of(context).colorScheme.surfaceContainerHigh,
                    child: const Center(child: Icon(Icons.play_arrow_rounded, size: 24)),
                  )
                : Image.network(
                    url,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => ColoredBox(
                      color: Theme.of(context).colorScheme.surfaceContainerHigh,
                      child: const Icon(Icons.auto_awesome_rounded, size: 20),
                    ),
                  ),
      ),
    );
  }

  Future<void> _viewHighlight(BuildContext context, WidgetRef ref, Map<String, dynamic> item) async {
    final id = (item['id'] ?? '').toString();
    if (id.isEmpty) return;
    final rows = await ref.read(v23SocialRepositoryProvider).highlightStoryRows(id);
    if (!context.mounted) return;
    if (rows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bu Öne Çıkan içinde görüntülenecek hikâye yok.')),
      );
      return;
    }
    final u = ref.read(userProfileProvider);
    final stories = rows.map((row) {
      final created = DateTime.tryParse((row['created_at'] ?? '').toString()) ?? DateTime.now();
      return Story(
        id: (row['id'] ?? '').toString(),
        userId: (row['user_id'] ?? u.id).toString(),
        authorName: u.displayName.isEmpty ? (u.username.isEmpty ? 'BASEBALL kullanıcısı' : u.username) : u.displayName,
        createdAt: created,
        imageUrl: (row['media_url'] ?? '').toString(),
        text: (row['caption'] ?? '').toString(),
        closeFriendsOnly: (row['visibility'] ?? '') == 'close_friends',
        matchTag: (row['match_external_id'] ?? '').toString(),
        locationLabel: (row['location_label'] ?? '').toString(),
        musicLabel: (row['music_label'] ?? '').toString(),
        mediaType: (row['media_type'] ?? 'image').toString(),
        audioUrl: (row['audio_url'] ?? '').toString(),
        audioTitle: (row['audio_title'] ?? '').toString(),
        authorAvatarUrl: u.avatarUrl,
        avatarFrame: u.avatarFrame,
      );
    }).toList();
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => StoryViewerScreen(stories: stories)),
    );
  }

  static List<Color> _frameColors(String frame) => switch (frame) {
    'streak_frame' => [Colors.cyanAccent, Colors.purpleAccent],
    'champ_frame' => [Colors.amber, Colors.orange],
    'fire_frame' => [Colors.deepOrange, Colors.yellow],
    'fb_frame' => [const Color(0xff071a52), const Color(0xffffd500)],
    'gs_frame' => [const Color(0xffa90432), const Color(0xffffb511)],
    'bjk_frame' => [Colors.black, Colors.white70],
    'basket_frame' => [const Color(0xff1c1917), const Color(0xfff97316)],
    _ => [Colors.white70, Colors.white24],
  };

  static Widget _coverFallback(String rawTheme) {
    final theme = GameRepository.normalizeTheme(rawTheme);
    final colors = switch (theme) {
      'stadium_lights' => const [Color(0xff052e2b), Color(0xff10b981)],
      'fb_theme' => const [Color(0xff071a52), Color(0xffffd500)],
      'gs_theme' => const [Color(0xffa90432), Color(0xffffb511)],
      'bjk_theme' => const [Colors.black, Color(0xff777777)],
      'pulse_bg' => const [Color(0xff172554), Color(0xff8b5cf6)],
      _ => const [Color(0xFF13294B), Color(0xFF315FAF), Color(0xFF167D78)],
    };
    return Container(
      decoration: BoxDecoration(gradient: LinearGradient(colors: colors)),
      alignment: Alignment.center,
      child: const Text('BASEBALL ID', style: TextStyle(color:Colors.white,fontSize:18,fontWeight:FontWeight.w900,letterSpacing:1.7)),
    );
  }

  static Widget _stat(String n, String label) => Column(
    children: [
      Text(n, style: const TextStyle(fontSize:17,fontWeight:FontWeight.w900)),
      Text(label, style: const TextStyle(color:Colors.grey,fontSize:11)),
    ],
  );

  void _showProfileTools(BuildContext context) {
    final tools = <({String route, String label, IconData icon})>[
      (route:'/fan-identity',label:'Fan Identity',icon:Icons.badge_outlined),
      (route:'/qr',label:'BASEBALL QR',icon:Icons.qr_code_2_rounded),
      (route:'/referral',label:'Arkadaşını Davet Et',icon:Icons.group_add_outlined),
      (route:'/achievements',label:'Başarımlar',icon:Icons.emoji_events_outlined),
      (route:'/store',label:'Mağaza',icon:Icons.shopping_bag_outlined),
      (route:'/profile-customize',label:'Stüdyo',icon:Icons.palette_outlined),
      (route:'/highlights',label:'Öne Çıkanlar',icon:Icons.auto_awesome_rounded),
      (route:'/story-archive',label:'Story Arşivi',icon:Icons.archive_outlined),
      (route:'/collections',label:'Koleksiyonlar',icon:Icons.bookmarks_rounded),
      (route:'/close-friends',label:'Yakın Arkadaşlar',icon:Icons.star_rounded),
      (route:'/collaborations',label:'Ortak Gönderiler',icon:Icons.group_work_outlined),
      (route:'/drafts',label:'Taslaklar',icon:Icons.drafts_outlined),
      (route:'/sports-calendar',label:'Spor Takvimi',icon:Icons.event_available_rounded),
    ];
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheet) {
        final size = MediaQuery.sizeOf(sheet);
        final maxHeight = (size.height * .82).clamp(320.0, 720.0);
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: LayoutBuilder(
            builder: (context, box) {
              final columns = box.maxWidth >= 720 ? 3 : 2;
              return CustomScrollView(
                shrinkWrap: true,
                slivers: [
                  const SliverPadding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
                    sliver: SliverToBoxAdapter(
                      child: Text('Profil araçları', style: TextStyle(fontSize:20,fontWeight:FontWeight.w900)),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    sliver: SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisExtent: 84,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                      ),
                      delegate: SliverChildBuilderDelegate((_, i) {
                        final t = tools[i];
                        return Material(
                          color: Theme.of(sheet).colorScheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(16),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () {
                              Navigator.pop(sheet);
                              context.push(t.route);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal:12),
                              child: Row(children:[Icon(t.icon,size:20),const SizedBox(width:8),Expanded(child:Text(t.label,maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w800)))]),
                            ),
                          ),
                        );
                      }, childCount: tools.length),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _PostList extends ConsumerWidget {
  final FutureProvider<List<FeedItem>> provider;
  final String empty;
  const _PostList({required this.provider, required this.empty});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(provider);
    return value.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, __) => const Center(child: Text('Gönderiler yüklenemedi.')),
      data: (items) {
        final ordered=[...items]..sort((a,b){if(a.isPinned==b.isPinned)return 0;return a.isPinned?-1:1;});
        return ordered.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  empty,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.grey),
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.only(top: 6, bottom: 100),
              itemCount: ordered.length,
              itemBuilder: (_, i) => RepaintBoundary(child: FeedItemCard(item: ordered[i])),
            );
      },
    );
  }
}


final pendingFollowRequestsProvider = FutureProvider<List<Map<String,dynamic>>>((ref) => ref.read(socialRepositoryProvider).pendingFollowRequests());

Future<void> _showFollowRequests(BuildContext context, WidgetRef ref) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => Consumer(builder: (context, sheetRef, _) {
      final requests = sheetRef.watch(pendingFollowRequestsProvider);
      return SafeArea(child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .62,
        child: requests.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('İstekler yüklenemedi: $e')),
          data: (items) => items.isEmpty ? const Center(child: Text('Bekleyen takip isteği yok.')) : ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: items.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final r=items[i]; final avatar=(r['avatar_url']??'').toString(); final name=(r['display_name']??r['username']??'Kullanıcı').toString();
              return ListTile(
                leading: CircleAvatar(backgroundImage: avatar.isEmpty?null:NetworkImage(avatar),child:avatar.isEmpty?Text(name.isEmpty?'?':name[0].toUpperCase()):null),
                title: Text(name,style:const TextStyle(fontWeight:FontWeight.w800)),
                subtitle: Text('@${r['username']??''}'),
                trailing: Wrap(spacing:6,children:[
                  IconButton.filledTonal(tooltip:'Reddet',onPressed:() async {await sheetRef.read(socialRepositoryProvider).resolveFollowRequestFrom(r['requester_id'].toString(),false);sheetRef.invalidate(pendingFollowRequestsProvider);sheetRef.invalidate(profileStatsProvider);},icon:const Icon(Icons.close_rounded)),
                  FilledButton(onPressed:() async {await sheetRef.read(socialRepositoryProvider).resolveFollowRequestFrom(r['requester_id'].toString(),true);sheetRef.invalidate(pendingFollowRequestsProvider);sheetRef.invalidate(profileStatsProvider);},child:const Text('Kabul')),
                ]),
              );
            },
          ),
        ),
      ));
    }),
  );
}
