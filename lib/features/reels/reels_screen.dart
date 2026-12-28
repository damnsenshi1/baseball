import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:video_player/video_player.dart';

import '../stories/story_widgets.dart';
import '../../core/music/music_picker.dart';
import '../../core/music/song_player.dart';
import '../../core/design/bb.dart';
import '../../core/qa/qa_diagnostics.dart';
import '../../core/social/rich_body.dart';
import '../../providers/app_settings_provider.dart';
import '../comments/comments.dart';
import '../feed/models/feed_item.dart';
import '../feed/providers/feed_providers.dart';
import '../feed/widgets/post_actions.dart';
import '../feed/widgets/post_media.dart' show HeartBurst;
import '../feed/widgets/video_parts.dart';
import '../monetization/monetization.dart';
import '../social/providers/follow_providers.dart';

export 'reel_composer.dart';

/// Kısa videolar: tam ekran, yukarı kaydırarak sonraki.
class ReelsScreen extends ConsumerStatefulWidget {
  const ReelsScreen({super.key, this.embedded = false, this.startPostId = ''});
  final bool embedded;

  /// Akıştan açılan video ilk sırada gelir.
  final String startPostId;
  @override
  ConsumerState<ReelsScreen> createState() => _ReelsScreenState();
}

class _ReelsScreenState extends ConsumerState<ReelsScreen> {
  final _pages = PageController();
  int _i = 0;
  bool _following = false;

  void _source(bool following) {
    if (following == _following) return;
    if (_pages.hasClients) _pages.jumpToPage(0);
    setState(() {
      _following = following;
      _i = 0;
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final source = _following ? followingVideosProvider : videoFeedProvider;
    final feed = ref.watch(source);
    final first = widget.startPostId.isEmpty || _following ? null : ref.watch(postByIdProvider(widget.startPostId));
    final items = <FeedItem>[
      if (first?.valueOrNull case final x?) if (x.imageUrl.isNotEmpty) x,
      for (final x in feed.valueOrNull ?? const <FeedItem>[]) if (x.imageUrl.isNotEmpty && (_following || x.id != widget.startPostId)) x,
    ];
    final waiting = (first?.isLoading ?? false) || (feed.isLoading && items.isEmpty);
    final Widget body;
    if (waiting) {
      body = const Center(child: CircularProgressIndicator(color: Colors.white70));
    } else if (items.isEmpty) {
      final Widget note = feed.hasError
          ? EmptyNote(text: 'Videolar yüklenemedi. Bağlantını kontrol et.', action: 'Tekrar dene', onAction: () => ref.invalidate(source))
          : _following ? EmptyNote(title: 'Takip ettiklerinden video yok', text: 'Yeni kişiler takip et ya da önerilen videolara dön.', action: 'Sana göre', onAction: () => _source(false)) : EmptyNote(title: 'Henüz video yok', text: 'Golünü, antrenmanını ya da en iyi hareketini paylaş.', action: 'Video paylaş', onAction: () => context.push('/reels/create'));
      final ad = feed.hasError || _following ? null : watchSponsors(ref, 'video').firstOrNull;
      body = ad == null ? note : PageView(scrollDirection: Axis.vertical, children: [note, SponsorReel(ad, key: ValueKey('reklam-${ad.id}'))]);
    } else {
      final pages = withSponsors(items, watchSponsors(ref, 'video'), ref.watch(monetizationProvider).valueOrNull?.every ?? 8);
      body = PageView.builder(
        controller: _pages,
        scrollDirection: Axis.vertical,
        allowImplicitScrolling: true, // Sıradaki video önceden hazırlanır.
        itemCount: pages.length,
        onPageChanged: (i) {
          setState(() => _i = i);
          if (i > pages.length - 4) ref.read(source.notifier).loadMore();
        },
        itemBuilder: (_, i) => switch (pages[i]) {
          final Sponsor s => SponsorReel(s, key: ValueKey('reklam-${s.id}')),
          final x => _ReelPage(key: ValueKey((x as FeedItem).id), item: x, active: i == _i, near: (i - _i).abs() <= 1),
        },
      );
    }
    final view = Theme(
      data: appTheme(Brightness.dark),
      child: Stack(fit: StackFit.expand, children: [
        const ColoredBox(color: Palet.nightDeep),
        body,
        const IgnorePointer(child: Align(alignment: Alignment.topCenter, child: SizedBox(height: 130, width: double.infinity, child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x99000000), Color(0x00000000)])))))),
        SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: Row(children: [
              if (!widget.embedded) IconButton(tooltip: 'Geri', onPressed: () => context.canPop() ? context.pop() : context.go('/home'), icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white)) else const SizedBox(width: 8),
              for (final (label, following) in const [('Sana göre', false), ('Takip', true)])
                Semantics(
                  button: true,
                  selected: _following == following,
                  child: InkWell(
                    onTap: () => _source(following),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 12),
                      child: Text(label, style: TextStyle(color: _following == following ? Colors.white : Colors.white70, fontSize: 18, fontWeight: _following == following ? FontWeight.w700 : FontWeight.w500, shadows: const [Shadow(color: Colors.black54, blurRadius: 8)])),
                    ),
                  ),
                ),
              const Spacer(),
              Consumer(builder: (_, ref, __) {
                final on = ref.watch(reelSoundProvider);
                return IconButton(tooltip: on ? 'Sesi kapat' : 'Sesi aç', onPressed: ref.read(reelSoundProvider.notifier).toggle, icon: Icon(on ? Icons.volume_up_rounded : Icons.volume_off_rounded, color: Colors.white, size: 26));
              }),
              IconButton(tooltip: 'Video paylaş', onPressed: () => context.push('/reels/create'), icon: const Icon(Icons.add_a_photo_outlined, color: Colors.white, size: 25)),
              const SizedBox(width: 4),
            ]),
          ),
        ),
      ]),
    );
    return widget.embedded ? view : AnnotatedRegion<SystemUiOverlayStyle>(value: SystemUiOverlayStyle.light, child: Scaffold(backgroundColor: Palet.nightDeep, body: view));
  }
}

