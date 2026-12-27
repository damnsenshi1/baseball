import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:video_player/video_player.dart';
import 'package:audioplayers/audioplayers.dart';
import '../../core/localization/app_localizations.dart';
import '../../providers/app_settings_provider.dart';
import '../../core/qa/qa_diagnostics.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../feed/data/posts_repository.dart';
import '../../core/media/post_media_view.dart';
import '../../core/location/location_picker.dart';
import '../../core/music/music_picker.dart';
import '../../core/music/music_service.dart';
import '../../core/social/mention_text_field.dart';
import '../../core/social/sport_suggestion.dart';
import '../../core/social/people_picker.dart';
import '../../core/social/collection_picker.dart';
import '../../core/media/local_video_controller.dart';
import '../../core/media/xfile_upload.dart';
import '../v23/v23_social_repository.dart';
import '../shared/models/sport_category.dart';

import '../../core/design/states.dart';
import '../../core/design/tokens.dart';
import '../feed/models/feed_item.dart';
import '../feed/providers/feed_providers.dart';
import '../social/providers/interaction_providers.dart';
import '../social/data/social_repository.dart';

/// Modül 9 — Instagram tarzı dikey kaydırmalı Reels ekranı.
/// Video URL'leri video_player ile oynatılır, görseller tam ekran gösterilir.

bool _isVideoUrl(String url) {
  final u = url.toLowerCase().split('?').first;
  return u.endsWith('.mp4') ||
      u.endsWith('.webm') ||
      u.endsWith('.mov') ||
      u.endsWith('.m3u8') ||
      u.endsWith('.m4v');
}
class ReelsScreen extends ConsumerStatefulWidget {
  const ReelsScreen({super.key});

  @override
  ConsumerState<ReelsScreen> createState() => _ReelsScreenState();
}

class _ReelsScreenState extends ConsumerState<ReelsScreen> {
  int _activeIndex = 0;

