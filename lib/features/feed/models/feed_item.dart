import '../../../core/music/music_service.dart';
import '../../shared/models/sport_category.dart';

enum FeedItemType {
  userPost,
  news,
  video,
  poll,
  liveMatch,
  statistic,
  transfer,
  community,
}

class FeedItem {
  final String id;
  final FeedItemType type;
  final SportCategory sport;
  final String title;
  final String subtitle;
  final String author;
  final String timeLabel;
  final String body;
  final String imageUrl;
  final int likeCount;
  final int commentCount;
  final bool isTrending;
  final bool isFollowing;
  final List<String> tags;
  final String userId;
  final String authorUsername;
  final bool isLikedByMe;
  final String authorAvatarUrl;
  final String authorFrame;
  final String pollQuestion;
  final List<String> pollOptions;
  final List<int> pollVotes;
  final int pollMyChoice;
  final String visibility;
  final bool allowComments;
  final String locationLabel;
  final String mediaType;
  final String audioUrl;
  final String audioTitle;
  final String audioArtist;
  final Map<String, dynamic> audioMeta;
  MusicTrack? get song => MusicTrack.read(audioUrl, audioTitle, audioMeta, artist: audioArtist);
  final bool isPinned;
  final List<String> collaboratorNames;
  final DateTime? createdAt;

  /// Tüm fotoğraflar; tek medyalı gönderide [imageUrl] ile aynıdır.
  final List<String> mediaUrls;
  final double? mediaRatio;
  final String coverUrl;

  /// Gönderiye eklenen maç (spor, lig, kimlik, takımlar ve o anki skor).
  final Map<String, dynamic>? match;
  final int repostCount;
  final bool isReposted, isSaved;

  bool get isVideo => type == FeedItemType.video;

  const FeedItem({
    required this.id,
    required this.type,
    required this.sport,
    required this.title,
    required this.subtitle,
    required this.author,
    required this.timeLabel,
    required this.body,
    this.imageUrl = '',
    this.likeCount = 0,
    this.commentCount = 0,
    this.isTrending = false,
    this.isFollowing = false,
    this.tags = const [],
    this.userId = '',
    this.authorUsername = '',
    this.isLikedByMe = false,
    this.authorAvatarUrl = '',
    this.authorFrame = '',
    this.pollQuestion = '',
    this.pollOptions = const [],
    this.pollVotes = const [],
    this.pollMyChoice = -1,
    this.visibility = 'public',
    this.allowComments = true,
    this.locationLabel = '',
    this.mediaType = 'auto',
    this.audioUrl = '',
    this.audioTitle = '',
    this.audioArtist = '',
    this.audioMeta = const {},
    this.isPinned = false,
    this.collaboratorNames = const [],
    this.createdAt,
    this.mediaUrls = const [],
    this.mediaRatio,
    this.coverUrl = '',
    this.match,
    this.repostCount = 0,
    this.isReposted = false,
    this.isSaved = false,
    this.likesHidden = false,
    this.hideLikes = false,
    this.commentsLocked = false,
    this.edited = false,
  });

  /// Sayı bu kişiye gösterilmiyor.
  final bool likesHidden;

  /// Sahibi bu gönderinin beğeni sayısını gizlemiş.
  final bool hideLikes;

  /// Yorumları yönetim kapatmış.
  final bool commentsLocked;
  final bool edited;

  bool get commentsOpen => allowComments && !commentsLocked;

  FeedItem copyWith({bool? allowComments, bool? hideLikes, bool? isPinned}) => FeedItem(
        id: id,
        type: type,
        sport: sport,
        title: title,
        subtitle: subtitle,
        author: author,
        timeLabel: timeLabel,
        body: body,
        imageUrl: imageUrl,
        likeCount: likeCount,
        commentCount: commentCount,
        isTrending: isTrending,
        isFollowing: isFollowing,
        tags: tags,
        userId: userId,
        authorUsername: authorUsername,
        isLikedByMe: isLikedByMe,
        authorAvatarUrl: authorAvatarUrl,
        authorFrame: authorFrame,
        pollQuestion: pollQuestion,
        pollOptions: pollOptions,
        pollVotes: pollVotes,
        pollMyChoice: pollMyChoice,
        visibility: visibility,
        allowComments: allowComments ?? this.allowComments,
        locationLabel: locationLabel,
        mediaType: mediaType,
        audioUrl: audioUrl,
        audioTitle: audioTitle,
        audioArtist: audioArtist,
        audioMeta: audioMeta,
        isPinned: isPinned ?? this.isPinned,
        collaboratorNames: collaboratorNames,
        createdAt: createdAt,
        mediaUrls: mediaUrls,
        mediaRatio: mediaRatio,
        coverUrl: coverUrl,
        match: match,
        repostCount: repostCount,
        isReposted: isReposted,
        isSaved: isSaved,
        likesHidden: likesHidden,
        hideLikes: hideLikes ?? this.hideLikes,
        commentsLocked: commentsLocked,
        edited: edited,
      );
}