class _ReelPage extends ConsumerStatefulWidget {
  const _ReelPage({super.key, required this.item, required this.active, required this.near});
  final FeedItem item;
  final bool active, near;
  @override
  ConsumerState<_ReelPage> createState() => _ReelPageState();
}

class _ReelPageState extends ConsumerState<_ReelPage> with WidgetsBindingObserver {
  VideoPlayerController? _c;
  SongPlayer? _music;
  bool _loading = false, _failed = false, _stopped = false, _allowed = false, _fast = false, _seeking = false;
  int _hearts = 0, _taps = 0;
  double? _ratio;

  FeedItem get item => widget.item;
  bool get _play => widget.active && !_stopped && TickerMode.of(context);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync(); // Üstüne sayfa açılınca TickerMode kapanır, video durur.
  }

  @override
  void didUpdateWidget(_ReelPage old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      _stopped = false;
      _c?.seekTo(Duration.zero);
    }
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _sync();
    } else {
      _c?.pause();
      _music?.pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _c?.dispose();
    _music?.dispose();
    super.dispose();
  }

  void _sync() {
    if (!widget.near) {
      _c?.dispose();
      _c = null;
      _music?.dispose();
      _music = null;
      return;
    }
    final saver = ref.read(appSettingsProvider).dataSaver;
    if (_c == null) {
      if (!saver || (widget.active && _allowed)) widget.active ? _load() : _later();
      return;
    }
    if (_play) {
      _c!.play();
      _playMusic();
    } else {
      _c!.pause();
      _music?.pause();
    }
  }

  /// Komşu video, ekrandaki açılana kadar bekler; hat ikiye bölünmez.
  void _later() => Future<void>.delayed(const Duration(milliseconds: 1200), () {
        if (mounted && widget.near && _c == null) _load();
      });

  bool get _sound => ref.read(reelSoundProvider);
  void _volume() {
    _c?.setVolume(_sound && item.audioUrl.isEmpty ? 1 : 0);
    _music?.volume(_sound ? 1 : 0);
  }

  void _speed(bool fast) {
    if (_c == null || fast == _fast) return;
    if (fast) HapticFeedback.selectionClick();
    _c!.setPlaybackSpeed(fast ? 2 : 1);
    setState(() => _fast = fast);
  }

  Future<void> _playMusic() async {
    final a = item.audioUrl;
    if (a.isEmpty) return;
    if (_music != null) return _music!.resume();
    final p = _music = SongPlayer()..volume(_sound ? 1 : 0);
    // Şarkı açılamazsa video kendi sesiyle sürer.
    if (!await p.play(a, start: item.song!.start, overVideo: true)) {
      _c?.setVolume(_sound ? 1 : 0);
    } else if (!mounted || !_play) {
      p.pause();
    }
  }

  Future<void> _load() async {
    if (_loading || _failed) return;
    _loading = true;
    final c = VideoPlayerController.networkUrl(Uri.parse(item.imageUrl));
    try {
      await c.initialize().timeout(const Duration(seconds: 25));
      await c.setLooping(true);
      await c.setVolume(_sound && item.audioUrl.isEmpty ? 1 : 0);
      if (!mounted || !widget.near) return unawaited(c.dispose());
      setState(() => _c = c);
      _sync();
    } catch (e, st) {
      unawaited(c.dispose());
      QaDiagnostics.record(e, stack: st, kind: 'reel_video', context: item.imageUrl);
      if (mounted) setState(() => _failed = true);
    } finally {
      _loading = false;
    }
  }

  void _tap() {
    if (_failed) {
      setState(() => _failed = false);
      _load();
    } else if (_c == null) {
      setState(() => _allowed = true);
      _load();
    } else {
      setState(() {
        _stopped = !_stopped;
        _taps++;
      });
      _sync();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(reelSoundProvider, (_, __) => _volume());
    final s = ref.watch(postStateProvider.select((m) => m[item.id])) ?? PostState.of(item);
    final a = PostActions(context, ref, item);
    final saver = ref.watch(appSettingsProvider.select((x) => x.dataSaver));
    final text = cleanPostText(item.body);
    final c = _c, waiting = c == null && saver && !_allowed;
    // Yatay video kırpılmaz, dikey video ekranı doldurur.
    final wide = (_ratio ?? c?.value.aspectRatio ?? item.mediaRatio ?? .56) > .8;
    final fit = wide ? BoxFit.contain : BoxFit.cover;
    const shadow = [Shadow(color: Colors.black54, blurRadius: 8)];
    Widget act(IconData icon, String count, String hint, VoidCallback tap, {Color color = Colors.white}) => Semantics(
          button: true,
          label: hint,
          excludeSemantics: true,
          child: InkResponse(
            onTap: tap,
            radius: 32,
            child: SizedBox(
              width: 58,
              height: count.isEmpty ? 52 : 62,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                AnimatedSwitcher(duration: const Duration(milliseconds: 180), transitionBuilder: (w, x) => ScaleTransition(scale: x, child: w), child: Icon(icon, key: ValueKey(icon), color: color, size: 31, shadows: shadow)),
                if (count.isNotEmpty) Text(count, maxLines: 1, style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.3, fontWeight: FontWeight.w600, shadows: shadow)),
              ]),
            ),
          ),
        );
    void profile() => context.push('/user/${item.userId}');

    return Stack(fit: StackFit.expand, children: [
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: () {
          a.like(only: true);
          setState(() => _hearts++);
        },
        onTap: _tap,
        onLongPressStart: (_) => _speed(true),
        onLongPressEnd: (_) => _speed(false),
        onLongPressCancel: () => _speed(false),
        child: Stack(fit: StackFit.expand, children: [
          VideoCover(url: item.coverUrl, fit: fit, onRatio: (r) => r == _ratio ? null : setState(() => _ratio = r)),
          if (c != null) FittedBox(fit: fit, clipBehavior: Clip.hardEdge, child: SizedBox(width: c.value.size.width, height: c.value.size.height, child: VideoPlayer(c))),
          if (_failed)
            const ColoredBox(color: Colors.black54, child: Center(child: Text('Video açılamadı.\nTekrar denemek için dokun.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 17))))
          else if (waiting || _stopped)
            const Center(child: Icon(Icons.play_arrow_rounded, size: 92, color: Colors.white, shadows: [Shadow(color: Colors.black54, blurRadius: 18)])),
          if (_taps > 0 && !_stopped) VideoFlash(Icons.play_arrow_rounded, key: ValueKey(_taps)),
          if (_hearts > 0) HeartBurst(key: ValueKey(_hearts)),
        ]),
      ),
      const IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment(0, .1), end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xCC000000)])))),
      if (_fast)
        const IgnorePointer(
          child: SafeArea(
            child: Align(
              alignment: Alignment(0, -.72),
              child: DecoratedBox(decoration: ShapeDecoration(color: Color(0x99000000), shape: StadiumBorder()), child: Padding(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8), child: Text('2 kat hızlı', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)))),
            ),
          ),
        ),
      // Hızlı izlerken yazılar çekilir, yalnızca video kalır.
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: SafeArea(
          top: false,
          child: AnimatedOpacity(
            opacity: _fast ? 0 : 1,
            duration: const Duration(milliseconds: 150),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              AnimatedOpacity(
                opacity: _seeking ? 0 : 1,
                duration: const Duration(milliseconds: 150),
                child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 6, 0),
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Row(children: [
                        StoryAvatar(userId: item.userId, name: item.author, url: item.authorAvatarUrl, size: 42, onTap: profile),
                        const SizedBox(width: 10),
                        Flexible(child: GestureDetector(onTap: profile, child: Text(item.author, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700, shadows: shadow)))),
                        const SizedBox(width: 10),
                        FollowButton(userId: item.userId, name: item.author, initial: item.isFollowing ? Follow.following : Follow.none, onDark: true, hideWhenFollowing: true),
                      ]),
                      if (text.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .35),
                            child: SingleChildScrollView(child: RichBody(text, collapsedLines: 2, linkColor: Palet.cream, style: const TextStyle(color: Colors.white, fontSize: 15.5, height: 1.35, shadows: shadow))),
                          ),
                        ),
                      if (item.audioTitle.isNotEmpty || item.locationLabel.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: InkWell(onTap: item.song == null ? null : () => showSong(context, item.song!), child: Row(children: [
                            Icon(item.audioTitle.isNotEmpty ? Icons.music_note_rounded : Icons.location_on_outlined, size: 17, color: Colors.white),
                            const SizedBox(width: 5),
                            Flexible(child: Text(item.song?.label ?? (item.audioTitle.isNotEmpty ? item.audioTitle : item.locationLabel), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500))),
                          ])),
                        ),
                      const SizedBox(height: 10),
                    ]),
                  ),
                  const SizedBox(width: 6),
                  Column(mainAxisSize: MainAxisSize.min, children: [
                    act(s.liked ? Icons.favorite_rounded : Icons.favorite_border_rounded, s.likes > 0 && !item.likesHidden ? compactCount(s.likes) : '', '${s.liked ? 'Beğeniyi kaldır' : 'Beğen'}${item.likesHidden ? '' : ', ${s.likes} beğeni'}', a.like, color: s.liked ? Palet.live : Colors.white),
                    act(item.commentsOpen ? Icons.mode_comment_outlined : Icons.comments_disabled_outlined, s.comments > 0 ? compactCount(s.comments) : '', item.commentsOpen ? 'Yorumlar, ${s.comments}' : 'Yorumlar kapalı', () => showComments(context, item)),
                    act(Icons.send_outlined, '', 'Gönder', a.share),
                    act(s.saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded, '', s.saved ? 'Kaydedilenlerden çıkar' : 'Kaydet', a.save),
                    act(Icons.more_horiz_rounded, '', 'Diğer seçenekler', a.menu),
                  ]),
                ]),
              )),
              if (_failed || waiting) const SizedBox(height: 22) else VideoSeekBar(c, inset: 16, onDrag: (v) => setState(() => _seeking = v)),
            ]),
          ),
        ),
      ),
    ]);
  }
}
