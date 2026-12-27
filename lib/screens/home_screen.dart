import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import '../core/adaptive/adaptive_scaffold.dart';
import '../core/localization/app_localizations.dart';
import '../features/gamification/gamification_providers.dart';
import '../features/stories/story_widgets.dart';
import '../features/feed/providers/feed_providers.dart';
import '../features/feed/data/posts_repository.dart';
import '../features/shared/models/sport_category.dart';
import '../features/feed/widgets/feed_item_card.dart';
import '../features/feed/widgets/sport_filter_bar.dart';
import '../features/profile/profile_dashboard.dart';
import '../features/social/data/social_repository.dart';
import '../features/social/data/messages_repository.dart';
import '../features/live_scores/live_scores_screen.dart';
import '../services/free_sports_api.dart' show EspnEvent;
import '../features/reels/reels_screen.dart';
import '../features/news/news_share_bus.dart';
import '../features/news/rss_news.dart';
import '../providers/user_provider.dart';
import '../providers/app_settings_provider.dart';
import '../core/location/location_picker.dart';
import '../core/music/music_picker.dart';
import '../core/music/music_service.dart';
import '../core/social/mention_text_field.dart';
import '../core/social/sport_suggestion.dart';
import '../core/social/people_picker.dart';
import '../core/qa/qa_diagnostics.dart';
import '../features/v23/v23_social_repository.dart';
import '../core/branding/baseball_wordmark.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int index = 0;
  final TextEditingController _postController = TextEditingController();
  SportCategory _postSport = SportCategory.all;
  bool _posting = false;
  XFile? _postImage;
  String _postLocation='';
  String _postVisibility='public';
  bool _postAllowComments=true;
  MusicTrack? _postMusic;
  DateTime? _postScheduledFor;
  final List<Map<String,dynamic>> _postCollaborators=[];
  final FocusNode _postFocus=FocusNode();
  NewsShareDraft? _newsDraft;
  bool _pollEnabled=false;
  String _postTopic='Tartışma';
  final _pollQuestion=TextEditingController();
  final _pollA=TextEditingController();
  final _pollB=TextEditingController();
  final _pollC=TextEditingController();
  Timer? _homeLiveTimer;
  int _homeLiveTick = 0;

  @override
  void initState() {
    super.initState();
    newsShareDraft.addListener(_consumeNewsDraft);
    _homeLiveTimer=Timer.periodic(const Duration(seconds:20),(_){
      if(!mounted || index!=0) return;
      _homeLiveTick++;
      final saver=ref.read(appSettingsProvider).dataSaver;
      if(saver && _homeLiveTick%3!=0) return;
      ref.invalidate(footballDayProvider(0));
    });
  }

  void _consumeNewsDraft() {
    final draft = newsShareDraft.value;
    if (draft == null || !mounted) {
      return;
    }
    newsShareDraft.value = null;
    setState(() { _newsDraft=draft; _postController.clear(); _postTopic = 'Gündem'; index = 2; });
  }


  @override
  void dispose() {
    _homeLiveTimer?.cancel();
    newsShareDraft.removeListener(_consumeNewsDraft);
    _postController.dispose();
    _postFocus.dispose();
    _pollQuestion.dispose();_pollA.dispose();_pollB.dispose();_pollC.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const qaAreas = ['Akış', 'Canlı', 'Oluştur', 'Reels', 'Profil'];
    QaDiagnostics.markArea(qaAreas[index.clamp(0, qaAreas.length - 1)]);
    final l=AppLocalizations.of(context);
    final currentPage = switch (index) {
      0 => _feed(),
      1 => _live(),
      2 => _create(),
      3 => const ReelsScreen(),
      _ => _profile(),
    };

    return PopScope(
      canPop: index != 2,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleBack();
        }
      },
      child:AdaptiveScaffold(
      selectedIndex: index,
      onDestinationSelected: (v) async {
        if(index==2 && v!=2 && _postDirty){final leave=await _confirmPostLeave();if(!leave)return;}
        if(mounted) {
          setState(() => index = v);
        }
      },
      body: RepaintBoundary(child: currentPage),
      destinations: [
        AdaptiveDestination(icon:Icons.home_outlined,selectedIcon:Icons.home,label:l.t('home')),
        AdaptiveDestination(icon:Icons.sensors,selectedIcon:Icons.sensors,label:l.t('live')),
        AdaptiveDestination(icon:Icons.add_circle_outline,selectedIcon:Icons.add_circle,label:l.t('create')),
        const AdaptiveDestination(icon:Icons.movie_outlined,selectedIcon:Icons.movie_rounded,label:'Reels'),
        AdaptiveDestination(icon:Icons.person_outline,selectedIcon:Icons.person,label:l.t('profile')),
      ],
    ));
  }

  bool get _postDirty=>_postController.text.trim().isNotEmpty||_postImage!=null||_newsDraft!=null||_pollEnabled||_postLocation.isNotEmpty||_postMusic!=null||_postCollaborators.isNotEmpty||_postScheduledFor!=null;

  Future<bool> _handleBack() async {
    if(index!=2) {
      return true;
    }
    if(!_postDirty){if(mounted)setState(()=>index=0);return false;}
    await _confirmPostLeave();return false;
  }

  Future<bool> _confirmPostLeave() async {
    final action=await showModalBottomSheet<String>(context:context,showDragHandle:true,builder:(sheet)=>SafeArea(child:Padding(padding:const EdgeInsets.fromLTRB(16,4,16,18),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[const Text('Gönderiden çık?',style:TextStyle(fontSize:21,fontWeight:FontWeight.w900)),const SizedBox(height:6),const Text('Değişikliklerini kaybetmeden taslağa alabilirsin.'),const SizedBox(height:16),FilledButton.icon(onPressed:()=>Navigator.pop(sheet,'draft'),icon:const Icon(Icons.save_outlined),label:const Text('Taslağa kaydet')),const SizedBox(height:8),OutlinedButton.icon(onPressed:()=>Navigator.pop(sheet,'discard'),icon:const Icon(Icons.delete_outline),label:const Text('Sil ve çık')),TextButton(onPressed:()=>Navigator.pop(sheet,'continue'),child:const Text('Düzenlemeye devam et'))]))));
    if(action==null||action=='continue') {
      return false;
    }
    if(action=='draft'){await _savePostDraft();}
    _clearPostComposer();if(mounted)setState(()=>index=0);return true;
  }

  void _clearPostComposer(){_postController.clear();_newsDraft=null;_postImage=null;_postLocation='';_postVisibility='public';_postAllowComments=true;_postMusic=null;_postScheduledFor=null;_postCollaborators.clear();_postSport=SportCategory.all;_postTopic='Tartışma';_pollEnabled=false;_pollQuestion.clear();_pollA.clear();_pollB.clear();_pollC.clear();if(mounted)setState((){});}

  Widget _feed() {
    final feedTab = ref.watch(selectedFeedTabProvider);
    final feedItems = ref.watch(filteredFeedProvider);

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () async => ref.refresh(feedItemsProvider.future),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: _topBar()),
            const SliverToBoxAdapter(child: StoryBar()),
            SliverToBoxAdapter(child: _livePulseStrip()),
            SliverToBoxAdapter(child: _discover()),
            SliverToBoxAdapter(child: _homeNewsStrip()),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: SegmentedButton<FeedTab>(
                  segments: FeedTab.values
                      .map(
                        (tab) =>
                            ButtonSegment(value: tab, label: Text(tab.label)),
                      )
                      .toList(),
                  selected: {feedTab},
                  onSelectionChanged: (selection) =>
                      ref.read(selectedFeedTabProvider.notifier).state =
                          selection.first,
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SportFilterBar()),
            const SliverToBoxAdapter(
              child: _Section(
                title: 'Topluluk Akışı',
                subtitle: 'Gerçek BASEBALL gönderileri',
              ),
            ),
            ...feedItems.when(
              loading: () => const [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator()),
                ),
              ],
              error: (error, stack) => [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.cloud_off_outlined, size: 44),
                          const SizedBox(height: 12),
                          const Text(
                            'Akış yüklenemedi.',
                            style: TextStyle(fontWeight: FontWeight.w900),
                          ),
                          const SizedBox(height: 8),
                          FilledButton.tonal(
                            onPressed: () => ref.invalidate(feedItemsProvider),
                            child: const Text('Tekrar dene'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
              data: (items) => items.isEmpty
                  ? [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 4, 14, 40),
                          child: Container(
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha:.45)),
                            ),
                            child: Row(children:[
                              Container(width:48,height:48,decoration:BoxDecoration(color:Theme.of(context).colorScheme.primaryContainer,shape:BoxShape.circle),child:const Icon(Icons.forum_outlined)),
                              const SizedBox(width:14),
                              const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                                Text('Topluluk akışı seni bekliyor',style:TextStyle(fontSize:17,fontWeight:FontWeight.w900)),
                                SizedBox(height:4),Text('Takımlarını takip et veya ilk spor yorumunu paylaş.',style:TextStyle(fontSize:12.5)),
                              ])),
                              const SizedBox(width:10),
                              FilledButton(onPressed: () => setState(() => index = 2),child:const Text('Paylaş')),
                            ]),
                          ),
                        ),
                      ),
                    ]
                  : [
                      SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, i) => RepaintBoundary(child: FeedItemCard(item: items[i])),
                          childCount: items.length,
                        ),
                      ),
                    ],
            ),
          ],
        ),
      ),
    );
  }


  Widget _livePulseStrip() {
    final data = ref.watch(footballDayProvider(0));
    final spoiler = ref.watch(appSettingsProvider).spoilerMode;
    return data.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (events) {
        if (events.isEmpty) return const SizedBox.shrink();
        final competitive=events.where((e)=>e.league!='club.friendly'&&e.league!='fifa.friendly').toList();
        final sorted = [...(competitive.isNotEmpty?competitive:events)]..sort((a, b) {
          if (a.live != b.live) return a.live ? -1 : 1;
          if(a.completed!=b.completed)return a.completed?1:-1;
          return (a.date ?? DateTime(2100)).compareTo(b.date ?? DateTime(2100));
        });
        final visible = sorted.take(4).toList();
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 7, 0, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 14, bottom: 8),
                child: Row(children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: visible.any((e) => e.live) ? Colors.redAccent : Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    visible.any((e) => e.live) ? 'Şu an BASEBALL’da canlı' : 'Bugünün maçları',
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                  const Spacer(),
                  TextButton(onPressed: () => setState(() => index = 1), child: const Text('Tümü')),
                ]),
              ),
              SizedBox(
                height: 92,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: visible.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final event = visible[i];
                    return InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () {
                        final title = Uri.encodeQueryComponent('${event.away} - ${event.home}');
                        context.push('/match-room/${Uri.encodeComponent(event.id)}?title=$title');
                      },
                      child: Container(
                        width: 220,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: event.live
                                ? Colors.redAccent.withValues(alpha: .38)
                                : Theme.of(context).colorScheme.outlineVariant.withValues(alpha: .45),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Expanded(child:Text(
                                event.competition.isEmpty?(event.live?'● CANLI':event.completed?'BİTTİ':'YAKLAŞAN'):event.competition,
                                maxLines:1,overflow:TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: event.live ? Colors.redAccent : Theme.of(context).colorScheme.primary,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 10,
                                ),
                              )),
                              const SizedBox(width:6),
                              Text(_homeMatchMeta(event), maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall),
                            ]),
                            const Spacer(),
                            Row(children: [
                              Expanded(child: Text(event.away, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800))),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                child: event.live || event.completed
                                    ? spoiler
                                        ? const Row(mainAxisSize:MainAxisSize.min,children:[Icon(Icons.visibility_off_rounded,size:16),SizedBox(width:4),Text('Gizli',style:TextStyle(fontWeight:FontWeight.w900,fontSize:12))])
                                        : Text('${event.awayScore} - ${event.homeScore}',style:const TextStyle(fontWeight:FontWeight.w900,fontSize:16))
                                    : const Text('VS',style:TextStyle(fontWeight:FontWeight.w900,fontSize:16)),
                              ),
                              Expanded(child: Text(event.home, textAlign: TextAlign.end, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800))),
                            ]),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }


  String _homeMatchMeta(EspnEvent event){
    if(event.live){final d=event.statusDetail.trim();if(d.isEmpty)return 'Canlı';final low=d.toLowerCase();if(low.contains('progress'))return 'Canlı';return d.replaceAll('Halftime','Devre arası').replaceAll('End of','Sonu');}
    if(event.completed)return 'Bitti';
    final d=event.date?.toUtc().add(const Duration(hours:3));
    if(d==null)return 'Yaklaşan';
    return '${d.hour.toString().padLeft(2,'0')}:${d.minute.toString().padLeft(2,'0')}';
  }

  Widget _homeNewsStrip(){
    final news=ref.watch(rssNewsProvider);
    return news.when(
      loading:()=>const SizedBox.shrink(),error:(_,__)=>const SizedBox.shrink(),
      data:(items){
        if(items.isEmpty)return const SizedBox.shrink();
        final turkish=items.where((n)=>n.source!='ESPN').toList();
        final visible=<RssNewsItem>[];final seenSources=<String>{};
        for(final n in turkish){if(seenSources.add(n.source)){visible.add(n);if(visible.length==5)break;}}
        if(visible.length<5){for(final n in turkish){if(!visible.contains(n)){visible.add(n);if(visible.length==5)break;}}}
        if(visible.isEmpty)visible.addAll(items.take(5));
        return Padding(
          padding:const EdgeInsets.fromLTRB(14,4,0,12),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Padding(padding:const EdgeInsets.only(right:14,bottom:8),child:Row(children:[
              const Icon(Icons.newspaper_rounded,size:20),const SizedBox(width:7),
              const Text('Spor Gündemi',style:TextStyle(fontWeight:FontWeight.w900,fontSize:16)),
              const Spacer(),TextButton(onPressed:()=>context.push('/news-hub'),child:const Text('Tümü')),
            ])),
            SizedBox(height:116,child:ListView.separated(
              scrollDirection:Axis.horizontal,itemCount:visible.length,separatorBuilder:(_,__)=>const SizedBox(width:9),
              itemBuilder:(_,i){final n=visible[i];return InkWell(borderRadius:BorderRadius.circular(18),onTap:()=>context.push('/news-hub'),child:Container(
                width:255,padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerLow,borderRadius:BorderRadius.circular(18),border:Border.all(color:Theme.of(context).colorScheme.outlineVariant.withValues(alpha:.45))),
                child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Row(children:[Icon(Icons.bolt_rounded,size:15,color:Theme.of(context).colorScheme.primary),const SizedBox(width:5),Expanded(child:Text('${n.source} • ${n.category}',maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:Theme.of(context).colorScheme.primary,fontWeight:FontWeight.w800,fontSize:11)))]),
                  const SizedBox(height:7),Expanded(child:Text(n.title,maxLines:3,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w900,height:1.12,fontSize:14))),
                ]),
              ));},
            )),
          ]),
        );
      },
    );
  }


  Widget _discover() {
    final items = <({IconData icon, String title, String subtitle, String route})>[
      (icon: Icons.sports_esports_rounded, title: 'Oyun Merkezi', subtitle: 'Tahminler ve mini oyunlar', route: '/game'),
      (icon: Icons.fitness_center_rounded, title: 'Fitness Lab', subtitle: 'Program ve hareket rehberi', route: '/fitness'),
      (icon: Icons.auto_awesome_rounded, title: 'BASEBALL AI', subtitle: 'Spor asistanın', route: '/ai-assistant'),
      (icon: Icons.favorite_rounded, title: 'Fan Match', subtitle: 'Taraftarını bul', route: '/fan-match'),
      (icon: Icons.movie_filter_rounded, title: 'Reels', subtitle: 'Kısa spor videoları', route: '/reels'),
      (icon: Icons.groups_rounded, title: 'Topluluklar', subtitle: 'Kulüplere katıl', route: '/communities'),
      (icon: Icons.storefront_rounded, title: 'Mağaza', subtitle: 'BP ve profil öğeleri', route: '/store'),
      (icon: Icons.scoreboard_rounded, title: 'Canlı Skorlar', subtitle: 'Maçları anlık takip et', route: '/live-scores'),
      (icon: Icons.live_tv_rounded, title: 'Yayın Odası', subtitle: 'Birlikte izle, sohbet et', route: '/broadcast-room'),
      (icon: Icons.emoji_events_rounded, title: 'Başarımlar', subtitle: 'Rozetlerini topla', route: '/achievements'),
      (icon: Icons.auto_stories_rounded, title: 'Spor Kültürü', subtitle: 'Anime, manga ve rehber', route: '/sport-culture'),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: .45),
          ),
        ),
        child: ExpansionTile(
          initiallyExpanded: false,
          shape: const Border(),
          collapsedShape: const Border(),
          leading: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF8B5CF6), Color(0xFF06B6D4)],
              ),
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Icon(Icons.explore_rounded, color: Colors.white),
          ),
          title: const Text(
            'Keşfet',
            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
          ),
          subtitle: const Text('Oyun, topluluk, reels, mağaza ve daha fazlası'),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final cols = constraints.maxWidth > 900
                      ? 4
                      : constraints.maxWidth > 560
                          ? 3
                          : 2;
                  return GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: items.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      crossAxisSpacing: 8,
                      mainAxisSpacing: 8,
                      childAspectRatio: 2.35,
                    ),
                    itemBuilder: (context, i) {
                      final item = items[i];
                      return Material(
                        color: Theme.of(context).colorScheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(16),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => context.push(item.route),
                          child: Padding(
                            padding: const EdgeInsets.all(11),
                            child: Row(
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: Theme.of(context).colorScheme.primary.withValues(alpha: .12),
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: Icon(item.icon, color: Theme.of(context).colorScheme.primary, size: 21),
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontWeight: FontWeight.w900),
                                      ),
                                      Text(
                                        item.subtitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context).textTheme.labelSmall,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _topBar() => Padding(
    padding: const EdgeInsets.fromLTRB(14, 10, 8, 4),
    child: LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxWidth < 560;
        return Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  BaseballWordmark(height: compact ? 26 : 31, color: Theme.of(context).colorScheme.onSurface),
                  if (!compact) const Padding(padding: EdgeInsets.only(top: 2), child: Text('Sporun sosyal ağı • maçı birlikte yaşa.', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: Colors.grey))),
                ],
              ),
            ),
            if (!compact) ...[
              IconButton(tooltip: 'Reels', onPressed: () => context.push('/reels'), icon: const Icon(Icons.movie_filter_outlined)),
              IconButton(tooltip: 'Oyun Merkezi', onPressed: () => context.push('/game'), icon: const Icon(Icons.sports_esports_outlined)),
            ],
            IconButton(
              tooltip: 'Gündem',
              visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
              constraints: compact ? const BoxConstraints.tightFor(width: 38, height: 38) : null,
              onPressed: () => context.push('/news-hub'),
              icon: const Icon(Icons.newspaper_rounded),
            ),
            IconButton(
              tooltip: 'Ara',
              visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
              constraints: compact ? const BoxConstraints.tightFor(width: 38, height: 38) : null,
              onPressed: () => context.push('/search'),
              icon: const Icon(Icons.search_rounded),
            ),
            Consumer(builder: (context, ref, _) {
              final n = ref.watch(unreadMessagesProvider).valueOrNull ?? 0;
              return IconButton(
                tooltip: 'Mesajlar',
                visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
                constraints: compact ? const BoxConstraints.tightFor(width: 38, height: 38) : null,
                onPressed: () => context.push('/messages'),
                icon: n > 0
                    ? Badge(label: Text(n > 99 ? '99+' : '$n'), child: const Icon(Icons.chat_bubble_outline_rounded))
                    : const Icon(Icons.chat_bubble_outline_rounded),
              );
            }),
            Consumer(builder: (context, ref, _) {
              final unread = ref.watch(notificationsProvider).valueOrNull?.where((n) => !n.read).length ?? 0;
              return IconButton(
                tooltip: 'Bildirimler',
                visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
                constraints: compact ? const BoxConstraints.tightFor(width: 38, height: 38) : null,
                onPressed: () => context.push('/notifications'),
                icon: unread > 0 ? Badge(label: Text(unread > 99 ? '99+' : '$unread'), child: const Icon(Icons.notifications_none)) : const Icon(Icons.notifications_none),
              );
            }),
          ],
        );
      },
    ),
  );