  @override
  Widget build(BuildContext context) {
    final feed = ref.watch(feedItemsProvider);

    return Scaffold(
      backgroundColor: Colors.black,
      body: feed.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: Colors.white),
        ),
        error: (e, _) => ErrorState(
          message: 'Reels yüklenemedi.',
          onRetry: () => ref.invalidate(feedItemsProvider),
        ),
        data: (items) {
          final reels = items
              .where((i) => i.imageUrl.isNotEmpty &&
                  (i.type == FeedItemType.video || _isVideoUrl(i.imageUrl)))
              .toList();
          if (reels.isEmpty) {
            return const EmptyState(
              icon: Icons.movie_outlined,
              title: 'Henüz reels yok',
              message: 'Video paylaşımları burada görünür.',
            );
          }
          return SafeArea(
            child: Stack(
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: AspectRatio(
                      aspectRatio: 9 / 16,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: PageView.builder(
                          scrollDirection: Axis.vertical,
                          allowImplicitScrolling: false,
                          itemCount: reels.length,
                          onPageChanged: (i) => setState(() => _activeIndex = i),
                          itemBuilder: (_, i) => _ReelPage(key: ValueKey(reels[i].id), item: reels[i], active: i == _activeIndex),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: AppTokens.s12,
                  right: AppTokens.s12,
                  child: Material(
                    color: Colors.black54,
                    shape: const CircleBorder(),
                    child: IconButton(
                      tooltip: 'Kapat',
                      onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
                      icon: const Icon(Icons.close, color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ReelPage extends ConsumerStatefulWidget {
  const _ReelPage({super.key, required this.item, required this.active});

  final FeedItem item;
  final bool active;

  @override
  ConsumerState<_ReelPage> createState() => _ReelPageState();
}

class _ReelPageState extends ConsumerState<_ReelPage> {
  bool _muted = true;
  late bool _liked;
  late int _likeCount;
  bool _likeBusy = false;
  bool _showLikeBurst = false;
  final AudioPlayer _music = AudioPlayer();
  Duration _videoPosition = Duration.zero;
  bool _videoPlaying = false;
  bool _audioStarted = false;
  bool _aligningAudio = false;

  FeedItem get item => widget.item;

  @override
  void initState() {
    super.initState();
    _liked = item.isLikedByMe;
    _likeCount = item.likeCount;
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncMusic(restart: true));
  }

  @override
  void didUpdateWidget(covariant _ReelPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) {
      _liked = item.isLikedByMe;
      _likeCount = item.likeCount;
      _likeBusy = false;
      _showLikeBurst = false;
    }
    if (oldWidget.active != widget.active || oldWidget.item.id != widget.item.id || oldWidget.item.audioUrl != widget.item.audioUrl) {
      _syncMusic(restart: true);
    }
  }

  Future<void> _toggleLike({bool forceLike = false}) async {
    if (_likeBusy) return;
    final before = _liked;
    if (forceLike && before) {
      _flashLike();
      return;
    }
    setState(() {
      _likeBusy = true;
      _liked = forceLike ? true : !before;
      _likeCount = (_likeCount + (_liked ? 1 : -1)).clamp(0, 1 << 30).toInt();
    });
    if (_liked) _flashLike();
    try {
      await ref.read(postsRepositoryProvider).toggleLike(item.id, before);
      ref.invalidate(feedItemsProvider);
      ref.invalidate(myLikedPostsProvider);
    } catch (_) {
      if (mounted) {
        setState(() {
          _liked = before;
          _likeCount = item.likeCount;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Beğeni şu anda kaydedilemedi.')),
        );
      }
    } finally {
      if (mounted) setState(() => _likeBusy = false);
    }
  }

  void _flashLike() {
    if (!mounted) return;
    setState(() => _showLikeBurst = true);
    Future<void>.delayed(const Duration(milliseconds: 620), () {
      if (mounted) setState(() => _showLikeBurst = false);
    });
  }

  Future<void> _syncMusic({bool restart = false}) async {
    try {
      final url = item.audioUrl.trim();
      if (!widget.active || _muted || url.isEmpty || (ref.read(appSettingsProvider).dataSaver && !_videoPlaying)) {
        await _music.stop();
        _audioStarted = false;
        return;
      }
      if (restart || !_audioStarted) {
        await _music.stop();
        final source = url.startsWith('asset://') ? AssetSource(url.substring('asset://'.length)) : UrlSource(url);
        await _music.setReleaseMode(ReleaseMode.loop);
        await _music.play(source);
        _audioStarted = true;
        if (_videoPosition > Duration.zero) {
          await _music.seek(_videoPosition);
        }
        if (!_videoPlaying) {
          await _music.pause();
        }
      } else {
        await _alignMusic(_videoPosition, _videoPlaying, force: true);
      }
    } catch (e) {
      _audioStarted = false;
      QaDiagnostics.record(e, kind: 'reel_audio', context: 'Reels Viewer');
    }
  }

  Future<void> _alignMusic(Duration position, bool playing, {bool force = false}) async {
    _videoPosition = position;
    _videoPlaying = playing;
    final url = item.audioUrl.trim();
    if (!widget.active || _muted || url.isEmpty) {
      return;
    }
    if (ref.read(appSettingsProvider).dataSaver && !playing) {
      return;
    }
    if (!_audioStarted) {
      await _syncMusic(restart: true);
      return;
    }
    if (_aligningAudio) {
      return;
    }
    _aligningAudio = true;
    try {
      final audioPosition = await _music.getCurrentPosition();
      final drift = audioPosition == null ? 999999 : (audioPosition.inMilliseconds - position.inMilliseconds).abs();
      if (force || drift > 420) {
        await _music.seek(position);
      }
      final state = _music.state;
      if (playing && state != PlayerState.playing) {
        await _music.resume();
      } else if (!playing && state == PlayerState.playing) {
        await _music.pause();
      }
    } catch (e) {
      QaDiagnostics.record(e, kind: 'reel_audio_sync', context: 'Reels Viewer');
    } finally {
      _aligningAudio = false;
    }
  }

  @override
  void dispose() {
    _music.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    QaDiagnostics.markArea('Reels Viewer');
    final saved = ref.watch(postBookmarksProvider).contains(item.id);
    final dataSaver = ref.watch(appSettingsProvider.select((s) => s.dataSaver));

    return Stack(
      fit: StackFit.expand,
      children: [
        if (item.imageUrl.isNotEmpty && _isVideoUrl(item.imageUrl))
          _ReelVideo(
            key: ValueKey('${item.id}:${item.imageUrl}'),
            url: item.imageUrl,
            muted: _muted || item.audioUrl.isNotEmpty,
            active: widget.active,
            dataSaver: dataSaver,
            onDoubleTap: () => _toggleLike(forceLike: true),
            onPlaybackChanged: (position, playing, force) => _alignMusic(position, playing, force: force),
          )
        else if (item.imageUrl.isNotEmpty)
          Image.network(
            item.imageUrl,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const _ReelFallback(),
          )
        else
          const _ReelFallback(),
        Positioned.fill(
          child: IgnorePointer(
            child: Center(
              child: AnimatedScale(
                scale: _showLikeBurst ? 1 : .55,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutBack,
                child: AnimatedOpacity(
                  opacity: _showLikeBurst ? 1 : 0,
                  duration: const Duration(milliseconds: 140),
                  child: const Icon(
                    Icons.favorite_rounded,
                    color: Colors.white,
                    size: 92,
                    shadows: [Shadow(color: Colors.black54, blurRadius: 18)],
                  ),
                ),
              ),
            ),
          ),
        ),
        // Alt gradient + içerik
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.center,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.75),
                ],
              ),
            ),
          )),
        ),
        Positioned(
          top: AppTokens.s16,
          left: AppTokens.s16,
          child: Material(
            color: Colors.black54,
            shape: const CircleBorder(),
            child: IconButton(
              tooltip: _muted ? 'Sesi aç' : 'Sesi kapat',
              onPressed: () { setState(() => _muted = !_muted); _syncMusic(); },
              icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: Colors.white),
            ),
          ),
        ),
        Positioned(
          left: AppTokens.s16,
          right: 80,
          bottom: AppTokens.s24,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                onTap: item.userId.isEmpty
                    ? null
                    : () => context.push('/user/${item.userId}'),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 16,
                      backgroundImage: item.authorAvatarUrl.isNotEmpty
                          ? NetworkImage(item.authorAvatarUrl)
                          : null,
                      child: item.authorAvatarUrl.isEmpty
                          ? Text(item.author.isEmpty
                              ? '?'
                              : item.author[0].toUpperCase())
                          : null,
                    ),
                    const SizedBox(width: AppTokens.s8),
                    Flexible(
                      child: Text(
                        item.author,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTokens.s8),
              Text(
                item.body.isEmpty ? item.title : item.body,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white),
              ),
              if (item.tags.isNotEmpty) ...[
                const SizedBox(height: AppTokens.s8),
                Wrap(
                  spacing: AppTokens.s8,
                  children: [
                    for (final t in item.tags.take(3))
                      Text('#$t',
                          style: const TextStyle(
                              color: Colors.white70,
                              fontWeight: FontWeight.w600)),
                  ],
                ),
              ],
              if (item.locationLabel.isNotEmpty) ...[
                const SizedBox(height: 8),
                Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.location_on_rounded, size: 15, color: Colors.white70), const SizedBox(width: 4), Flexible(child: Text(item.locationLabel, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis))]),
              ],
              if (item.audioTitle.isNotEmpty) ...[
                const SizedBox(height: 7),
                Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.music_note_rounded, size: 15, color: Colors.white70), const SizedBox(width: 4), Flexible(child: Text('${item.audioTitle}${item.audioArtist.isEmpty ? '' : ' • ${item.audioArtist}'}', style: const TextStyle(color: Colors.white70), overflow: TextOverflow.ellipsis))]),
              ],
            ],
          ),
        ),
        Positioned(
          right: AppTokens.s8,
          bottom: AppTokens.s24,
          child: Column(
            children: [
              _ReelAction(
                icon: _liked ? Icons.favorite : Icons.favorite_border,
                color: _liked ? Colors.redAccent : Colors.white,
                label: '$_likeCount',
                onTap: _likeBusy ? () {} : () => _toggleLike(),
              ),
              _ReelAction(
                icon: Icons.mode_comment_outlined,
                label: '${item.commentCount}',
                onTap: () => context.push('/post/${item.id}'),
              ),
              _ReelAction(
                icon: Icons.share_outlined,
                label: 'Paylaş',
                onTap: () async {
                  final link = kIsWeb
                      ? '${Uri.base.origin}/#/post/${item.id}'
                      : 'baseball://post/${item.id}';
                  final caption = item.body.trim().isEmpty ? item.title.trim() : item.body.trim();
                  final text = [
                    if (item.author.trim().isNotEmpty) '${item.author} • BASEBALL',
                    if (caption.isNotEmpty) caption,
                    link,
                  ].join('\n');
                  try {
                    await Share.share(text, subject: 'BASEBALL Reels');
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Paylaşım menüsü açılamadı.')),
                      );
                    }
                  }
                },
              ),
              _ReelAction(
                icon: saved ? Icons.bookmark : Icons.bookmark_border,
                label: saved ? 'Kaydedildi' : 'Kaydet',
                onTap: () async {
                  ref.read(postBookmarksProvider.notifier).toggle(item.id);
                  if (saved || !context.mounted) {
                    return;
                  }
                  try {
                    final picked = await pickCollection(context, ref);
                    if (picked == null || !context.mounted) {
                      return;
                    }
                    await ref.read(v23SocialRepositoryProvider).addUniversalCollectionItem(
                      collectionId: picked['id'].toString(),
                      itemType: 'reel',
                      sourceId: item.id,
                      metadata: {
                        'title': item.body.isEmpty ? item.title : item.body,
                        'author': item.author,
                        'media_url': item.imageUrl,
                      },
                    );
                    ref.invalidate(collectionsProvider);
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${picked['name']} koleksiyonuna eklendi.')));
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Koleksiyona eklenemedi: $e')));
                    }
                  }
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReelAction extends StatelessWidget {
  const _ReelAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = Colors.white,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.s16),
      child: InkWell(
        onTap: onTap,
        child: Column(
          children: [
            Icon(icon, color: color, size: 30),
            const SizedBox(height: 2),
            Text(label,
                style:
                    const TextStyle(color: Colors.white, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

class _ReelVideo extends StatefulWidget {
  const _ReelVideo({
    super.key,
    required this.url,
    required this.muted,
    required this.active,
    required this.dataSaver,
    required this.onDoubleTap,
    required this.onPlaybackChanged,
  });

  final String url;
  final bool muted;
  final bool active;
  final bool dataSaver;
  final VoidCallback onDoubleTap;
  final void Function(Duration position, bool playing, bool force) onPlaybackChanged;

  @override
  State<_ReelVideo> createState() => _ReelVideoState();
}

class _ReelVideoState extends State<_ReelVideo> {
  VideoPlayerController? _controller;
  bool _ready = false;
  bool _failed = false;
  bool _pausedByUser = false;
  bool _showState = false;
  bool _initializing = false;
  int _lastProgressReportMs = -1000;

  @override
  void initState() {
    super.initState();
    if (widget.active && !widget.dataSaver) {
      _ensureInitialized();
    }
  }

  Future<void> _ensureInitialized() async {
    if (_controller != null || _initializing || !mounted) {
      return;
    }
    _initializing = true;
    final controller = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    _controller = controller;
    try {
      await controller.setLooping(true);
      await controller.initialize().timeout(const Duration(seconds: 12));
      if (!mounted || _controller != controller) {
        return;
      }
      await controller.setVolume(widget.muted ? 0 : 1);
      controller.addListener(_reportProgress);
      if (widget.active && !_pausedByUser) {
        await controller.play();
      }
      if (mounted) setState(() { _ready = true; _failed = false; });
      widget.onPlaybackChanged(controller.value.position, controller.value.isPlaying, true);
    } catch (e) {
      QaDiagnostics.record(e, kind: 'reel_video_init', context: widget.url);
      if (mounted) {
        setState(() => _failed = true);
      }
    } finally {
      _initializing = false;
    }
  }

  void _reportProgress() {
    final controller = _controller;
    if (!_ready || !mounted || controller == null) {
      return;
    }
    final value = controller.value;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastProgressReportMs < 900) {
      return;
    }
    _lastProgressReportMs = now;
    widget.onPlaybackChanged(value.position, value.isPlaying, false);
  }

  @override
  void didUpdateWidget(covariant _ReelVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _disposeController();
      _failed = false;
      _ready = false;
      if (widget.active && !widget.dataSaver) {
        _ensureInitialized();
      }
      return;
    }
    final controller = _controller;
    if (oldWidget.active != widget.active) {
      if (widget.active) {
        if (controller == null) {
          if (!widget.dataSaver) _ensureInitialized();
        } else if (_ready && !_pausedByUser) {
          if (!widget.dataSaver) {
            controller.play();
            widget.onPlaybackChanged(controller.value.position, controller.value.isPlaying, true);
          }
        }
      } else if (_ready && controller != null) {
        controller.pause();
        widget.onPlaybackChanged(controller.value.position, false, true);
      }
    }
    if (oldWidget.dataSaver && !widget.dataSaver && widget.active && controller == null) {
      _ensureInitialized();
    }
    if (oldWidget.muted != widget.muted && _ready && controller != null) {
      controller.setVolume(widget.muted ? 0 : 1);
    }
  }

  Future<void> _toggle() async {
    final controller = _controller;
    if (!_ready || controller == null) {
      return;
    }
    final wasPlaying = controller.value.isPlaying;
    _pausedByUser = wasPlaying;
    if (mounted) {
      setState(() => _showState = true);
    }
    if (wasPlaying) {
      await controller.pause();
    } else {
      _pausedByUser = false;
      if (widget.active) {
        await controller.play();
      }
    }
    widget.onPlaybackChanged(controller.value.position, controller.value.isPlaying, true);
    await Future<void>.delayed(const Duration(milliseconds: 420));
    if (mounted) {
      setState(() => _showState = false);
    }
  }

  Future<void> _seek(double value) async {
    final controller = _controller;
    if (!_ready || controller == null) {
      return;
    }
    final total = controller.value.duration.inMilliseconds;
    if (total <= 0) {
      return;
    }
    final target = Duration(milliseconds: (total * value.clamp(0.0, 1.0)).round());
    await controller.seekTo(target);
    widget.onPlaybackChanged(target, controller.value.isPlaying, true);
  }

  String _clock(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _disposeController() {
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      controller.removeListener(_reportProgress);
      controller.dispose();
    }
  }

  @override
  void dispose() {
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return const _ReelFallback();
    }
    final controller = _controller;
    if (!_ready || controller == null) {
      return ColoredBox(
        color: Colors.black,
        child: Center(
          child: widget.dataSaver && widget.active && !_initializing
              ? FilledButton.tonalIcon(
                  onPressed: _ensureInitialized,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Videoyu oynat'),
                )
              : widget.active || _initializing
                  ? const CircularProgressIndicator(color: Colors.white54)
                  : const Icon(Icons.play_circle_outline_rounded, color: Colors.white30, size: 46),
        ),
      );
    }
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _toggle,
            onDoubleTap: widget.onDoubleTap,
            child: FittedBox(
              fit: BoxFit.cover,
              clipBehavior: Clip.hardEdge,
              child: SizedBox(
                width: controller.value.size.width,
                height: controller.value.size.height,
                child: VideoPlayer(controller),
              ),
            ),
          ),
          IgnorePointer(
            child: Center(
              child: AnimatedOpacity(
                opacity: _showState || !controller.value.isPlaying ? 1 : 0,
                duration: const Duration(milliseconds: 120),
                child: Container(
                  width: 70,
                  height: 70,
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(40)),
                  child: Icon(controller.value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 40),
                ),
              ),
            ),
          ),
          Positioned(
            left: 8,
            right: 8,
            bottom: 2,
            child: ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: controller,
              builder: (_, value, __) {
                final total = value.duration.inMilliseconds;
                final fraction = total <= 0 ? 0.0 : (value.position.inMilliseconds / total).clamp(0.0, 1.0).toDouble();
                return DecoratedBox(
                  decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(18)),
                  child: Row(
                    children: [
                      const SizedBox(width: 8),
                      Text(_clock(value.position), style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w700)),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(trackHeight: 2, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5), overlayShape: const RoundSliderOverlayShape(overlayRadius: 10)),
                          child: Slider(value: fraction, onChanged: _seek),
                        ),
                      ),
                      Text(_clock(value.duration), style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w700)),
                      const SizedBox(width: 8),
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

class _ReelFallback extends StatelessWidget {
  const _ReelFallback();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [scheme.primary, Colors.black],
        ),
      ),
      child: const Center(
        child: Icon(Icons.sports_baseball, color: Colors.white54, size: 72),
      ),
    );
  }
}

