import 'package:flutter/material.dart';

/// Başarım tanımı (Modül 6).
class Achievement {
  const Achievement({
    required this.id,
    required this.title,
    required this.description,
    required this.icon,
    required this.metric,
    required this.threshold,
    this.xpReward = 50,
    this.bpReward = 20,
  });

  final String id;
  final String title;
  final String description;
  final IconData icon;

  /// İzlenen metrik anahtarı (`posts`, `comments`, `followers`,
  /// `correct_predictions`, `streak`, `quiz_played`, `match_rooms`...)
  final String metric;
  final int threshold;
  final int xpReward;
  final int bpReward;
}

/// Günlük görev tanımı (Modül 7).
class DailyQuest {
  const DailyQuest({
    required this.id,
    required this.title,
    required this.icon,
    required this.metric,
    required this.target,
    this.xpReward = 25,
    this.bpReward = 10,
  });

  final String id;
  final String title;
  final IconData icon;
  final String metric;
  final int target;
  final int xpReward;
  final int bpReward;
}

/// Başarım kataloğu.
const achievementsCatalog = <Achievement>[
 Achievement(id:'first_post',title:'İlk Söz',description:'İlk gönderini paylaş.',icon:Icons.post_add,metric:'posts',threshold:1),
 Achievement(id:'posts_10',title:'Tribün Yazarı',description:'10 gönderi paylaş.',icon:Icons.article_outlined,metric:'posts',threshold:10,xpReward:120,bpReward:50),
 Achievement(id:'posts_50',title:'Köşe Yazarı',description:'50 gönderiye ulaş.',icon:Icons.history_edu_rounded,metric:'posts',threshold:50,xpReward:300,bpReward:120),
 Achievement(id:'first_comment',title:'İlk Yorum',description:'İlk yorumunu yap.',icon:Icons.chat_bubble_outline,metric:'comments',threshold:1),
 Achievement(id:'comments_25',title:'Tartışmacı',description:'25 yorum yap.',icon:Icons.forum_outlined,metric:'comments',threshold:25,xpReward:150,bpReward:60),
 Achievement(id:'likes_50',title:'Kalp Atışı',description:'50 gönderiyi beğen.',icon:Icons.favorite_outline,metric:'likes',threshold:50,xpReward:120,bpReward:50),
 Achievement(id:'followers_25',title:'İlk Tribün',description:'25 takipçiye ulaş.',icon:Icons.groups_2_outlined,metric:'followers',threshold:25,xpReward:120,bpReward:50),
 Achievement(id:'followers_100',title:'Yükselen Yıldız',description:'100 takipçiye ulaş.',icon:Icons.groups,metric:'followers',threshold:100,xpReward:250,bpReward:100),
 Achievement(id:'predictions_5',title:'İlk Kahin',description:'5 doğru tahmin yap.',icon:Icons.online_prediction,metric:'correct_predictions',threshold:5,xpReward:100,bpReward:40),
 Achievement(id:'predictions_25',title:'Kahin',description:'25 doğru tahmin yap.',icon:Icons.auto_graph_rounded,metric:'correct_predictions',threshold:25,xpReward:300,bpReward:140),
 Achievement(id:'streak_7',title:'Haftalık Seri',description:'7 günlük seri yakala.',icon:Icons.local_fire_department,metric:'streak',threshold:7,xpReward:100,bpReward:40),
 Achievement(id:'streak_30',title:'Demir İrade',description:'30 günlük seri yakala.',icon:Icons.whatshot_rounded,metric:'streak',threshold:30,xpReward:350,bpReward:160),
 Achievement(id:'match_room_join',title:'Tribünde Yerini Al',description:'Bir maç sohbetine katıl.',icon:Icons.stadium,metric:'match_rooms',threshold:1),
 Achievement(id:'match_rooms_20',title:'Tribün Lideri',description:'Maç sohbetlerine 20 mesaj yaz.',icon:Icons.campaign_rounded,metric:'match_rooms',threshold:20,xpReward:220,bpReward:90),
 Achievement(id:'quiz_5',title:'Bilgi Küpü',description:'5 oyun tamamla.',icon:Icons.quiz,metric:'quiz_played',threshold:5,xpReward:100),
 Achievement(id:'quiz_50',title:'Spor Ansiklopedisi',description:'50 oyun tamamla.',icon:Icons.school_rounded,metric:'quiz_played',threshold:50,xpReward:350,bpReward:150),
 Achievement(id:'stories_5',title:'Hikâyeci',description:'5 hikâye paylaş.',icon:Icons.auto_stories_outlined,metric:'stories',threshold:5,xpReward:100,bpReward:40),
 Achievement(id:'reels_1',title:'İlk video',description:'İlk kısa videonu paylaş.',icon:Icons.smart_display_outlined,metric:'reels',threshold:1,xpReward:80,bpReward:30),
 Achievement(id:'reels_10',title:'Kısa Video Ustası',description:'10 kısa video paylaş.',icon:Icons.video_collection_outlined,metric:'reels',threshold:10,xpReward:180,bpReward:70),
 Achievement(id:'highlight_1',title:'Vitrin Hazır',description:'İlk öne çıkanını oluştur.',icon:Icons.auto_awesome_outlined,metric:'highlights',threshold:1,xpReward:80,bpReward:30),
 Achievement(id:'sports_3',title:'Çok yönlü sporsever',description:'3 farklı sporu takip et.',icon:Icons.sports_rounded,metric:'sports_following',threshold:3,xpReward:100,bpReward:40),
 Achievement(id:'communities_3',title:'Kulüp Gezgini',description:'3 topluluğa katıl.',icon:Icons.diversity_3_rounded,metric:'communities',threshold:3,xpReward:120,bpReward:50),
 Achievement(id:'community_create',title:'Tribün Kurucusu',description:'İlk topluluğunu kur.',icon:Icons.flag_circle_rounded,metric:'communities_created',threshold:1,xpReward:180,bpReward:80),
 Achievement(id:'inventory_5',title:'Koleksiyoncu',description:'Mağazadan 5 parça topla.',icon:Icons.collections_bookmark_outlined,metric:'inventory',threshold:5,xpReward:120,bpReward:40),
 Achievement(id:'inventory_15',title:'Stil İkonu',description:'1Mağazadan 5 parça topla.',icon:Icons.diamond_outlined,metric:'inventory',threshold:15,xpReward:300,bpReward:120),
 Achievement(id:'level_10',title:'Veteran',description:'10. seviyeye ulaş.',icon:Icons.military_tech_rounded,metric:'level',threshold:10,xpReward:300,bpReward:150),
 Achievement(id:'search_20',title:'Kaşif',description:'20 keşif veya arama yap.',icon:Icons.travel_explore_rounded,metric:'searches',threshold:20,xpReward:100,bpReward:40),
 Achievement(id:'culture_10',title:'Spor Kültürü',description:'10 kültür içeriği keşfet.',icon:Icons.menu_book_rounded,metric:'culture_views',threshold:10,xpReward:120,bpReward:50),
];

