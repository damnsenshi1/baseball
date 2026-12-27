import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../features/auth/presentation/forgot_password_screen.dart';
import '../screens/auth_screen.dart';
import '../screens/detail_screens.dart';
import '../features/news/espn_news.dart';
import '../features/news/rss_news.dart';
import '../screens/home_screen.dart';
import '../screens/onboarding_screen.dart';
import '../screens/post_detail_screen.dart';
import '../screens/profile_screen.dart';
import '../screens/public_profile_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/notification_settings_screen.dart';
import '../screens/splash_screen.dart';
import '../screens/v7_screens.dart';
import '../screens/social_screens.dart';
import '../screens/fan_match_screen.dart';
import '../screens/core_hub_screens.dart';
import '../screens/global_search_screen.dart';
import '../screens/fan_identity_hub_screen.dart';
import '../screens/messages_screens.dart';
import '../features/appearance/appearance_screen.dart';
import '../features/gamification/achievements_screen.dart';
import '../features/gamification/fan_passport_screen.dart';
import '../features/reels/reels_screen.dart';
import '../features/privacy/privacy_settings.dart';
import '../features/match_rooms/match_room_screen.dart';
import '../features/broadcast/broadcast_room_screen.dart';
import '../features/communities/communities_screen.dart';
import '../features/communities/community_detail_screen.dart';
import '../features/ai_assistant/ai_assistant.dart';
import '../core/permissions/permissions_screen.dart';
import '../features/support/support_screen.dart';
import '../features/moderation/moderation_screen.dart';
import '../features/live_scores/live_scores_screen.dart';
import '../features/live_scores/match_screen.dart';
import '../features/feed/create_post_screen.dart';
import '../features/news/news_share_bus.dart';
import '../features/stories/story_widgets.dart';
import '../services/free_sports_api.dart' show EspnEvent;
import '../features/fitness/fitness_guide_screen.dart';
import '../features/favorites/favorite_teams_screen.dart';
import '../features/culture/sport_culture_screen.dart';
import '../features/stories/story_archive_screen.dart';
import '../features/moderation/sanction_screen.dart';
import '../features/v23/v23_screens.dart';
import '../features/v23/v23_discovery_screens.dart';
import '../core/qr/baseball_qr_screen.dart';
import '../features/profile/referral_screen.dart';


String _sanctionCacheUid='';
DateTime _sanctionCacheAt=DateTime.fromMillisecondsSinceEpoch(0);
Map<String,dynamic>? _sanctionCacheValue;

Future<Map<String,dynamic>?> _cachedBlockingSanction() async {
  final uid=Supabase.instance.client.auth.currentUser?.id??'';
  if(uid.isEmpty){_sanctionCacheUid='';_sanctionCacheValue=null;return null;}
  final now=DateTime.now();
  if(_sanctionCacheUid==uid&&now.difference(_sanctionCacheAt)<const Duration(seconds:4))return _sanctionCacheValue;
  _sanctionCacheUid=uid;
  _sanctionCacheAt=now;
  _sanctionCacheValue=await activeBlockingSanction();
  return _sanctionCacheValue;
}