class ReelComposerScreen extends ConsumerStatefulWidget {
  const ReelComposerScreen({super.key, this.initialDraft});

  final Map<String, dynamic>? initialDraft;

  @override
  ConsumerState<ReelComposerScreen> createState() => _ReelComposerState();
}

class _ReelComposerState extends ConsumerState<ReelComposerScreen> {
  static const int _maxVideoBytes = 95 * 1024 * 1024;
  static const int _webVideoBytes = 48 * 1024 * 1024;
  int get _platformVideoLimit => kIsWeb ? _webVideoBytes : _maxVideoBytes;
  XFile? _file;
  int _fileSizeBytes = 0;
  String _draftMediaUrl = '';
  String _draftId = '';
  String _busyLabel = '';
  String _draftMediaNotice = '';
  final _caption = TextEditingController();
  SportCategory _sport = SportCategory.all;
  String _visibility = 'public';
  bool _allowComments = true;
  bool _busy = false;
  String _location = '';
  MusicTrack? _music;
  DateTime? _scheduledFor;
  final List<Map<String, dynamic>> _collaborators = [];

  bool get _dirty => _file != null || _draftMediaUrl.isNotEmpty || _caption.text.trim().isNotEmpty || _sport != SportCategory.all || _visibility != 'public' || !_allowComments || _location.isNotEmpty || _music != null || _scheduledFor != null || _collaborators.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final draft = widget.initialDraft;
    if (draft == null) {
      return;
    }
    _draftId = (draft['id'] ?? '').toString();
    final rawPayload = draft['payload'];
    final payload = rawPayload is Map ? Map<String, dynamic>.from(rawPayload) : <String, dynamic>{};
    _caption.text = (payload['caption'] ?? '').toString();
    _sport = SportCategoryX.fromDb((payload['sport'] ?? '').toString());
    _visibility = (payload['visibility'] ?? 'public').toString();
    _allowComments = payload['allow_comments'] != false;
    _location = (payload['location'] ?? '').toString();
    _draftMediaUrl = (payload['media_url'] ?? '').toString();
    _fileSizeBytes = (payload['media_size_bytes'] as num?)?.toInt() ?? 0;
    final savedMediaState = (payload['media_state'] ?? '').toString();
    final savedMediaError = (payload['media_error'] ?? '').toString();
    if (_draftMediaUrl.isEmpty && savedMediaState == 'local_pending') {
      _draftMediaNotice = kIsWeb
          ? 'Taslak ayarları kurtarıldı. Chrome güvenliği nedeniyle videoyu yeniden seç.'
          : (savedMediaError.isEmpty ? 'Taslak videosu yeniden seçilmeyi bekliyor.' : savedMediaError);
    }
    final localPath = (payload['local_path'] ?? '').toString();
    final localName = (payload['local_file_name'] ?? 'draft.mp4').toString();
    if (!kIsWeb && localPath.isNotEmpty && _draftMediaUrl.isEmpty) {
      _file = XFile(localPath, name: localName);
    }
    final musicUrl = (payload['music_url'] ?? '').toString();
    if (musicUrl.isNotEmpty) {
      _music = MusicTrack(
        id: 'draft',
        title: (payload['music_title'] ?? 'Taslak sesi').toString(),
        artist: (payload['music_artist'] ?? '').toString(),
        audioUrl: musicUrl,
      );
    }
    final collabs = payload['collaborators'];
    if (collabs is List) {
      for (final raw in collabs) {
        if (raw is Map) {
          _collaborators.add(Map<String, dynamic>.from(raw));
        }
      }
    }
    _scheduledFor = DateTime.tryParse((draft['scheduled_for'] ?? '').toString())?.toLocal();
  }

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final f = await ImagePicker().pickVideo(source: ImageSource.gallery, maxDuration: const Duration(minutes: 5));
    if (f == null) {
      return;
    }
    final size = await f.length();
    if (!mounted) {
      return;
    }
    if (size > _platformVideoLimit) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Video çok büyük (${_formatBytes(size)}). ${kIsWeb ? 'Chrome' : 'Android'} için en fazla ${_formatBytes(_platformVideoLimit)} video seç.')));
      return;
    }
    setState(() {
      _file = f;
      _fileSizeBytes = size;
      _draftMediaUrl = '';
      _draftMediaNotice = '';
    });
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) {
      return '0 MB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Map<String, dynamic> _draftPayload({String? mediaUrl, String? mediaError}) => {
    'caption': _caption.text.trim(),
    'sport': _sport.dbValue,
    'visibility': _visibility,
    'allow_comments': _allowComments,
    'location': _location,
    'music_title': _music?.title ?? '',
    'music_artist': _music?.artist ?? '',
    'music_url': _music?.audioUrl ?? '',
    'media_url': mediaUrl ?? _draftMediaUrl,
    'local_file_name': _file?.name ?? (widget.initialDraft?['payload'] is Map ? ((widget.initialDraft!['payload'] as Map)['local_file_name'] ?? '').toString() : ''),
    'local_path': _file?.path ?? '',
    'media_size_bytes': _fileSizeBytes,
    'media_state': (mediaUrl ?? _draftMediaUrl).isNotEmpty ? 'ready' : (_file != null ? 'local_pending' : 'none'),
    if (mediaError != null && mediaError.isNotEmpty) 'media_error': mediaError,
    'collaborators': _collaborators.map((e) => {'id': e['id'], 'username': e['username']}).toList(),
  };

  Future<void> _pickLocation() async {
    final place = await showLocationPicker(context, initialQuery: _location);
    if (place != null && mounted) {
      setState(() => _location = place.label);
    }
  }

  Future<void> _pickMusic() async {
    final track = await showMusicPicker(context);
    if (track != null && mounted) {
      setState(() => _music = track);
    }
  }

  Future<void> _pickSchedule() async {
    final now = DateTime.now();
    final day = await showDatePicker(context: context, firstDate: now, lastDate: now.add(const Duration(days: 180)), initialDate: _scheduledFor ?? now);
    if (day == null || !mounted) {
      return;
    }
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_scheduledFor ?? now.add(const Duration(minutes: 10))));
    if (time == null || !mounted) {
      return;
    }
    setState(() => _scheduledFor = DateTime(day.year, day.month, day.day, time.hour, time.minute));
  }

  Future<void> _addCollaborator() async {
    QaDiagnostics.markArea('Reels Collab Picker');
    final chosen = await showPeoplePicker(context, ref, title: 'Ortak içerik üreticisi');
    if (chosen != null && mounted && !_collaborators.any((x) => x['id'] == chosen['id'])) {
      setState(() => _collaborators.add(chosen));
    }
  }

  Future<bool> _saveDraft() async {
    if (_busy) {
      return false;
    }
    setState(() { _busy = true; _busyLabel = 'Taslak kaydediliyor…'; });
    final repo = ref.read(v23SocialRepositoryProvider);
    String mediaUrl = _draftMediaUrl;
    String mediaError = '';
    try {
      // Önce metaveriyi yazarız. Medya upload'u patlasa bile taslak kaybolmaz.
      _draftId = await repo.saveDraft(
        id: _draftId,
        kind: 'reel',
        payload: _draftPayload(mediaUrl: mediaUrl),
        scheduledFor: _scheduledFor,
      );
      if (_file != null && mediaUrl.isEmpty) {
        setState(() => _busyLabel = 'Video taslağa yükleniyor…');
        try {
          final size = _fileSizeBytes > 0 ? _fileSizeBytes : await _file!.length();
          if (size > _platformVideoLimit) throw StateError('Video ${_formatBytes(size)}; ${kIsWeb ? 'Chrome' : 'Android'} limiti ${_formatBytes(_platformVideoLimit)}.');
          if (kIsWeb && size > 32 * 1024 * 1024) {
            throw StateError('Web taslağında 32 MB üzeri video arka planda yüklenmez; taslak metaverisi kaydedildi.');
          }
          final ext = _file!.name.contains('.') ? _file!.name.split('.').last.toLowerCase() : 'mp4';
          mediaUrl = await uploadXFileToStorage(
            file:_file!,
            bucket:'post-media',
            folder:'${Supabase.instance.client.auth.currentUser?.id ?? ''}/drafts',
            extension:ext,
            maxBytes:kIsWeb?32*1024*1024:_platformVideoLimit,
          ).timeout(const Duration(seconds:120));
          _draftMediaUrl = mediaUrl;
        } catch (e) {
          mediaError = _friendlyUploadError(e);
        }
        await repo.saveDraft(
          id: _draftId,
          kind: 'reel',
          payload: _draftPayload(mediaUrl: mediaUrl, mediaError: mediaError),
          scheduledFor: _scheduledFor,
        );
        if (mounted && mediaError.isNotEmpty) {
          setState(() => _draftMediaNotice = mediaError);
        }
      }
      ref.invalidate(draftsProvider);
      if (!mounted) {
        return true;
      }
      final message = mediaError.isEmpty
          ? 'Reels taslağı kaydedildi.'
          : 'Taslak kaydedildi; video buluta yüklenemedi. Düzenleme bilgilerin korunuyor.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      return true;
    } catch (e, st) {
      QaDiagnostics.record(e, stack: st, kind: 'reel_draft_save', context: 'Reels Composer');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Taslak kaydedilemedi: ${_friendlyUploadError(e)}')));
      }
      return false;
    } finally {
      if (mounted) setState(() { _busy = false; _busyLabel = ''; });
    }
  }

  Future<bool> _requestExit() async {
    if (_busy || !_dirty) {
      return !_busy;
    }
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Reels düzenlemesinden çık?', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            const Text('Videon ve ayarların kaybolmadan önce taslağa kaydedilebilir.'),
            const SizedBox(height: 16),
            FilledButton.icon(onPressed: () => Navigator.pop(sheet, 'draft'), icon: const Icon(Icons.save_outlined), label: const Text('Taslağa kaydet')),
            const SizedBox(height: 8),
            OutlinedButton.icon(onPressed: () => Navigator.pop(sheet, 'discard'), icon: const Icon(Icons.delete_outline), label: const Text('Sil ve çık')),
            TextButton(onPressed: () => Navigator.pop(sheet, 'continue'), child: const Text('Düzenlemeye devam et')),
          ]),
        ),
      ),
    );
    if (!mounted || action == null || action == 'continue') {
      return false;
    }
    if (action == 'draft') {
      final saved = await _saveDraft();
      if (!saved) {
        return false;
      }
    }
    return true;
  }

  Future<void> _publish() async {
    if ((_file == null && _draftMediaUrl.isEmpty) || _busy) {
      return;
    }
    setState(() { _busy = true; _busyLabel = 'Video hazırlanıyor…'; });
    try {
      var ext = 'mp4';
      var mediaUrl = _draftMediaUrl;
      if (_file != null) {
        final size = _fileSizeBytes > 0 ? _fileSizeBytes : await _file!.length();
        if (size > _platformVideoLimit) throw StateError('Video ${_formatBytes(size)}; ${kIsWeb ? 'Chrome' : 'Android'} için en fazla ${_formatBytes(_platformVideoLimit)} yüklenebilir.');
        ext = _file!.name.contains('.') ? _file!.name.split('.').last.toLowerCase() : 'mp4';
        if (mounted) {
          setState(() => _busyLabel = kIsWeb ? 'Video yükleniyor…' : 'Video telefondan yükleniyor…');
        }
        // Native builds stream the file from disk instead of allocating the
        // whole Reel as Uint8List. This removes the Android publish freeze/OOM
        // path while web keeps the browser-compatible binary upload.
        mediaUrl = await uploadXFileToStorage(
          file: _file!,
          bucket: 'post-media',
          folder: Supabase.instance.client.auth.currentUser?.id ?? '',
          extension: ext,
          maxBytes: _platformVideoLimit,
        ).timeout(const Duration(seconds: 120));
      }
      if (mounted) {
        setState(() => _busyLabel = 'Reels yayınlanıyor…');
      }
      await ref.read(postsRepositoryProvider).createPost(
        content: _caption.text.trim().isEmpty ? 'Reels paylaşımı' : _caption.text.trim(),
        sport: _sport,
        mediaBytes: null,
        mediaExtension: ext,
        existingMediaUrl: mediaUrl,
        mediaType: 'video',
        topic: 'Reels',
        visibility: _visibility,
        allowComments: _allowComments,
        locationLabel: _location,
        audioUrl: _music?.audioUrl ?? '',
        audioTitle: _music?.title ?? '',
        audioArtist: _music?.artist ?? '',
        scheduledFor: _scheduledFor,
        collaboratorUserIds: _collaborators.map((e) => e['id'].toString()).toList(),
      ).timeout(const Duration(seconds: 120));
      ref.invalidate(feedItemsProvider);
      ref.invalidate(myPostsProvider);
      ref.invalidate(profileStatsProvider);
      if (_draftId.isNotEmpty) {
        try { await ref.read(v23SocialRepositoryProvider).deleteDraft(_draftId); } catch (_) {}
        ref.invalidate(draftsProvider);
      }
      if (!mounted) {
        return;
      }
      final scheduled = _scheduledFor != null && _scheduledFor!.isAfter(DateTime.now());
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(scheduled ? 'Reels zamanlandı.' : 'Reels yayınlandı.')));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_friendlyUploadError(e))));
      }
    } finally {
      if (mounted) setState(() { _busy = false; _busyLabel = ''; });
    }
  }

  String _friendlyUploadError(Object e) {
    final v=e.toString().toLowerCase();
    if(v.contains('413')||v.contains('payload too large')||v.contains('maximum allowed size')) {
      return 'Video depolama limitini aşıyor. FINAL backend SQL dosyasındaki post-media limitini uygula veya daha küçük bir video seç.';
    }
    if(v.contains('mime')||v.contains('415')) {
      return 'Video biçimi depolama tarafından reddedildi. Storage MIME ayarlarını ve post-media bucket yapılandırmasını kontrol et.';
    }
    if(v.contains('row-level')||v.contains('policy')) {
      return 'Yükleme yetkisi engellendi. Storage/RLS izinlerini kontrol et.';
    }
    if(v.contains('timeout')) {
      return 'Yükleme zaman aşımına uğradı. Bağlantını kontrol edip tekrar dene.';
    }
    return 'Reels yüklenemedi: $e';
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return PopScope(
      canPop: !_dirty && !_busy,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) {
          return;
        }
        final leave = await _requestExit();
        if (leave && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
      appBar: AppBar(
        title: Text(l.t('new_reel'), style: const TextStyle(fontWeight: FontWeight.w900)),
        actions: [TextButton.icon(onPressed: _busy ? null : () { _saveDraft(); }, icon: const Icon(Icons.save_outlined), label: const Text('Taslak'))],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              LayoutBuilder(builder: (context, c) {
                final wide = c.maxWidth > 780;
                final preview = AspectRatio(
                  aspectRatio: 9 / 16,
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(30)),
                    child: _file != null
                        ? _LocalVideoPreview(file: _file!, onChange: _busy ? null : _pick)
                        : _draftMediaUrl.isNotEmpty
                            ? Stack(fit:StackFit.expand,children:[PostMediaView(url:_draftMediaUrl,mediaType:'video'),Positioned(right:10,top:10,child:FilledButton.tonalIcon(onPressed:_busy?null:_pick,icon:const Icon(Icons.video_library_rounded),label:const Text('Değiştir')))])
                            : Center(child: Padding(
                                padding: const EdgeInsets.all(18),
                                child: Column(mainAxisSize: MainAxisSize.min, children: [
                                  const Icon(Icons.movie_creation_outlined, size: 58, color: Colors.white54),
                                  if(_draftMediaNotice.isNotEmpty)...[
                                    const SizedBox(height:12),
                                    Text(_draftMediaNotice,textAlign:TextAlign.center,style:const TextStyle(color:Colors.orangeAccent,fontSize:12,fontWeight:FontWeight.w700)),
                                  ],
                                  const SizedBox(height: 16),
                                  FilledButton.icon(onPressed: _busy ? null : _pick, icon: const Icon(Icons.video_library_rounded), label: Text(l.t('choose_video'))),
                                  const SizedBox(height: 10),
                                  Text('MP4 • MOV • WebM  |  maksimum 5 dk • ${_formatBytes(_platformVideoLimit)}', textAlign:TextAlign.center, style: const TextStyle(color: Colors.white54)),
                                ]),
                              )),
                  ),
                );
                final form = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('Yayın ayarları', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
                  const SizedBox(height: 12),
                  MentionTextField(controller: _caption, maxLines: 5, maxLength: 2000, hintText: '@kullanıcı yazınca arama açılır  #etiket', onChanged:(_){if(mounted)setState((){});}, decoration: InputDecoration(labelText: l.t('caption'), hintText: '@kullanıcı yazınca arama açılır  #etiket')),
                  const SizedBox(height: 10),
                  if(_sport==SportCategory.all&&suggestSportFromText(_caption.text)!=null)Align(alignment:Alignment.centerLeft,child:ActionChip(avatar:const Icon(Icons.auto_awesome_rounded,size:17),label:Text('Önerilen spor: ${suggestSportFromText(_caption.text)!.title}'),onPressed:()=>setState(()=>_sport=suggestSportFromText(_caption.text)!))),
                  const SizedBox(height:6),
                  DropdownButtonFormField<SportCategory>(initialValue: _sport, items: [const DropdownMenuItem(value: SportCategory.all, child: Text('Spor seçme')), for (final x in SportCategory.values.where((e) => e != SportCategory.all)) DropdownMenuItem(value: x, child: Text(x.title))], onChanged: _busy ? null : (v) => setState(() => _sport = v ?? _sport), decoration: InputDecoration(labelText: l.t('sport'), prefixIcon: const Icon(Icons.sports_rounded))),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(initialValue: _visibility, items: [DropdownMenuItem(value: 'public', child: Text(l.t('everyone'))), DropdownMenuItem(value: 'followers', child: Text(l.t('followers'))), DropdownMenuItem(value: 'close_friends', child: Text(l.t('close_friends'))), const DropdownMenuItem(value: 'only_me', child: Text('Sadece ben'))], onChanged: _busy ? null : (v) => setState(() => _visibility = v ?? 'public'), decoration: InputDecoration(labelText: l.t('visibility'), prefixIcon: const Icon(Icons.visibility_outlined))),
                  const SizedBox(height: 10),
                  _ComposerTile(icon: Icons.location_on_outlined, title: _location.isEmpty ? 'Konum ekle' : _location, subtitle: _location.isEmpty ? 'Mekan/şehir etiketi • hassas koordinat paylaşılmaz' : 'Konumu değiştir', onTap: _busy ? null : _pickLocation, onClear: _location.isEmpty ? null : () => setState(() => _location='')),
                  _ComposerTile(icon: Icons.music_note_rounded, title: _music == null ? 'Müzik / ses ekle' : _music!.title, subtitle: _music == null ? 'Royalty-free katalog veya videonun orijinal sesi' : (_music!.artist.isEmpty ? 'Orijinal ses' : _music!.artist), onTap: _busy ? null : _pickMusic, onClear: _music == null ? null : () => setState(() => _music=null)),
                  _ComposerTile(icon: Icons.group_add_outlined, title: _collaborators.isEmpty ? 'Ortak çalışan ekle' : '${_collaborators.length} ortak çalışan', subtitle: _collaborators.isEmpty ? 'Collab daveti gönder' : _collaborators.map((e)=>'@${e['username']??''}').join(', '), onTap: _busy ? null : _addCollaborator, onClear: _collaborators.isEmpty ? null : () => setState(_collaborators.clear)),
                  _ComposerTile(icon: Icons.schedule_rounded, title: _scheduledFor == null ? 'Şimdi yayınla' : 'Zamanlandı: ${_scheduledFor!.day}.${_scheduledFor!.month} ${TimeOfDay.fromDateTime(_scheduledFor!).format(context)}', subtitle: 'İstersen ileri bir tarihe planla', onTap: _busy ? null : _pickSchedule, onClear: _scheduledFor == null ? null : () => setState(() => _scheduledFor=null)),
                  SwitchListTile(contentPadding: EdgeInsets.zero, value: _allowComments, onChanged: _busy ? null : (v) => setState(() => _allowComments = v), title: Text(l.t('comments'), style: const TextStyle(fontWeight: FontWeight.w800)), subtitle: const Text('Kapalıysa yorum oluşturma alanı gösterilmez.'), secondary: const Icon(Icons.mode_comment_outlined)),
                  const SizedBox(height: 18),
                  if(_fileSizeBytes>0)...[Text('Video: ${_formatBytes(_fileSizeBytes)}',style:Theme.of(context).textTheme.labelSmall),const SizedBox(height:8)],
                  SizedBox(height: 52, child: FilledButton.icon(onPressed: _busy || (_file == null && _draftMediaUrl.isEmpty) ? null : _publish, icon: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.rocket_launch_rounded), label: Text(_busy ? (_busyLabel.isEmpty ? l.t('uploading') : _busyLabel) : (_scheduledFor==null ? l.t('share_reel') : 'Reels’i zamanla')))),
                ]);
                if (wide) {
                  return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 360, child: preview), const SizedBox(width: 30), Expanded(child: form)]);
                }
                return Column(children: [SizedBox(height: 580, child: preview), const SizedBox(height: 22), form]);
              }),
            ],
          ),
        ),
      ),
    ));
  }
}