Widget _live() => const LiveScoresScreen(embedded: true);

  Widget _create() {
    final profile=ref.watch(userProfileProvider);
    final scheme=Theme.of(context).colorScheme;
    final name=profile.displayName.isNotEmpty?profile.displayName:(profile.username.isNotEmpty?profile.username:'Sen');
    Widget mode(IconData icon,String title,String sub,VoidCallback tap)=>Material(color:scheme.surfaceContainerHigh,borderRadius:BorderRadius.circular(19),clipBehavior:Clip.antiAlias,child:InkWell(onTap:tap,child:Padding(padding:const EdgeInsets.all(14),child:Row(children:[Container(width:42,height:42,decoration:BoxDecoration(color:scheme.primary.withValues(alpha:.14),borderRadius:BorderRadius.circular(13)),child:Icon(icon,color:scheme.primary)),const SizedBox(width:11),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:const TextStyle(fontWeight:FontWeight.w900)),Text(sub,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:11,color:scheme.onSurfaceVariant))])),const Icon(Icons.chevron_right_rounded)]))));
    Widget quick(IconData icon,String label,VoidCallback? tap,{bool active=false})=>ActionChip(side:BorderSide(color:active?scheme.primary:scheme.outlineVariant),backgroundColor:active?scheme.primary.withValues(alpha:.12):null,avatar:Icon(icon,size:18,color:active?scheme.primary:null),label:Text(label,maxLines:1,overflow:TextOverflow.ellipsis),onPressed:tap);
    return _PageShell(title:'Oluştur',child:LayoutBuilder(builder:(context,box){final wide=box.maxWidth>760;return ListView(padding:EdgeInsets.symmetric(horizontal:box.maxWidth>900?36:14,vertical:14),children:[
      Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(gradient:LinearGradient(colors:[scheme.primary.withValues(alpha:.18),scheme.surfaceContainerHigh,scheme.tertiary.withValues(alpha:.08)]),borderRadius:BorderRadius.circular(24),border:Border.all(color:scheme.primary.withValues(alpha:.22))),child:Row(children:[CircleAvatar(radius:23,backgroundImage:profile.avatarUrl.isNotEmpty?NetworkImage(profile.avatarUrl):null,child:profile.avatarUrl.isEmpty?Text(name[0].toUpperCase()):null),const SizedBox(width:11),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('Ne paylaşmak istiyorsun, $name?',style:const TextStyle(fontSize:17,fontWeight:FontWeight.w900)),Text('Önce içeriği oluştur; spor, konu ve diğer bilgiler isteğe bağlı.',style:TextStyle(color:scheme.onSurfaceVariant,fontSize:12))]))])),
      const SizedBox(height:12),
      if(wide)Row(children:[Expanded(child:mode(Icons.article_rounded,'Gönderi','Yazı, fotoğraf veya anket',()=>_postFocus.requestFocus())),const SizedBox(width:8),Expanded(child:mode(Icons.movie_creation_rounded,'Reels','Dikey video stüdyosu',()=>context.push('/reels/create'))),const SizedBox(width:8),Expanded(child:mode(Icons.auto_awesome_rounded,'Hikâye','Metin, fotoğraf veya video',()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const StoryComposerScreen()))))])
      else SizedBox(height:88,child:ListView(scrollDirection:Axis.horizontal,children:[SizedBox(width:220,child:mode(Icons.article_rounded,'Gönderi','Yazı, fotoğraf veya anket',()=>_postFocus.requestFocus())),const SizedBox(width:8),SizedBox(width:220,child:mode(Icons.movie_creation_rounded,'Reels','Dikey video stüdyosu',()=>context.push('/reels/create'))),const SizedBox(width:8),SizedBox(width:220,child:mode(Icons.auto_awesome_rounded,'Hikâye','Metin, fotoğraf veya video',()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>const StoryComposerScreen()))))])),
      const SizedBox(height:14),
      Container(padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:scheme.surfaceContainer,borderRadius:BorderRadius.circular(24),border:Border.all(color:scheme.outlineVariant)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[CircleAvatar(radius:21,backgroundImage:profile.avatarUrl.isNotEmpty?NetworkImage(profile.avatarUrl):null),const SizedBox(width:10),Expanded(child:Text(name,style:const TextStyle(fontWeight:FontWeight.w900))),PopupMenuButton<String>(tooltip:'Görünürlük',onSelected:(v)=>setState(()=>_postVisibility=v),itemBuilder:(_)=>const[PopupMenuItem(value:'public',child:Text('Herkese açık')),PopupMenuItem(value:'followers',child:Text('Takipçiler')),PopupMenuItem(value:'close_friends',child:Text('Yakın arkadaşlar')),PopupMenuItem(value:'only_me',child:Text('Sadece ben'))],child:Chip(avatar:Icon(_postVisibility=='close_friends'?Icons.star_rounded:_postVisibility=='only_me'?Icons.lock_outline:_postVisibility=='followers'?Icons.people_outline:Icons.public,size:15),label:Text(switch(_postVisibility){'followers'=>'Takipçiler','close_friends'=>'Yakın arkadaşlar','only_me'=>'Sadece ben',_=>'Herkese açık'})))]),
        const SizedBox(height:10),
        MentionTextField(controller:_postController,focusNode:_postFocus,enabled:!_posting,minLines:3,maxLines:7,maxLength:2000,hintText:_newsDraft==null?'Bir şeyler paylaş…  @kullanıcı yazınca arama açılır':'Bu haber hakkında ne düşünüyorsun?',onChanged:(_){if(mounted)setState((){});},decoration:InputDecoration(hintText:_newsDraft==null?'Bir şeyler paylaş…  @kullanıcı yazınca arama açılır':'Bu haber hakkında ne düşünüyorsun?',border:InputBorder.none,filled:false)),
        if(_newsDraft!=null)...[const SizedBox(height:8),_NewsDraftCard(draft:_newsDraft!,onRemove:()=>setState(()=>_newsDraft=null))],
        if(_postImage!=null)...[const SizedBox(height:10),FutureBuilder<Uint8List>(future:_postImage!.readAsBytes(),builder:(c,snap)=>ClipRRect(borderRadius:BorderRadius.circular(20),child:Stack(children:[if(snap.data!=null)Image.memory(snap.data!,height:box.maxWidth>720?330:250,width:double.infinity,fit:BoxFit.cover)else const SizedBox(height:220,child:Center(child:CircularProgressIndicator())),Positioned(right:8,top:8,child:IconButton.filled(onPressed:()=>setState(()=>_postImage=null),icon:const Icon(Icons.close_rounded)))])))],
        const Divider(height:22),
        SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
          quick(Icons.image_outlined,_postImage==null?'Fotoğraf':'Fotoğraf ✓',_posting?null:()async{final x=await ImagePicker().pickImage(source:ImageSource.gallery,imageQuality:88,maxWidth:1800);if(x!=null&&mounted)setState(()=>_postImage=x);},active:_postImage!=null),const SizedBox(width:7),
          quick(Icons.videocam_outlined,'Reels',_posting?null:()=>context.push('/reels/create')),const SizedBox(width:7),
          quick(Icons.poll_outlined,'Anket',_posting?null:()=>setState(()=>_pollEnabled=!_pollEnabled),active:_pollEnabled),const SizedBox(width:7),
          quick(Icons.location_on_outlined,_postLocation.isEmpty?'Konum':_postLocation,_posting?null:_pickPostLocation,active:_postLocation.isNotEmpty),const SizedBox(width:7),
          quick(Icons.music_note_rounded,_postMusic==null?'Müzik':_postMusic!.title,_posting?null:_pickPostMusic,active:_postMusic!=null),
        ])),
      ])),
      if(_pollEnabled)...[const SizedBox(height:12),Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:scheme.surfaceContainerHigh,borderRadius:BorderRadius.circular(20)),child:Column(children:[TextField(controller:_pollQuestion,maxLength:180,decoration:const InputDecoration(labelText:'Anket sorusu',prefixIcon:Icon(Icons.poll_outlined))),const SizedBox(height:8),TextField(controller:_pollA,maxLength:80,decoration:const InputDecoration(labelText:'1. seçenek')),const SizedBox(height:8),TextField(controller:_pollB,maxLength:80,decoration:const InputDecoration(labelText:'2. seçenek')),const SizedBox(height:8),TextField(controller:_pollC,maxLength:80,decoration:const InputDecoration(labelText:'3. seçenek (isteğe bağlı)'))]))],
      const SizedBox(height:12),
      Card(child:ExpansionTile(initiallyExpanded:false,leading:const Icon(Icons.tune_rounded),title:const Text('Ayrıntılar',style:TextStyle(fontWeight:FontWeight.w900)),subtitle:const Text('Spor, konu, ortak çalışan, zamanlama ve yorum ayarları isteğe bağlı'),childrenPadding:const EdgeInsets.fromLTRB(14,0,14,14),children:[
        if(_postSport==SportCategory.all&&suggestSportFromText(_postController.text)!=null)Align(alignment:Alignment.centerLeft,child:ActionChip(avatar:const Icon(Icons.auto_awesome_rounded,size:17),label:Text('Önerilen spor: ${suggestSportFromText(_postController.text)!.title}'),onPressed:()=>setState(()=>_postSport=suggestSportFromText(_postController.text)!))),
        const SizedBox(height:6),
        DropdownButtonFormField<SportCategory>(initialValue:_postSport,items:[const DropdownMenuItem(value:SportCategory.all,child:Text('Spor seçme')),for(final x in SportCategory.values.where((e)=>e!=SportCategory.all))DropdownMenuItem(value:x,child:Text(x.title))],onChanged:_posting?null:(v)=>setState(()=>_postSport=v??SportCategory.all),decoration:const InputDecoration(prefixIcon:Icon(Icons.sports_rounded),labelText:'Spor (isteğe bağlı)')),
        const SizedBox(height:10),DropdownButtonFormField<String>(initialValue:_postTopic,items:const ['Tartışma','Transfer','Maç Günü','Tahmin','İstatistik','Mizah','Soru','Gündem'].map((x)=>DropdownMenuItem(value:x,child:Text(x))).toList(),onChanged:_posting?null:(v)=>setState(()=>_postTopic=v??'Tartışma'),decoration:const InputDecoration(prefixIcon:Icon(Icons.topic_outlined),labelText:'Konu')),
        const SizedBox(height:8),ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.group_add_outlined),title:Text(_postCollaborators.isEmpty?'Ortak gönderi':'${_postCollaborators.length} ortak'),subtitle:Text(_postCollaborators.isEmpty?'İsteğe bağlı collab daveti':'@${_postCollaborators.map((e)=>e['username']??'').join(', @')}'),trailing:const Icon(Icons.chevron_right),onTap:_posting?null:_addPostCollaborator),
        ListTile(contentPadding:EdgeInsets.zero,leading:const Icon(Icons.schedule_rounded),title:Text(_postScheduledFor==null?'Şimdi yayınla':'${_postScheduledFor!.day}.${_postScheduledFor!.month} ${TimeOfDay.fromDateTime(_postScheduledFor!).format(context)}'),subtitle:const Text('İstersen ileri tarihe zamanla'),trailing:_postScheduledFor==null?const Icon(Icons.chevron_right):IconButton(onPressed:()=>setState(()=>_postScheduledFor=null),icon:const Icon(Icons.close)),onTap:_posting?null:_pickPostSchedule),
        SwitchListTile(contentPadding:EdgeInsets.zero,value:_postAllowComments,onChanged:_posting?null:(v)=>setState(()=>_postAllowComments=v),secondary:const Icon(Icons.mode_comment_outlined),title:const Text('Yorumlara izin ver',style:TextStyle(fontWeight:FontWeight.w800))),
      ])),
      const SizedBox(height:12),
      Row(children:[Expanded(child:OutlinedButton.icon(onPressed:_posting?null:_savePostDraft,icon:const Icon(Icons.save_outlined),label:const Text('Taslak'))),const SizedBox(width:10),Expanded(flex:2,child:SizedBox(height:54,child:FilledButton.icon(onPressed:_posting?null:_submitPost,icon:_posting?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):Icon(_postScheduledFor==null?Icons.send_rounded:Icons.schedule_send_rounded),label:Text(_posting?'Paylaşılıyor…':(_postScheduledFor==null?'Yayınla':'Zamanla')))))]),
    ]);}));
  }

  Future<void> _pickPostLocation() async {
    final place=await showLocationPicker(context,initialQuery:_postLocation);
    if(place!=null&&mounted) {
      setState(()=>_postLocation=place.label);
    }
  }

  Future<void> _pickPostMusic() async {
    final track=await showMusicPicker(context);
    if(track!=null&&mounted) {
      setState(()=>_postMusic=track);
    }
  }

  Future<void> _pickPostSchedule() async {
    final now=DateTime.now();
    final day=await showDatePicker(context:context,firstDate:now,lastDate:now.add(const Duration(days:180)),initialDate:_postScheduledFor??now);
    if(day==null||!mounted) {
      return;
    }
    final time=await showTimePicker(context:context,initialTime:TimeOfDay.fromDateTime(_postScheduledFor??now.add(const Duration(minutes:10))));
    if(time==null||!mounted) {
      return;
    }
    setState(()=>_postScheduledFor=DateTime(day.year,day.month,day.day,time.hour,time.minute));
  }

  Future<void> _addPostCollaborator() async {
    QaDiagnostics.markArea('Post Collab Picker');
    final picked = await showPeoplePicker(context, ref, title: 'Ortak çalışan ekle');
    if (picked != null && mounted && !_postCollaborators.any((x) => x['id'] == picked['id'])) {
      setState(() => _postCollaborators.add(picked));
    }
  }

  Future<void> _savePostDraft() async {
    if(_posting) {
      return;
    }
    var mediaUrl='';
    var mediaName='';
    if(_postImage!=null){
      mediaName=_postImage!.name;
      final ext=mediaName.contains('.')?mediaName.split('.').last:'jpg';
      mediaUrl=await ref.read(v23SocialRepositoryProvider).uploadDraftMedia(await _postImage!.readAsBytes(),ext);
    }
    await ref.read(v23SocialRepositoryProvider).saveDraft(kind:'post',payload:{
      'content':_postController.text.trim(),'sport':_postSport.dbValue,'topic':_postTopic,'visibility':_postVisibility,'location':_postLocation,'allow_comments':_postAllowComments,
      'music_title':_postMusic?.title??'','music_artist':_postMusic?.artist??'','music_url':_postMusic?.audioUrl??'',
      'collaborators':_postCollaborators.map((e)=>{'id':e['id'],'username':e['username']}).toList(),
      'media_url':mediaUrl,'media_name':mediaName,'media_type':mediaUrl.isEmpty?'none':'image',
      'poll_enabled':_pollEnabled,'poll_question':_pollQuestion.text.trim(),'poll_options':[_pollA.text.trim(),_pollB.text.trim(),_pollC.text.trim()].where((e)=>e.isNotEmpty).toList(),
      if(_newsDraft!=null)'news_payload':_newsDraft!.encode(comment:''),
    },scheduledFor:_postScheduledFor);
    ref.invalidate(draftsProvider);if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Gönderi taslağı medya ve ayarlarıyla kaydedildi.')));
  }

  Future<void> _submitPost() async {
    final comment = _postController.text.trim();
    final text = _newsDraft==null ? (comment.isEmpty&&_postImage!=null?'Fotoğraf paylaşımı':comment) : _newsDraft!.encode(comment:comment);
    if (text.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Gönderi boş olamaz.')));
      return;
    }
    if(_pollEnabled && (_pollQuestion.text.trim().isEmpty || _pollA.text.trim().isEmpty || _pollB.text.trim().isEmpty)){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Anket için soru ve en az 2 seçenek gerekli.')));return;
    }
    final wasScheduled=_postScheduledFor!=null&&_postScheduledFor!.isAfter(DateTime.now());
    setState(() => _posting = true);
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
          duration: Duration(minutes: 5),
          behavior: SnackBarBehavior.floating,
          content: Row(children:[
            SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)),
            SizedBox(width:12),
            Text('Gönderin yükleniyor…'),
          ]),
        ));
    }
    try {
      await ref
          .read(postsRepositoryProvider)
          .createPost(
            content: text,
            sport: _postSport,
            mediaBytes: _postImage == null
                ? null
                : await _postImage!.readAsBytes(),
            mediaExtension: _postImage?.name.split('.').last ?? 'jpg',
            pollQuestion: _pollEnabled ? _pollQuestion.text : '',
            pollOptions: _pollEnabled ? [_pollA.text,_pollB.text,_pollC.text] : const [],
            topic: _postTopic,
            visibility: _postVisibility,
            allowComments: _postAllowComments,
            locationLabel: _postLocation,
            mediaType: _postImage==null?'none':'image',
            audioUrl: _postMusic?.audioUrl??'',
            audioTitle: _postMusic?.title??'',
            audioArtist: _postMusic?.artist??'',
            scheduledFor: _postScheduledFor,
            collaboratorUserIds: _postCollaborators.map((e)=>e['id'].toString()).toList(),
          );
      _postController.clear();
      _newsDraft=null;
      _postImage = null;
      _postLocation='';_postVisibility='public';_postAllowComments=true;_postMusic=null;_postScheduledFor=null;_postCollaborators.clear();_postSport=SportCategory.all;_postTopic='Tartışma';
      _pollEnabled=false;_pollQuestion.clear();_pollA.clear();_pollB.clear();_pollC.clear();
      ref.invalidate(feedItemsProvider);
      ref.invalidate(myPostsProvider);
      ref.invalidate(profileStatsProvider);
      ref.read(gamificationProvider.notifier).track('daily_posts');
      ref.read(gamificationProvider.notifier).track('posts');
      if (!mounted) {
        return;
      }
      setState(() => index = 0);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(wasScheduled?'Gönderin zamanlandı.':'Gönderin yayınlandı ✓'),
        ));
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Gönderi yayınlanamadı: ${error.toString()}'),
          action: SnackBarAction(label:'Tekrar dene',onPressed:_submitPost),
        ));
    } finally {
      if (mounted) {
        setState(() => _posting = false);
      }
    }
  }

  Widget _profile() => _PageShell(
    title: 'Profil',
    actions: [
      IconButton(
        onPressed: () => context.push('/settings'),
        icon: const Icon(Icons.settings_outlined),
      ),
    ],
    child: const ProfileDashboard(),
  );
}

class _PageShell extends StatelessWidget {
  final String title;
  final Widget child;
  final List<Widget> actions;

  const _PageShell({
    required this.title,
    required this.child,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 10, 8),
          child: Row(
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 27,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const Spacer(),
              ...actions,
            ],
          ),
        ),
        Expanded(child: child),
      ],
    ),
  );
}

class _Section extends StatelessWidget {
  final String title, subtitle;
  const _Section({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
        ),
        Text(
          subtitle,
          style: const TextStyle(fontSize: 11, color: Colors.grey),
        ),
      ],
    ),
  );
}


class _NewsDraftCard extends StatelessWidget {
  const _NewsDraftCard({required this.draft, required this.onRemove});

  final NewsShareDraft draft;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        children: [
          if (draft.imageUrl.isNotEmpty)
            Image.network(
              draft.imageUrl,
              width: 130,
              height: 110,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.newspaper_rounded, size: 16, color: colors.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          draft.source,
                          style: TextStyle(color: colors.primary, fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton(
                        onPressed: onRemove,
                        icon: const Icon(Icons.close_rounded),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                  Text(
                    draft.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                  if (draft.description.isNotEmpty)
                    Text(
                      draft.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
