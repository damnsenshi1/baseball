import 'dart:io';

import 'sahte_sunucu.dart';

const magazaVitrini = {'fire_frame', 'konfeti_theme', 'kupa_badge', 'altin_card'};

const ben = '00000000-0000-4000-8000-000000000001', emre = '00000000-0000-4000-8000-000000000002', selin = '00000000-0000-4000-8000-000000000003', burak = '00000000-0000-4000-8000-000000000004';
String post(int n) => '10000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';
String story(int n) => '20000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';
String ago(Duration d) => DateTime.now().toUtc().subtract(d).toIso8601String();

Map<String, dynamic> _person(String id, String user, String name, {String sport = '', String position = '', String city = '', String bio = ''}) => {
      'id': id, 'username': user, 'display_name': name, 'bio': bio, 'avatar_url': '', 'cover_url': '', 'avatar_frame': 'default', 'profile_theme': 'baseball', 'team_badge': '', 'featured_player_card': '',
      'is_private': false, 'dm_policy': 'everyone', 'mention_policy': 'everyone', 'show_online': true, 'onboarding_completed': true, 'main_sport': sport, 'position': position, 'city': city, 'app_role': id == ben ? 'owner' : 'user', 'follow_approval_required': false, 'xp': 120, 'bp': 340, 'level': 3,
    };

Map<String, dynamic> _post(int n, String user, String text, Duration age, {String media = '', String type = 'none', List<String> all = const [], String place = '', String sport = 'all', Map<String, dynamic>? match, double? ratio}) => {
      'id': post(n), 'user_id': user, 'content': text, 'sport': sport, 'topic': '', 'media_url': media, 'media_urls': all, 'media_ratio': ratio, 'match_info': match, 'created_at': ago(age), 'visibility': 'public', 'allow_comments': true,
      'location_label': place, 'media_type': type, 'audio_url': null, 'audio_title': null, 'audio_artist': null, 'cover_url': null, 'scheduled_for': null, 'published_at': null, 'is_hidden': false,
    };

Map<String, dynamic> _event(String id, String home, String away, String hs, String as, String state, String detail, Duration start) => {
      'id': id, 'name': '$away at $home', 'shortName': '', 'date': DateTime.now().toUtc().add(start).toIso8601String(),
      'status': {'displayClock': detail, 'type': {'state': state, 'completed': state == 'post', 'description': state == 'pre' ? 'Scheduled' : state == 'post' ? 'Full Time' : 'Second Half', 'shortDetail': detail}},
      'competitions': [{'venue': {'fullName': 'Villa Park'}, 'competitors': [
        {'homeAway': 'home', 'id': '10$id', 'score': hs, 'team': {'id': '10$id', 'displayName': home, 'logo': ''}},
        {'homeAway': 'away', 'id': '20$id', 'score': as, 'team': {'id': '20$id', 'displayName': away, 'logo': ''}},
      ]}],
    };

Map<String, dynamic> _stats(Map<String, String> m) => {for (final e in m.entries) e.key: e.value};