/// Günlük görev havuzu — her gün tarihe göre 4 görev seçilir.
const dailyQuestPool = <DailyQuest>[
  DailyQuest(
    id: 'like_post',
    title: 'Bir gönderi beğen',
    icon: Icons.favorite_border,
    metric: 'daily_likes',
    target: 1,
  ),
  DailyQuest(
    id: 'comment_post',
    title: 'Bir yorum yap',
    icon: Icons.mode_comment_outlined,
    metric: 'daily_comments',
    target: 1,
  ),
  DailyQuest(
    id: 'play_quiz',
    title: 'Spor bilgisi oyna',
    icon: Icons.quiz_outlined,
    metric: 'daily_quiz',
    target: 1,
  ),
  DailyQuest(
    id: 'make_prediction',
    title: 'Bir tahmin yap',
    icon: Icons.online_prediction,
    metric: 'daily_predictions',
    target: 1,
  ),
  DailyQuest(
    id: 'share_post',
    title: 'Bir gönderi paylaş',
    icon: Icons.post_add_outlined,
    metric: 'daily_posts',
    target: 1,
  ),
  DailyQuest(
    id: 'visit_match_center',
    title: 'Maç merkezini ziyaret et',
    icon: Icons.sports_soccer,
    metric: 'daily_match_center',
    target: 1,
  ),
];
