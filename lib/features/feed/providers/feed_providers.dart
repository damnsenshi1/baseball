import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../shared/models/sport_category.dart';
import '../data/posts_repository.dart';
import '../models/feed_item.dart';
import '../../../providers/user_provider.dart';
import '../../auth/data/account_switcher.dart';
import '../../v23/v23_social_repository.dart';

enum FeedTab { personalized, trending, following }

extension FeedTabExtension on FeedTab {
  String get label {
    switch (this) {
      case FeedTab.personalized:
        return 'Sana Özel';
      case FeedTab.trending:
        return 'Gündem';
      case FeedTab.following:
        return 'Takip';
    }
  }
}

final selectedFeedTabProvider = StateProvider<FeedTab>(
  (ref) => FeedTab.personalized,
);
final selectedSportProvider = StateProvider<SportCategory>(
  (ref) => SportCategory.all,
);

final feedItemsProvider = FutureProvider<List<FeedItem>>((ref) async {
  ref.watch(authScopeProvider);
  return ref.read(postsRepositoryProvider).getFeed();
});

final filteredFeedProvider = Provider<AsyncValue<List<FeedItem>>>((ref) {
  final items = ref.watch(feedItemsProvider);
  final selectedTab = ref.watch(selectedFeedTabProvider);
  final sport = ref.watch(selectedSportProvider);
  return items.whenData((data) {
    final filtered=data.where((item) {
      final sportMatches = sport == SportCategory.all || item.sport == sport;
      final tabMatches = selectedTab == FeedTab.personalized ||
          (selectedTab == FeedTab.following && item.isFollowing) ||
          (selectedTab == FeedTab.trending && item.isTrending);
      return sportMatches && tabMatches;
    }).toList();
    if(selectedTab==FeedTab.personalized){
      final interests=ref.watch(userProfileProvider).interests.map((e)=>e.toLowerCase()).toSet();
      final followed=ref.watch(followedEntitiesProvider).valueOrNull??const <Map<String,dynamic>>[];
      int score(FeedItem item){
        var value=(item.isFollowing?4:0)+(item.isTrending?1:0);
        final sport=item.sport.title.toLowerCase();
        if(interests.any((x)=>sport.contains(x)||x.contains(sport.replaceFirst(RegExp(r'^\S+\s*'),'')))) {
          value+=4;
        }
        final haystack='${item.title} ${item.body} ${item.tags.join(' ')}'.toLowerCase();
        for(final entity in followed){
          final type=(entity['entity_type']??'').toString();
          final label=(entity['label']??entity['entity_key']??'').toString().toLowerCase();
          if(label.isEmpty) {
            continue;
          }
          if(type=='sport'&&(sport.contains(label)||label.contains(sport.replaceFirst(RegExp(r'^\S+\s*'),'')))) {
            value+=7;
          } else if((type=='team'||type=='league')&&haystack.contains(label)) {
            value+=5;
          }
        }
        return value;
      }
      filtered.sort((a,b)=>score(b).compareTo(score(a)));
    }
    return filtered;
  });
});

final postByIdProvider = FutureProvider.family<FeedItem?, String>((ref, id) {
  ref.watch(authScopeProvider);
  return ref.read(postsRepositoryProvider).getPostById(id);
});
