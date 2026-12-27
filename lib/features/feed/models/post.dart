/// Represents a post in the social feed.
class Post {
  final String id;
  final String userId;
  final String content;
  final String sport;
  final String mediaUrl;
  final DateTime createdAt;
  final String authorDisplayName;
  final String authorUsername;
  final String authorAvatarUrl;
  final int likeCount;
  final bool isLikedByMe;

  Post({
    required this.id,
    required this.userId,
    required this.content,
    required this.sport,
    required this.mediaUrl,
    required this.createdAt,
    required this.authorDisplayName,
    required this.authorUsername,
    required this.authorAvatarUrl,
    required this.likeCount,
    required this.isLikedByMe,
  });

  factory Post.fromMap(Map<String, dynamic> map) => Post(
    id: map['id'] as String,
    userId: map['user_id'] as String,
    content: map['content'] as String,
    sport: map['sport'] as String,
    mediaUrl: map['media_url'] as String,
    createdAt: DateTime.parse(map['created_at'] as String),
    authorDisplayName: map['author_display_name'] as String,
    authorUsername: map['author_username'] as String,
    authorAvatarUrl: map['author_avatar_url'] as String,
    likeCount: map['like_count'] as int? ?? 0,
    isLikedByMe: map['is_liked_by_me'] as bool? ?? false,
  );

  Post copyWith({
    String? id,
    String? userId,
    String? content,
    String? sport,
    String? mediaUrl,
    DateTime? createdAt,
    String? authorDisplayName,
    String? authorUsername,
    String? authorAvatarUrl,
    int? likeCount,
    bool? isLikedByMe,
  }) {
    return Post(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      content: content ?? this.content,
      sport: sport ?? this.sport,
      mediaUrl: mediaUrl ?? this.mediaUrl,
      createdAt: createdAt ?? this.createdAt,
      authorDisplayName: authorDisplayName ?? this.authorDisplayName,
      authorUsername: authorUsername ?? this.authorUsername,
      authorAvatarUrl: authorAvatarUrl ?? this.authorAvatarUrl,
      likeCount: likeCount ?? this.likeCount,
      isLikedByMe: isLikedByMe ?? this.isLikedByMe,
    );
  }
}