FakeBackend ornekSunucu(String yerel) {
  final lineup = [for (var i = 1; i <= 16; i++) {'starter': i <= 11, 'jersey': '$i', 'athlete': {'displayName': 'Oyuncu $i'}, 'position': {'name': i == 1 ? 'Goalkeeper' : i < 6 ? 'Center Defender' : i < 10 ? 'Midfielder' : 'Forward', 'abbreviation': ''}, 'plays': i == 9 ? [{'scoringPlay': true}] : i == 4 ? [{'yellowCard': true}] : <Object>[]}];
  return FakeBackend({
    'profiles': [
      _person(ben, 'senshi', 'Furkan Karakaya', sport: 'Futbol', position: 'Orta saha', city: 'Denizli'),
      _person(emre, 'emremutlu', 'Emre Mutlu', sport: 'Futbol', position: 'Forvet', city: 'Denizli', bio: 'Halı sahanın golcüsü. #futbol'),
      _person(selin, 'selinaksoy', 'Selin Aksoy', sport: 'Koşu ve atletizm', position: 'Uzun mesafe', city: 'İzmir'),
      _person(burak, 'buraktan', 'Burak Tan', sport: 'Basketbol', position: 'Oyun kurucu', city: 'Ankara'),
    ],
    'posts': [
      _post(1, emre, 'Bu tribünde maç izlemek başka. @selinaksoy sıradaki maça beraber gidelim #süperlig', const Duration(minutes: 20), media: '$yerel/a.jpg', all: ['$yerel/a.jpg', '$yerel/b.jpg'], type: 'image', place: 'Denizli Atatürk Stadyumu', ratio: 1.15),
      _post(2, selin, 'İkinci yarı bambaşka bir takım çıktı sahaya. Orta sahayı erken değiştirmek maçı döndürdü.', const Duration(hours: 2), sport: 'futbol', match: {'sport': 'soccer', 'league': 'eng.1', 'id': '1', 'home': 'Aston Villa', 'away': 'Leeds United', 'homeScore': '2', 'awayScore': '1', 'live': true, 'completed': false, 'date': ago(const Duration(hours: 1)), 'detail': "64'", 'status': ''}),
      _post(3, burak, 'Son dakika basketi. Kaleci hâlâ topu arıyor.', const Duration(hours: 5), media: '$yerel/v.mp4', type: 'video', sport: 'basketbol', ratio: .56),
      _post(4, ben, 'Akşam antrenmanı bitti, yarın halı saha var.', const Duration(days: 1), sport: 'futbol'),
      _post(5, burak, '', const Duration(days: 2)),
    ],
    'post_polls': [{'post_id': post(5), 'question': 'Yarınki maçta kaç gol olur?', 'options': ['0–1', '2–3', '4 ve üstü']}],
    'post_poll_votes': [{'post_id': post(5), 'user_id': ben, 'option_index': 1}, {'post_id': post(5), 'user_id': emre, 'option_index': 2}, {'post_id': post(5), 'user_id': selin, 'option_index': 1}],
    'follows': [{'follower_id': ben, 'following_id': emre}, {'follower_id': ben, 'following_id': selin}, {'follower_id': emre, 'following_id': ben}],
    'post_likes': [{'post_id': post(1), 'user_id': ben, 'created_at': ago(Duration.zero)}, {'post_id': post(1), 'user_id': selin, 'created_at': ago(Duration.zero)}],
    'comments': [
      {'id': 'c1', 'post_id': post(2), 'user_id': emre, 'content': 'Katılıyorum, 10 numara girince oyun açıldı.', 'parent_id': null, 'media_url': null, 'media_type': 'text', 'created_at': ago(const Duration(minutes: 8))},
      {'id': 'c2', 'post_id': post(2), 'user_id': selin, 'content': 'Aynen, üstelik ilk topunda.', 'parent_id': 'c1', 'media_url': null, 'media_type': 'text', 'created_at': ago(const Duration(minutes: 5))},
      {'id': 'c3', 'post_id': post(2), 'user_id': burak, 'content': 'Savunma hâlâ açık veriyor.', 'parent_id': null, 'media_url': null, 'media_type': 'text', 'created_at': ago(const Duration(minutes: 2))},
    ],
    'comment_likes': [{'comment_id': 'c2', 'user_id': ben}],
    'stories': [
      for (final (i, u) in [(1, emre), (2, selin), (3, selin)])
        {'id': story(i), 'user_id': u, if (i == 1) ...{'audio_url': 'https://sarki.test/1', 'audio_title': 'Neon Tribün', 'audio_meta': {'start': 42, 'artist': 'Deniz Kaya', 'license': 'CC BY 4.0', 'link': 'https://sarki.test/s/1'}}, 'media_url': '', 'caption': i == 2 ? 'Akşam koşusu bitti' : 'Maç günü', 'visibility': 'followers', 'media_type': 'text', 'media_scale': 1, 'media_x': 0, 'media_y': 0, 'created_at': ago(Duration(hours: i + 1)), 'expires_at': DateTime.now().toUtc().add(const Duration(hours: 12)).toIso8601String(),
          'editor_overlays': [{'kind': 'background', 'color': i == 2 ? 2 : 0}, {'kind': 'text', 'text': i == 2 ? 'Akşam koşusu bitti' : 'Maç günü', 'x': .5, 'y': .35, 'scale': 1, 'rotation': 0, 'color': 0xFFFDECCD, 'filled': true}, if (i == 2) {'kind': 'workout', 'text': '8,4 km', 'data': {'value': '8,4 km', 'label': 'Akşam koşusu, 42 dakika'}, 'x': .35, 'y': .8, 'scale': 1, 'rotation': 0}]},
    ],
    'direct_messages': [
      {'id': 'm1', 'sender_id': emre, 'receiver_id': ben, 'body': 'Yarın akşam halı saha var, bir kişi eksiğiz.', 'media_url': '', 'media_type': 'text', 'is_read': true, 'created_at': ago(const Duration(minutes: 30))},
      {'id': 'm2', 'sender_id': emre, 'receiver_id': ben, 'body': 'Orta sahaya gelir misin?', 'media_url': '', 'media_type': 'text', 'is_read': true, 'created_at': ago(const Duration(minutes: 29))},
      {'id': 'm3', 'sender_id': ben, 'receiver_id': emre, 'body': 'Gelirim. Saat kaçta?', 'media_url': '', 'media_type': 'text', 'is_read': true, 'created_at': ago(const Duration(minutes: 20))},
      {'id': 'm4', 'sender_id': emre, 'receiver_id': ben, 'body': 'baseball://post/${post(2)}\nBunu gördün mü?', 'media_url': '', 'media_type': 'text', 'is_read': true, 'created_at': ago(const Duration(minutes: 10))},
      {'id': 'm5', 'sender_id': ben, 'receiver_id': emre, 'body': 'Tamamdır, oradayım.', 'media_url': '', 'media_type': 'text', 'is_read': true, 'created_at': ago(const Duration(minutes: 3))},
      {'id': 'm6', 'sender_id': selin, 'receiver_id': ben, 'body': 'Pazar koşusuna geliyor musun?', 'media_url': '', 'media_type': 'text', 'is_read': false, 'created_at': ago(const Duration(minutes: 1))},
    ],
    'notifications': [
      {'id': 'n1', 'user_id': ben, 'actor_id': emre, 'type': 'like', 'post_id': post(4), 'message': 'gönderini beğendi', 'is_read': false, 'created_at': ago(const Duration(minutes: 4))},
      {'id': 'n2', 'user_id': ben, 'actor_id': selin, 'type': 'comment', 'post_id': post(4), 'message': 'yorum yaptı: Harika gidiyorsun', 'is_read': false, 'created_at': ago(const Duration(hours: 1))},
      {'id': 'n4', 'user_id': ben, 'actor_id': selin, 'type': 'like', 'post_id': post(4), 'message': 'gönderini beğendi', 'is_read': true, 'created_at': ago(const Duration(minutes: 9))},
      {'id': 'n5', 'user_id': ben, 'actor_id': null, 'type': 'goal', 'post_id': null, 'message': 'Aston Villa gol attı: Aston Villa 2–1 Leeds United, 61. dk', 'is_read': false, 'created_at': ago(const Duration(minutes: 7))},
      {'id': 'n3', 'user_id': ben, 'actor_id': burak, 'type': 'follow', 'post_id': null, 'message': 'seni takip etmeye başladı', 'is_read': true, 'created_at': ago(const Duration(days: 1))},
    ],
    'communities': [
      {'id': 'k1', 'name': 'Denizli Halı Saha', 'slug': 'denizli', 'description': 'Her salı ve perşembe maç yapıyoruz. Eksik oyuncu olunca buraya yazın.', 'sport': 'Futbol', 'created_by': ben, 'created_at': ago(const Duration(days: 9)), 'is_hidden': false, 'is_private': false, 'avatar_url': '', 'cover_url': ''},
      {'id': 'k2', 'name': 'Pamukkale Koşucuları', 'slug': 'kosu', 'description': '', 'sport': 'Koşu ve atletizm', 'created_by': selin, 'created_at': ago(const Duration(days: 3)), 'is_hidden': false, 'is_private': true, 'avatar_url': ''},
    ],
    'community_members': [
      {'community_id': 'k1', 'user_id': ben, 'role': 'owner', 'status': 'active', 'created_at': ago(const Duration(days: 9))},
      {'community_id': 'k1', 'user_id': emre, 'role': 'member', 'status': 'active', 'created_at': ago(const Duration(days: 8))},
      {'community_id': 'k1', 'user_id': burak, 'role': 'member', 'status': 'pending', 'created_at': ago(const Duration(days: 1))},
    ],
    'community_messages': [
      {'id': 'g1', 'community_id': 'k1', 'user_id': emre, 'body': 'Salı akşamı 21.00 uygun mu?', 'created_at': ago(const Duration(hours: 3)), 'edited_at': null},
      {'id': 'g2', 'community_id': 'k1', 'user_id': ben, 'body': '↪ Emre Mutlu: Salı akşamı 21.00 uygun mu?\nBana uyar, sahayı ben ayırtırım.', 'created_at': ago(const Duration(hours: 2)), 'edited_at': null},
      {'id': 'g3', 'community_id': 'k1', 'user_id': emre, 'body': 'Süper. Bir kaleci eksiğiz, tanıdığı olan yazsın @buraktan', 'created_at': ago(const Duration(hours: 1)), 'edited_at': ago(const Duration(minutes: 50))},
    ],
    'content_collections': [{'id': 'kl1', 'user_id': ben, 'name': 'Serbest vuruşlar', 'icon': '', 'created_at': ago(const Duration(days: 2))}],
    'content_drafts': [{'id': 't1', 'user_id': ben, 'kind': 'post', 'payload': {'content': 'Sezonun ilk maçı için hazırlık notları'}, 'scheduled_for': null, 'created_at': ago(const Duration(hours: 5)), 'updated_at': ago(const Duration(hours: 5))}, {'id': 't2', 'user_id': ben, 'kind': 'reel', 'payload': {'caption': ''}, 'scheduled_for': null, 'created_at': ago(const Duration(days: 1)), 'updated_at': ago(const Duration(days: 1))}],
    'close_friends': [{'owner_id': ben, 'friend_id': emre, 'created_at': ago(const Duration(days: 1))}],
    'post_tags': [for (final t in ['süperlig', 'halısaha', 'koşu', 'süperlig']) {'tag': t, 'post_id': post(1), 'created_at': ago(const Duration(hours: 1))}],
    'post_collaborators': [{'post_id': post(1), 'user_id': ben, 'invited_by': emre, 'status': 'pending', 'created_at': ago(const Duration(hours: 2))}],
    'support_tickets': [{'id': 'd1', 'user_id': ben, 'category': 'Hata bildirimi', 'subject': 'Video yüklenmiyor', 'body': 'Uzun videolarda ilerleme çubuğu duruyor.', 'status': 'waiting_user', 'report_id': null, 'created_at': ago(const Duration(days: 1)), 'last_message_at': ago(const Duration(hours: 1))}],
    'story_highlights': [{'id': 'o1', 'user_id': ben, 'title': 'Maç günleri', 'cover_url': null, 'created_at': ago(const Duration(days: 4))}, {'id': 'o2', 'user_id': emre, 'title': 'Halı saha', 'cover_url': null, 'created_at': ago(const Duration(days: 4))}],
    'story_highlight_items': [{'highlight_id': 'o1', 'story_id': story(2), 'position': 0}, {'highlight_id': 'o2', 'story_id': story(1), 'position': 0}],
    'user_game_stats': [{'user_id': ben, 'xp': 1240, 'bp': 385, 'streak': 4, 'best_reaction_ms': 241, 'quiz_best': 4, 'games_played': 12, 'profile_theme': 'night_stand', 'avatar_frame': 'classic', 'team_badge': 'fb_badge', 'featured_player_card': ''}],
    'monetization': [{'id': true, 'sponsors_on': false, 'sponsor_every': 8, 'plus_on': false}],
    'sponsors': [{'id': 'sp1', 'advertiser': 'Deneme Halı Saha', 'body': 'Akşam maçına yer ayır.', 'image_url': '', 'button': 'Ara', 'target': 'tel:02580000000', 'places': ['akis', 'video'], 'starts_on': DateTime.now().subtract(const Duration(days: 3)).toIso8601String().substring(0, 10), 'ends_on': DateTime.now().add(const Duration(days: 20)).toIso8601String().substring(0, 10), 'active': true, 'note': 'Deneme anlaşması'}],
    'extra_matches': [
      {'id': 'em1', 'competition': 'Süper Kupa', 'round': 'Yarı final', 'home': 'Trabzonspor', 'away': 'Fenerbahçe', 'venue': 'Gürsel Aksel Stadı, İzmir', 'starts_at': DateTime.now().toUtc().add(const Duration(days: 9)).toIso8601String(), 'phase': 'pre', 'phase_at': DateTime.now().toUtc().toIso8601String(), 'home_score': 0, 'away_score': 0},
      {'id': 'em2', 'competition': 'Süper Kupa', 'round': 'Final', 'home': 'Galatasaray / Konyaspor', 'away': 'Trabzonspor / Fenerbahçe', 'venue': 'Antalya Stadı, Antalya', 'starts_at': DateTime.now().toUtc().add(const Duration(days: 13)).toIso8601String(), 'phase': 'pre', 'phase_at': DateTime.now().toUtc().toIso8601String(), 'home_score': 0, 'away_score': 0},
    ],
    'user_favorite_teams': [{'user_id': ben, 'team': 'Aston Villa'}],
  }, rpc: {
    'feed_meta': (a) => [for (final id in a['p_ids'] as List) {'post_id': id, 'likes': id == post(1) ? 128 : id == post(2) ? 25 : 3, 'comments': id == post(2) ? 3 : id == post(1) ? 12 : 0, 'reposts': id == post(2) ? 4 : 0, 'liked': id == post(1), 'reposted': false, 'saved': id == post(2)}],
    'username_available': (_) => true,
    'profile_stats': (a) => a['p_user'] == ben
        ? {'posts': 1, 'followers': 1, 'following': 2, 'follows_me': false, 'mutual': <Object>[], 'mutual_count': 0}
        : {'posts': 1, 'followers': 148, 'following': 96, 'follows_me': true, 'mutual': [{'id': 'x1', 'name': 'Ayşe Demir', 'avatar': ''}, {'id': 'x2', 'name': 'Can Aksoy', 'avatar': ''}], 'mutual_count': 5},
    'quiz_start': (_) => {'round': 'r1', 'questions': [for (var i = 0; i < 3; i++) {'q': '100 metreyi 9,58 saniyede koşan atlet kim?', 'options': ['Tyson Gay', 'Usain Bolt', 'Yohan Blake', 'Carl Lewis'], 'fresh': i < 2, 'today': false}]},
    'quiz_answer': (a) => {'correct': a['p_choice'] == 'Usain Bolt', 'answer': 'Usain Bolt', 'score': (a['p_index'] as int) + 1, if (a['p_index'] == 2) ...{'done': true, 'bp': 0, 'xp': 16, 'fresh': 2}},
    'game_start': (_) => 'oturum',
    'staff_game_open': (_) => null,
    'game_finish': (_) => {'bp': 3, 'xp': 18, 'best': 12, 'record': false},
    'my_game_bests': (_) => [{'game': 'penalti', 'best': 12, 'plays': 5}],
    'game_board': (_) => [{'place': 1, 'user_id': emre, 'name': 'Emre Mutlu', 'avatar': '', 'score': 17, 'is_me': false}, {'place': 2, 'user_id': ben, 'name': 'Furkan Karakaya', 'avatar': '', 'score': 12, 'is_me': true}],
    'shop': (_) => {
          'bp': 385,
          'ends_at': DateTime.now().toUtc().add(const Duration(days: 4, hours: 3)).toIso8601String(),
          'items': [
            for (final m in RegExp(r"^  (?:values )?\('(\w+)','(\w+)','([^']+)','([^']+)','(\w+)',(\d+),(\w+),", multiLine: true).allMatches(File('supabase/migrations/20261228110000_ekonomi_magaza.sql').readAsStringSync()))
              if (m[7] == 'false')
                {'code': m[1], 'slot': m[2], 'name': m[3], 'desc': m[4], 'rarity': m[5], 'price': magazaVitrini.contains(m[1]) ? int.parse(m[6]!) * 3 ~/ 4 : int.parse(m[6]!), 'full': int.parse(m[6]!), 'deal': magazaVitrini.contains(m[1]), 'plus': false, 'owned': m[6] == '0' || const {'fb_badge', 'dikis_frame', 'mac_gecesi_theme'}.contains(m[1])},
          ],
        },
    'shop_buy': (_) => {'ok': true, 'already': false, 'bp': 285},
    'shop_wear': (_) => null,
    'claim_missions': (_) => 5,
    'my_missions': (_) => [
          {'id': 'daily_login', 'title': 'Bugün uygulamaya gir', 'weekly': false, 'now': 1, 'goal': 1, 'reward': 5, 'taken': false},
          {'id': 'daily_quiz', 'title': 'Bir soru turunda 3 doğru yap', 'weekly': false, 'now': 2, 'goal': 3, 'reward': 10, 'taken': false},
          {'id': 'weekly_games', 'title': '10 oyun oyna', 'weekly': true, 'now': 10, 'goal': 10, 'reward': 40, 'taken': true},
          {'id': 'social_post', 'title': '3 gönderi paylaş', 'weekly': true, 'now': 1, 'goal': 3, 'reward': 30, 'taken': false},
        ],
    'staff_posts': (a) => [
          {'id': post(3), 'created_at': ago(const Duration(hours: 5)), 'text': 'Son dakika basketi. Kaleci hâlâ topu arıyor.', 'media_type': 'video', 'image': '', 'photos': 0, 'allow_comments': true, 'comments_locked': false, 'likes_hidden': false, 'edited_at': null, 'username': 'buraktan', 'display_name': 'Burak Tan', 'comments': 4, 'likes': 12, 'last_edit': null},
          {'id': post(1), 'created_at': ago(const Duration(hours: 7)), 'text': 'Bu tribünde maç izlemek başka.', 'media_type': 'image', 'image': '$yerel/a.jpg', 'photos': 2, 'allow_comments': false, 'comments_locked': false, 'likes_hidden': true, 'edited_at': ago(const Duration(hours: 1)), 'username': 'emremutlu', 'display_name': 'Emre Mutlu', 'comments': 2, 'likes': 31, 'last_edit': ['fotograf_kaldirildi', 'yorum_kapandi']},
        ],
    'staff_lock_comments': (_) => null,
    'staff_shop': (_) => {
          'points': 4120,
          'items': [for (final (c, s, n, p, w) in const [('streak_frame', 'cerceve', 'Seri Halkası', 150, 150), ('fire_frame', 'cerceve', 'Ateş Serisi', 950, 710), ('konfeti_theme', 'kapak', 'Kupa Konfetisi', 2200, 1650), ('kupa_badge', 'rozet', 'Kupa', 600, 450), ('altin_card', 'kart', 'Altın Kart', 1600, 1200)]) {'code': c, 'slot': s, 'name': n, 'price': p, 'now': w, 'rarity': 'nadir', 'active': c != 'streak_frame', 'plus': false, 'sold': 3}],
          'prizes': [{'week': '2026-12-21', 'game': 'penalti', 'place': 1, 'bp': 100, 'name': 'Emre Mutlu'}],
        },
    'staff_shop_set': (_) => null,
    'staff_points': (a) => 385 + (a['p_amount'] as int),
    'staff_quiz': (_) => {'total': 214, 'rows': [{'id': 'q1', 'question': '100 metreyi 9,58 saniyede koşan atlet kim?', 'answer': 'Usain Bolt', 'wrong': ['Tyson Gay', 'Yohan Blake', 'Carl Lewis'], 'expires_at': null, 'created_at': ago(const Duration(days: 1))}]},
    'staff_quiz_save': (_) => 'q2',
    'staff_scores': (_) => [{'id': 's1', 'score': 24, 'bp': 10, 'finished_at': ago(const Duration(hours: 3)), 'seconds': 71, 'name': 'Emre Mutlu', 'user_id': emre}],
    'staff_score_delete': (_) => null,
    'community_overview': (_) => {
          'k1': {'members': 2, 'faces': [{'name': 'Furkan Karakaya', 'avatar': ''}, {'name': 'Emre Mutlu', 'avatar': ''}], 'last': {'body': 'Süper. Bir kaleci eksiğiz', 'by': 'Emre Mutlu', 'at': ago(const Duration(hours: 1)), 'mine': false}, 'event': null},
          'k2': {'members': 14, 'faces': [for (final n in ['Selin Aksoy', 'Ayşe Demir', 'Can Aksoy', 'Burak Tan']) {'name': n, 'avatar': ''}], 'last': null, 'event': null},
        },
    'community_feed': (a) => [
          if (a['p_kind'] != 'event') {'id': 'i3', 'user_id': emre, 'author': 'Emre Mutlu', 'avatar': '', 'frame': '', 'kind': 'poll', 'body': 'Perşembe maçı kaçta olsun?', 'media_urls': <String>[], 'options': ['20.00', '21.00', '22.00'], 'closed': false, 'pinned': true, 'created_at': ago(const Duration(hours: 5)), 'mine': 1, 'comments': 3, 'votes': {'1': 4, '0': 1}},
          {'id': 'i1', 'user_id': ben, 'author': 'Furkan Karakaya', 'avatar': '', 'frame': 'fb_frame', 'kind': 'event', 'body': 'Salı halı saha maçı', 'media_urls': <String>[], 'options': <String>[], 'starts_at': DateTime(DateTime.now().year + 1, 1, 5, 21).toUtc().toIso8601String(), 'place': 'Pamukkale Spor Tesisleri', 'capacity': 14, 'closed': false, 'pinned': false, 'created_at': ago(const Duration(hours: 2)), 'mine': null, 'comments': 0, 'votes': {'1': 2, '0': 1}, 'going': [{'id': emre, 'name': 'Emre Mutlu', 'avatar': ''}, {'id': selin, 'name': 'Selin Aksoy', 'avatar': ''}]},
          if (a['p_kind'] != 'event') {'id': 'i2', 'user_id': selin, 'author': 'Selin Aksoy', 'avatar': '', 'frame': '', 'kind': 'post', 'body': 'Geçen haftaki maçtan. Herkese teşekkürler, çok güzeldi!', 'media_urls': ['$yerel/a.jpg'], 'media_ratio': 1.15, 'options': <String>[], 'closed': false, 'pinned': false, 'created_at': ago(const Duration(days: 2)), 'mine': 1, 'comments': 2, 'votes': {'1': 6}},
        ],
    'community_vote': (_) => 1,
    'community_pin': (_) => null,
    'community_event_people': (_) => [{'id': emre, 'name': 'Emre Mutlu', 'avatar': ''}, {'id': selin, 'name': 'Selin Aksoy', 'avatar': ''}],
    'team_fans': (_) => {'count': 128, 'faces': [{'id': emre, 'name': 'Emre Mutlu', 'avatar': ''}, {'id': selin, 'name': 'Selin Aksoy', 'avatar': ''}]},
    'culture_stats': (_) => {'creed': {'people': 9, 'rating': 4.5, 'votes': 6}, 'senna': {'people': 12, 'rating': 4.8, 'votes': 10}, 'haikyuu': {'people': 21, 'rating': 4.6, 'votes': 14}},
    'staff_communities': (_) => [{'id': 'k1', 'name': 'Denizli Halı Saha', 'owner': 'Furkan Karakaya', 'is_private': false, 'members': 2, 'items': 3, 'messages': 3, 'avatar_url': ''}],
    'staff_community_delete': (_) => null,
    'blocked_songs': (_) => <String>[],
    'staff_music': (_) => {'used': [{'url': 'https://sarki.test/1', 'title': 'Neon Tribün', 'artist': 'Deniz Kaya', 'license': 'CC BY 4.0', 'uses': 3, 'featured': false}], 'featured': [{'url': 'https://sarki.test/2', 'title': 'Son Dakika', 'artist': 'The Northern Ends', 'license': 'CC0'}], 'blocked': <Object>[]},
    'staff_song_feature': (_) => null,
    'staff_song_block': (_) => 3,
    'mfa_ok': (_) => true,
    'my_monetization': (_) => {'plus': false, 'plus_until': null, 'plus_on': false, 'every': 8, 'sponsors': <Object>[]},
    'is_plus': (_) => false,
    'sponsor_event': (_) => null,
    'sponsor_report': (_) => [{'sponsor_id': 'sp1', 'views': 1240, 'people': 610, 'clicks': 37, 'hides': 4}],
    'my_dm_requests': (_) => <Object>[],
    'my_sessions': (_) => [
      {'id': 's1', 'created_at': ago(const Duration(days: 3)), 'last_seen': ago(const Duration(minutes: 1)), 'agent': 'Dart/3.9', 'is_current': true},
      {'id': 's2', 'created_at': ago(const Duration(days: 9)), 'last_seen': ago(const Duration(days: 2)), 'agent': 'Dart/3.9', 'is_current': false},
    ],
    'my_referral_code': (_) => 'A7F3C21E',
    'community_counts': (_) => [{'community_id': 'k1', 'members': 2}, {'community_id': 'k2', 'members': 14}],
    'my_founding_fan': (_) => {'founder': false},
  }, pages: {
    'summary?event=': {
      'boxscore': {'teams': [
        {'homeAway': 'home', 'team': {'id': '101'}, 'statistics': [for (final e in _stats({'Possession': '58.9', 'SHOTS': '19', 'ON GOAL': '6', 'Blocked Shots': '7', 'Corner Kicks': '5', 'Offsides': '1', 'Passes': '570', 'Accurate Passes': '499', 'Saves': '4', 'Fouls': '9', 'Yellow Cards': '3', 'Red Cards': '0'}).entries) {'name': e.key, 'label': e.key, 'displayValue': e.value}]},
        {'homeAway': 'away', 'team': {'id': '201'}, 'statistics': [for (final e in _stats({'Possession': '41.1', 'SHOTS': '9', 'ON GOAL': '4', 'Blocked Shots': '1', 'Corner Kicks': '5', 'Offsides': '2', 'Passes': '394', 'Accurate Passes': '330', 'Saves': '5', 'Fouls': '13', 'Yellow Cards': '2', 'Red Cards': '0'}).entries) {'name': e.key, 'label': e.key, 'displayValue': e.value}]},
      ]},
      'header': {'competitions': [{'status': {'type': {'state': 'in', 'description': 'Second Half', 'shortDetail': "64'"}}, 'competitors': [
        {'homeAway': 'home', 'id': '101', 'score': '2', 'team': {'id': '101', 'displayName': 'Aston Villa'}},
        {'homeAway': 'away', 'id': '201', 'score': '1', 'team': {'id': '201', 'displayName': 'Leeds United'}},
      ]}]},
      'keyEvents': [
        {'type': {'type': 'kickoff', 'text': 'Kickoff'}, 'clock': {'displayValue': ''}, 'text': ''},
        {'type': {'type': 'goal', 'text': 'Goal'}, 'clock': {'displayValue': "12'"}, 'scoringPlay': true, 'team': {'id': '101'}, 'text': 'Goal!', 'participants': [{'athlete': {'displayName': 'Ollie Watkins'}}, {'athlete': {'displayName': 'Morgan Rogers'}}]},
        {'type': {'type': 'yellow-card', 'text': 'Yellow Card'}, 'clock': {'displayValue': "31'"}, 'team': {'id': '201'}, 'text': 'Melvin Bard (Leeds United) is shown the yellow card for a bad foul.'},
        {'type': {'type': 'goal', 'text': 'Goal'}, 'clock': {'displayValue': "44'"}, 'scoringPlay': true, 'team': {'id': '201'}, 'text': 'Goal!', 'participants': [{'athlete': {'displayName': 'Noah Okafor'}}]},
        {'type': {'type': 'halftime', 'text': 'Halftime'}, 'clock': {'displayValue': "45'"}, 'text': ''},
        {'type': {'type': 'substitution', 'text': 'Substitution'}, 'clock': {'displayValue': "58'"}, 'team': {'id': '101'}, 'text': 'Substitution, Aston Villa. Leon Bailey replaces John McGinn.'},
        {'type': {'type': 'penalty---scored', 'text': 'Penalty - Scored'}, 'clock': {'displayValue': "61'"}, 'scoringPlay': true, 'team': {'id': '101'}, 'text': 'Goal!', 'participants': [{'athlete': {'displayName': 'Youri Tielemans'}}]},
      ],
      'rosters': [{'homeAway': 'home', 'formation': '4-2-3-1', 'team': {'id': '101', 'displayName': 'Aston Villa'}, 'roster': lineup}, {'homeAway': 'away', 'formation': '4-3-3', 'team': {'id': '201', 'displayName': 'Leeds United'}, 'roster': lineup}],
    },
    '/standings': {'children': [{'name': 'Premier League', 'standings': {'entries': [
      for (final (i, x) in [('Arsenal'), ('Aston Villa'), ('Manchester City'), ('Chelsea'), ('Liverpool'), ('Brighton & Hove Albion'), ('Leeds United')].indexed)
        {'team': {'displayName': x}, 'stats': [for (final (k, v) in [('rank', '${i + 1}'), ('gamesPlayed', '16'), ('wins', '${11 - i}'), ('ties', '4'), ('losses', '${1 + i}'), ('pointDifferential', '+${14 - i}'), ('points', '${37 - i * 3}')]) {'name': k, 'displayValue': v}]},
    ]}}]},
    'soccer/eng.1/scoreboard': {'events': [_event('1', 'Aston Villa', 'Leeds United', '2', '1', 'in', "64'", const Duration(hours: -1)), _event('2', 'Coventry City', 'Chelsea', '', '', 'pre', '', const Duration(minutes: 20)), _event('3', 'Manchester United', 'Nottingham Forest', '1', '3', 'post', 'FT', const Duration(hours: -3))]},
    'soccer/por.1/scoreboard': {'events': [_event('4', 'Santa Clara', 'Estrela', '', '', 'pre', '', const Duration(minutes: 30))]},
    '/scoreboard': {'events': <Object>[]},
    'eventsnextleague': {'events': <Object>[]},
    'teams/362/schedule?fixture': {'events': [_program('p1', 'Aston Villa', 'Arsenal', null, null, 'pre', const Duration(days: 4)), _program('p2', 'Everton', 'Aston Villa', null, null, 'pre', const Duration(days: 9))]},
    'teams/362/schedule': {'events': [_program('p3', 'Aston Villa', 'Fulham', '3', '1', 'post', const Duration(days: -3)), _program('p4', 'Chelsea', 'Aston Villa', '2', '2', 'post', const Duration(days: -9)), _program('p5', 'Liverpool', 'Aston Villa', '2', '0', 'post', const Duration(days: -16))]},
    'eng.1/teams': _takimlar(const [('362', 'Aston Villa', '7a003c'), ('359', 'Arsenal', 'e20520'), ('363', 'Chelsea', '144992'), ('364', 'Liverpool', 'd11317')]),
    'api.openverse.org': {'result_count': 2, 'page_count': 1, 'results': [
      for (final (i, ad, kisi, lisans, tur, sure) in const [(1, 'Neon Tribün', 'Deniz Kaya', 'by', 'mp32', 184000), (2, 'Son Dakika', 'The Northern Ends', 'cc0', 'mp3', 203000), (3, 'Düdük', 'x', 'by', 'mp3', 2000), (4, 'Paylaşılmaz', 'y', 'by-nc', 'mp3', 90000)])
        {'id': '$i', 'title': ad, 'creator': kisi, 'license': lisans, 'license_version': '4.0', 'license_url': 'https://creativecommons.org/licenses/by/4.0/', 'url': 'https://sarki.test/$i', 'duration': sure, 'filetype': tur, 'source': 'jamendo', 'foreign_landing_url': 'https://sarki.test/s/$i', 'thumbnail': ''},
    ]},
    'tur.1/teams': _takimlar(const [('436', 'Fenerbahce', 'ffff00'), ('432', 'Galatasaray', 'aa0031'), ('1895', 'Besiktas', 'ffffff'), ('997', 'Trabzonspor', '5699eb'), ('789', 'Goztepe', '000000'), ('7914', 'Istanbul Basaksehir', 'ff6600')]),
    '/teams?limit': {'sports': <Object>[]},
    'eventsday': {'events': <Object>[]},
    'ergast': {'MRData': {'RaceTable': {'Races': [{'raceName': 'Avustralya Grand Prix', 'date': '2027-03-07', 'time': '04:00:00Z', 'Circuit': {'circuitName': 'Albert Park'}}]}}},
    'news-proxy': {'items': <Object>[]},
  });
}

Map<String, Object> _takimlar(List<(String, String, String)> t) => {'sports': [{'leagues': [{'teams': [for (final (id, ad, renk) in t) {'team': {'id': id, 'displayName': ad, 'color': renk, 'logos': <Object>[]}}]}]}]};

/// Takım programı sayfasının biçimi: skor ve durum iç içe gelir.
Map<String, Object?> _program(String id, String ev, String dep, String? a, String? b, String durum, Duration fark) => {
      'id': id, 'date': DateTime.now().toUtc().add(fark).toIso8601String(), 'league': {'slug': 'eng.1'},
      'competitions': [{'status': {'type': {'state': durum, 'completed': durum == 'post', 'shortDetail': durum == 'post' ? 'FT' : '', 'description': durum == 'post' ? 'Full Time' : 'Scheduled'}}, 'competitors': [{'homeAway': 'home', 'team': {'displayName': ev, 'logos': <Object>[]}, if (a != null) 'score': {'value': 1.0, 'displayValue': a}}, {'homeAway': 'away', 'team': {'displayName': dep, 'logos': <Object>[]}, if (b != null) 'score': {'value': 1.0, 'displayValue': b}}]}],
    };