final routerProvider = Provider<GoRouter>(
  (ref) => GoRouter(
    initialLocation: '/',
    redirect: (context, state) async {
      final path=state.uri.path;
      final session=Supabase.instance.client.auth.currentSession;
      if(session==null)return null;
      final allowed={'/sanction','/support-center','/support','/auth','/forgot-password'};
      if(allowed.contains(path))return null;
      final sanction=await _cachedBlockingSanction();
      return sanction==null?null:'/sanction';
    },
    routes: [
      GoRoute(path: '/', builder: (_, __) => const SplashScreen()),
      GoRoute(path: '/auth', builder: (_, __) => const AuthScreen()),
      GoRoute(path:'/sanction',builder:(_,s)=>SanctionScreen(data:(s.extra as Map<String,dynamic>?)??const {})),
      GoRoute(
        path: '/forgot-password',
        builder: (_, __) => const ForgotPasswordScreen(),
      ),
      GoRoute(
        path: '/onboarding',
        builder: (_, __) => const OnboardingScreen(),
      ),
      GoRoute(path: '/home', builder: (_, __) => const HomeScreen()),
      GoRoute(path: '/profile-edit', builder: (_, __) => const ProfileScreen()),
      GoRoute(path: '/settings', builder: (_, __) => const SettingsScreen()),
      GoRoute(path: '/settings/notifications', builder: (_, __) => const NotificationSettingsScreen()),
      GoRoute(
        path: '/settings/appearance',
        builder: (_, __) => const AppearanceScreen(),
      ),
      GoRoute(
        path: '/settings/privacy',
        builder: (_, __) => const PrivacySettingsScreen(),
      ),
      GoRoute(
        path: '/settings/permissions',
        builder: (_, __) => const PermissionsScreen(),
      ),
      GoRoute(
        path: '/support-center',
        builder: (_, __) => const SupportCenterScreen(),
      ),
      GoRoute(
        path: '/moderation',
        redirect: (_, __) async {
          final uid = Supabase.instance.client.auth.currentUser?.id;
          if (uid == null) return '/auth';
          try {
            final row = await Supabase.instance.client.from('profiles').select('app_role').eq('id', uid).maybeSingle();
            return ['moderator','admin','owner'].contains(row?['app_role']?.toString()) ? null : '/home';
          } catch (_) { return '/home'; }
        },
        builder: (_, __) => const ModerationScreen(),
      ),
      GoRoute(
        path: '/live-scores',
        builder: (_, __) => const LiveScoresScreen(),
      ),
      GoRoute(
        path: '/match/:sport/:league/:id',
        builder: (_, s) => MatchScreen(sport: s.pathParameters['sport'] ?? 'soccer', league: s.pathParameters['league'] ?? '', id: s.pathParameters['id'] ?? '', event: s.extra is EspnEvent ? s.extra as EspnEvent : null),
      ),
      GoRoute(path: '/create', builder: (_, s) => CreatePostScreen(news: s.extra is NewsShareDraft ? s.extra as NewsShareDraft : null, draft: s.extra is Map ? Map<String, dynamic>.from(s.extra as Map) : null)),
      GoRoute(path: '/story/create', builder: (_, __) => const StoryComposerScreen()),
      GoRoute(path: '/broadcast-room', builder: (_, __) => const BroadcastRoomHubScreen()),
      GoRoute(path: '/reels', builder: (_, s) => ReelsScreen(startPostId: s.uri.queryParameters['post'] ?? '')),
      GoRoute(path: '/fitness', builder: (_, __) => const FitnessGuideScreen()),

      GoRoute(path: '/close-friends', builder: (_, __) => const CloseFriendsScreen()),
      GoRoute(path: '/collections', builder: (_, __) => const CollectionsScreen()),
      GoRoute(path: '/favorites', builder: (_, __) => const FavoriteTeamsScreen()),
      GoRoute(path: '/sports-following', builder: (_, __) => const SportsFollowingScreen()),
      GoRoute(path: '/creator-insights', builder: (_, __) => const CreatorInsightsScreen()),
      GoRoute(path: '/drafts', builder: (_, __) => const DraftsScreen()),
      GoRoute(path: '/highlights', builder: (_, __) => const HighlightsManagerScreen()),
      GoRoute(path: '/story-archive', builder: (_, __) => const StoryArchiveScreen()),
      GoRoute(path: '/sports-calendar', builder: (_, __) => const SportsCalendarScreen()),
      GoRoute(path: '/collaborations', builder: (_, __) => const CollaborationsScreen()),
      GoRoute(path: '/topic/:tag', builder: (_, s) => TopicScreen(tag: s.pathParameters['tag'] ?? '')),
      GoRoute(path: '/sport-culture', builder: (_, __) => const SportCultureScreen()),
      GoRoute(path: '/reels/create', builder: (_, __) => const ReelComposerScreen()),
      GoRoute(path: '/communities',builder: (_, __) => const CommunitiesScreen()),
      GoRoute(path:'/communities/:id',builder:(_,s)=>CommunityDetailScreen(id:s.pathParameters['id']??'')),
      GoRoute(
        path: '/match-room/:id',
        builder: (_, s) => MatchRoomScreen(
          roomId: s.pathParameters['id'] ?? '',
          title: s.uri.queryParameters['title'] ?? '',
        ),
      ),
      GoRoute(
        path: '/ai-assistant',
        builder: (_, __) => const AiAssistantScreen(),
      ),
      GoRoute(
        path: '/news',
        builder: (_, state) => NewsDetailScreen(item: state.extra as EspnNewsItem?),
      ),
      GoRoute(path: '/community', builder: (_, __) => const CommunitiesScreen()),
      GoRoute(
        path: '/notifications',
        builder: (_, __) => const NotificationsScreen(),
      ),
      GoRoute(path: '/game', builder: (_, __) => const GameCenterScreen()),
      GoRoute(path: '/football-matches', builder: (_, __) => const LiveScoresScreen()),
      GoRoute(
        path: '/profile-customize',
        builder: (_, __) => const ProfileCustomizeScreen(),
      ),
      GoRoute(path: '/fan-card', builder: (_, __) => const FanCardScreen()),
      GoRoute(path: '/news-hub', builder: (_, __) => const RssNewsHubScreen()),
      GoRoute(path: '/people', builder: (_, __) => const PeopleScreen()),
      GoRoute(path: '/search', builder: (_, __) => const GlobalSearchScreen()),
      GoRoute(path: '/fan-match', builder: (_, __) => const FanMatchScreen()),
      GoRoute(path: '/missions', builder: (_, __) => const MissionsScreen()),
      GoRoute(
        path: '/achievements',
        builder: (_, __) => const AchievementsScreen(),
      ),
      GoRoute(
        path: '/daily-quests',
        builder: (_, __) => const DailyQuestsScreen(),
      ),
      GoRoute(
        path: '/fan-passport',
        builder: (_, __) => const FanPassportScreen(),
      ),
      GoRoute(path: '/store', builder: (_, __) => const StoreScreen()),
      GoRoute(path: '/support', builder: (_, __) => const SupportScreen()),
      GoRoute(path: '/messages', builder: (_, __) => const MessagesScreen()),
      GoRoute(path: '/messages/:id', builder: (_, s) => ChatScreen(userId:s.pathParameters['id']??'')),
      GoRoute(path: '/fan-identity', builder: (_, __) => const FanIdentityHubScreen()),
      GoRoute(path: '/qr', builder: (_, __) => const BaseballQrScreen()),
      GoRoute(path: '/qr/scan', builder: (_, __) => const BaseballQrScannerScreen()),
      GoRoute(path: '/referral', builder: (_, __) => const ReferralScreen()),
      GoRoute(
        path: '/fan-matches',
        builder: (_, __) => const FanMatchesScreen(),
      ),
      GoRoute(
        path: '/connections/:id/:kind',
        builder: (_, s) => ConnectionsScreen(
          userId: s.pathParameters['id'] ?? '',
          showFollowers: s.pathParameters['kind'] == 'followers',
        ),
      ),
      GoRoute(
        path: '/user/:id',
        builder: (_, state) =>
            PublicProfileScreen(userId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: '/post/:id',
        builder: (_, state) =>
            PostDetailScreen(postId: state.pathParameters['id'] ?? ''),
      ),
    ],
  ),
);
