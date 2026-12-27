class UserProfile {
  final String id;
  final String username;
  final String displayName;
  final bool onboardingCompleted;

  final String bio;
  final String avatarUrl;
  final String coverUrl;
  final String country;

  /// Sporcu bilgisi
  final String mainSport, position, city;

  // Profil özelleştirme
  final String avatarFrame;
  final String profileTheme;
  final String teamBadge;
  final String featuredPlayerCard;

  // Oyun / puan
  final int points;
  final int correctPredictions;
  final int totalPredictions;

  final List<String> badges;
  final String level;

  // Tercihler
  final List<String> favoriteTeams;
  final List<String> favoriteLeagues;
  final List<String> interests;

  const UserProfile({
    this.id = '',
    this.username = '',
    this.displayName = '',
    this.onboardingCompleted = false,

    this.bio = '',
    this.avatarUrl = '',
    this.coverUrl = '',
    this.country = 'Türkiye',
    this.mainSport = '',
    this.position = '',
    this.city = '',

    this.avatarFrame = 'Klasik',
    this.profileTheme = 'Mor Gece',
    this.teamBadge = '',
    this.featuredPlayerCard = '',

    this.points = 0,
    this.correctPredictions = 0,
    this.totalPredictions = 0,

    this.badges = const [],
    this.level = 'Yeni Taraftar',

    this.favoriteTeams = const [],
    this.favoriteLeagues = const [],
    this.interests = const [],
  });


  double get accuracy {
    if (totalPredictions == 0) return 0;
    return (correctPredictions / totalPredictions) * 100;
  }


  factory UserProfile.fromMap(Map<String, dynamic> data) {
    return UserProfile(
      id: data['id']?.toString() ?? '',

      username: data['username']?.toString() ?? '',

      displayName:
          data['display_name']?.toString() ??
          data['displayName']?.toString() ??
          '',

      onboardingCompleted:
          data['onboarding_completed'] as bool? ?? false,


      bio: data['bio']?.toString() ?? '',

      avatarUrl:
          data['avatar_url']?.toString() ?? '',

      coverUrl:
          data['cover_url']?.toString() ?? '',

      country:
          data['country']?.toString() ?? 'Türkiye',
      mainSport: data['main_sport']?.toString() ?? '',
      position: data['position']?.toString() ?? '',
      city: data['city']?.toString() ?? '',


      // Profil stüdyo verileri
      avatarFrame:
          data['avatar_frame']?.toString() ?? 'Klasik',

      profileTheme:
          data['profile_theme']?.toString() ?? 'Mor Gece',

      teamBadge:
          data['team_badge']?.toString() ?? '',

      featuredPlayerCard:
          data['featured_player_card']?.toString() ?? '',



      points:
          data['points'] as int? ?? 0,


      correctPredictions:
          data['correct_predictions'] as int? ??
          data['correctPredictions'] as int? ??
          0,


      totalPredictions:
          data['total_predictions'] as int? ??
          data['totalPredictions'] as int? ??
          0,



      badges:
          List<String>.from(
            data['badges'] ?? const [],
          ),


      level:
          data['level']?.toString() ??
          'Yeni Taraftar',



      favoriteTeams:
          List<String>.from(
            data['favorite_teams'] ?? const [],
          ),


      favoriteLeagues:
          List<String>.from(
            data['favorite_leagues'] ?? const [],
          ),


      interests:
          List<String>.from(
            data['interests'] ?? const [],
          ),
    );
  }



  UserProfile copyWith({
    String? id,
    String? username,
    String? displayName,

    bool? onboardingCompleted,

    String? bio,
    String? avatarUrl,
    String? coverUrl,
    String? country,
    String? mainSport,
    String? position,
    String? city,

    String? avatarFrame,
    String? profileTheme,
    String? teamBadge,
    String? featuredPlayerCard,

    int? points,
    int? correctPredictions,
    int? totalPredictions,

    List<String>? badges,
    String? level,

    List<String>? favoriteTeams,
    List<String>? favoriteLeagues,
    List<String>? interests,
  }) {
    return UserProfile(
      id: id ?? this.id,

      username:
          username ?? this.username,

      displayName:
          displayName ?? this.displayName,


      onboardingCompleted:
          onboardingCompleted ??
          this.onboardingCompleted,


      bio:
          bio ?? this.bio,


      avatarUrl:
          avatarUrl ?? this.avatarUrl,


      coverUrl:
          coverUrl ?? this.coverUrl,


      country:
          country ?? this.country,
      mainSport: mainSport ?? this.mainSport,
      position: position ?? this.position,
      city: city ?? this.city,



      avatarFrame:
          avatarFrame ?? this.avatarFrame,


      profileTheme:
          profileTheme ?? this.profileTheme,

      teamBadge:
          teamBadge ?? this.teamBadge,

      featuredPlayerCard:
          featuredPlayerCard ?? this.featuredPlayerCard,



      points:
          points ?? this.points,


      correctPredictions:
          correctPredictions ??
          this.correctPredictions,


      totalPredictions:
          totalPredictions ??
          this.totalPredictions,



      badges:
          badges ?? this.badges,


      level:
          level ?? this.level,


      favoriteTeams:
          favoriteTeams ?? this.favoriteTeams,


      favoriteLeagues:
          favoriteLeagues ?? this.favoriteLeagues,


      interests:
          interests ?? this.interests,
    );
  }
}