class _ComposerTile extends StatelessWidget {
  const _ComposerTile({required this.icon, required this.title, required this.subtitle, required this.onTap, this.onClear});
  final IconData icon; final String title, subtitle; final VoidCallback? onTap, onClear;
  @override Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(top: 8), child: Material(color: Theme.of(context).colorScheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(18), child: InkWell(borderRadius: BorderRadius.circular(18), onTap: onTap, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12), child: Row(children: [Icon(icon), const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900)), Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall)])), if(onClear!=null) IconButton(tooltip:'Temizle', onPressed:onClear, icon:const Icon(Icons.close_rounded)) else const Icon(Icons.chevron_right_rounded)])))));
}

class _LocalVideoPreview extends StatefulWidget {
  const _LocalVideoPreview({required this.file, required this.onChange});
  final XFile file;
  final VoidCallback? onChange;

  @override
  State<_LocalVideoPreview> createState() => _LocalVideoPreviewState();
}

class _LocalVideoPreviewState extends State<_LocalVideoPreview> {
  VideoPlayerController? _controller;
  bool _ready = false, _error = false, _muted = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void didUpdateWidget(covariant _LocalVideoPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.file.path != widget.file.path) {
      _init();
    }
  }

  Future<void> _init() async {
    final old = _controller;
    _controller = null;
    if (mounted) setState(() { _ready = false; _error = false; });
    if (old != null) {
      await old.dispose();
    }
    try {
      final c = localVideoController(widget.file.path);
      _controller = c;
      await c.initialize().timeout(const Duration(seconds: 10));
      await c.setLooping(true);
      await c.setVolume(_muted ? 0 : 1);
      await c.play();
      if (mounted && identical(_controller, c)) {
        setState(() => _ready = true);
      }
    } catch (e) {
      QaDiagnostics.record(e, kind: 'reel_preview', context: widget.file.name);
      if (mounted) {
        setState(() => _error = true);
      }
    }
  }

  String _clock(Duration d) => '${d.inMinutes}:${d.inSeconds.remainder(60).toString().padLeft(2, '0')}';

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error) {
      return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.video_file_outlined, color: Colors.white70, size: 54),
        const SizedBox(height: 8),
        Text(widget.file.name, style: const TextStyle(color: Colors.white70)),
        TextButton.icon(onPressed: widget.onChange, icon: const Icon(Icons.swap_horiz_rounded), label: const Text('Değiştir')),
      ]));
    }
    if (!_ready || _controller == null) {
      return const Center(child: CircularProgressIndicator(color: Colors.white70));
    }
    final c = _controller!;
    return Stack(fit: StackFit.expand, children: [
      GestureDetector(
        onTap: () async {
          c.value.isPlaying ? await c.pause() : await c.play();
          if (mounted) setState(() {});
        },
        child: FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(width: c.value.size.width, height: c.value.size.height, child: VideoPlayer(c)),
        ),
      ),
      Positioned(top: 10, right: 10, child: Column(children: [
        Material(color: Colors.black54, shape: const CircleBorder(), child: IconButton(tooltip: 'Videoyu değiştir', onPressed: widget.onChange, icon: const Icon(Icons.swap_horiz_rounded, color: Colors.white))),
        const SizedBox(height: 8),
        Material(color: Colors.black54, shape: const CircleBorder(), child: IconButton(
          tooltip: _muted ? 'Sesi aç' : 'Sesi kapat',
          onPressed: () async { _muted = !_muted; await c.setVolume(_muted ? 0 : 1); if (mounted) setState(() {}); },
          icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: Colors.white),
        )),
      ])),
      Positioned(
        left: 10,
        right: 10,
        bottom: 10,
        child: ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: c,
          builder: (_, value, __) => Container(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
            decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(18)),
            child: Row(children: [
              Text(_clock(value.position), style: const TextStyle(color: Colors.white70, fontSize: 10)),
              Expanded(child: VideoProgressIndicator(c, allowScrubbing: true, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12), colors: const VideoProgressColors(playedColor: Colors.white, bufferedColor: Colors.white38, backgroundColor: Colors.white12))),
              Text(_clock(value.duration), style: const TextStyle(color: Colors.white70, fontSize: 10)),
            ]),
          ),
        ),
      ),
      if (!c.value.isPlaying) const Center(child: IgnorePointer(child: Icon(Icons.play_circle_fill_rounded, size: 64, color: Colors.white70))),
    ]);
  }
}
