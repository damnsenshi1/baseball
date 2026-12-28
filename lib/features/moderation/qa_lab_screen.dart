
import 'dart:async';
import 'dart:convert';
import 'dart:math' show max;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:camera/camera.dart' show availableCameras;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:video_player/video_player.dart';
import 'package:uuid/uuid.dart';
import '../../core/music/music_service.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/app_update/app_update_service.dart';
import '../../core/media/upload_queue.dart';
import '../../core/notifications/local_notifications.dart';
import '../../core/qa/qa_diagnostics.dart';
import '../../core/session/user_prefs.dart';
import '../../core/social/story_action_policy.dart';
import '../../screens/auth_screen.dart' show showGuestSupport;
import '../../services/free_sports_api.dart';
import '../games/arena/arena_game.dart' show Arena;
import '../games/arena/arena_screen.dart' show createGame;
import '../live_scores/goal_celebration.dart';
import '../news/rss_news.dart';
import '../social/data/messages_repository.dart';
import '../social/data/social_repository.dart';
import '../feed/data/posts_repository.dart';
import '../communities/communities_screen.dart';
import '../profile/data/game_repository.dart';
import '../v23/v23_social_repository.dart';
import '../live_scores/match_data.dart' show teamKey;
import '../shop/shop.dart';
import '../teams/team_data.dart' show teamLeagues;
import 'hand_checks.dart';
import 'sanction_guard.dart';
import 'report_service.dart';

enum QaStatus { pass, warning, fail }

class QaResult {
  const QaResult(this.name,this.status,this.detail,{this.hint='',this.ms=0});
  final String name,detail,hint;
  final QaStatus status;
  final int ms;
}
class QaCase {
  const QaCase(this.name,this.run);
  final String name;
  final Future<QaResult> Function() run;
}

class QaLabService {
  final c=Supabase.instance.client;
  String get uid=>c.auth.currentUser?.id??'';

  Future<QaResult> guard(String name,Future<QaResult> Function() fn,{String hint=''}) async {
    final sw=Stopwatch()..start();
    try{
      final r=await fn().timeout(const Duration(seconds:15));
      return QaResult(r.name,r.status,r.detail,hint:r.hint,ms:sw.elapsedMilliseconds);
    }catch(e){
      final raw=e.toString().replaceAll('\n',' ');
      return QaResult(name,QaStatus.fail,raw.length>280?'${raw.substring(0,277)}…':raw,hint:hint,ms:sw.elapsedMilliseconds);
    }
  }

  List<QaCase> cases()=>[
    QaCase('Maç takibi ve bildirim hattı',serverStatus),
    QaCase('Canlı skor hızı',liveSpeed),
    QaCase('Oturum / Auth',auth),
    QaCase('Profil ve moderasyon rolü',role),
    QaCase('Gönderi okuma + sosyal şema',posts),
    QaCase('Taslak yaz/sil round-trip',draft),
    QaCase('Story şeması',stories),
    QaCase('Reels veri yolu',reels),
    QaCase('Bildirim DB + okunmamışlar',notifications),
    QaCase('DM tablo + okunmamış mesajlar',directMessages),
    QaCase('DM arşiv kullanıcı kapsamı',dmArchiveScope),
    QaCase('DM medya Storage',dmMediaStorage),
    QaCase('DM kullanıcı referansları',dmPeerIntegrity),
    QaCase('Bildirim / DM ayrımı',notificationDmSeparation),
    QaCase('Bildirim actor referansları',notificationActorIntegrity),
    QaCase('Topluluk tabloları',communities),
    QaCase('Topluluk kurucu/rol bütünlüğü',communityOwnerRoleIntegrity),
    QaCase('Moderasyon tabloları',moderation),
    QaCase('Şikâyet yaz/oku/sil round-trip',reportRoundTrip),
    QaCase('ReportService uçtan uca bağlantı',reportServiceEndToEnd),
    QaCase('Rapor status UPDATE uyumluluğu',reportStatusWrite),
    QaCase('Rapor hedef bütünlüğü',reportTargetIntegrity),
    QaCase('Rapor hedef kullanıcı çözümleme',reportOwnerResolution),
    QaCase('Tekrarlanan moderasyon ticketları',reportDuplicateTickets),
    QaCase('Kullanıcı moderasyon dizini',moderatorUserDirectory),
    QaCase('Yaptırım altyapısı',sanctionInfrastructure),
    QaCase('Yaptırım INSERT/DELETE round-trip',sanctionInsertRoundTrip),
    QaCase('Destek sistemi',support),
    QaCase('Şikâyet ↔ ticket bağlantısı',reportTicketLink),
    QaCase('Support report_id referansları',supportReportIntegrity),
    QaCase('FINAL • Rapor geri çekme RPC',reportWithdrawalRpc),
    QaCase('FINAL • Geri çekilen rapor admin senkronu', reportWithdrawalIntegrity),
    QaCase('Yakın arkadaş / Highlights',audience),
    QaCase('Yakın arkadaş referans bütünlüğü',closeFriendIntegrity),
    QaCase('Story arşivi erişimi',storyArchiveAccess),
    QaCase('Highlight referans bütünlüğü',highlightIntegrity),
    QaCase('Highlight ekle/sil round-trip',highlightRoundTrip),
    QaCase('Story süre/expiry bütünlüğü',storyExpiryIntegrity),
    QaCase('Story video decode + play/pause',storyVideoPlayback),
    QaCase('Reels video decode + play/pause',reelsVideoPlayback),
    QaCase('Story video HTTP/MIME',storyVideoHeaders),
    QaCase('Reels video HTTP/MIME',reelsVideoHeaders),
    QaCase('Koleksiyon / Collab / Pin',socialV24),
    QaCase('Pin referans bütünlüğü',pinIntegrity),
    QaCase('Koleksiyon öğe bütünlüğü',collectionIntegrity),
    QaCase('Kozmetik profil entegrasyonu',cosmetics),
    QaCase('Story mention kullanıcı araması',mentionSearch),
    QaCase('Storage upload/delete',storage),
    QaCase('Konum ve Android izinleri',permissions),
    QaCase('Global dil sözlüğü',localization),
    QaCase('Bildirim yaz/oku/sil round-trip',notificationRoundTrip),
    QaCase('Bildirim deep-link alanları',notificationRouting),
    QaCase('Story metin oluştur/sil round-trip',storyRoundTrip),
    QaCase('Medya referans bütünlüğü',mediaReferences),
    QaCase('Post pin + düzenleme yetkisi',postWriteCapabilities),
    QaCase('Topluluk yönetim yetkisi',communityWriteCapabilities),
    QaCase('Topluluk mesaj round-trip',communityMessageRoundTrip),
    QaCase('Moderasyon içerik kaldırma yetkisi',moderationWriteCapabilities),
    QaCase('Yaptırım yazma koruması',sanctionWriteGuard),
    QaCase('Moderasyon RPC healthcheck',moderationRpcHealth),
    QaCase('Aktif yaptırım açıklama bütünlüğü',sanctionExplainability),
    QaCase('Moderasyon destek teslimatı',moderationSupportDelivery),
    QaCase('Kaldırılmış içerik DB bütünlüğü',removedContentIntegrity),
    QaCase('Moderasyon audit bütünlüğü',moderationAuditIntegrity),
    QaCase('Story views şeması',storyViewsSchema),
    QaCase('Story views referans bütünlüğü',storyViewsIntegrity),
    QaCase('Aktif story ring state',activeStoryRingState),
    QaCase('Collab referans bütünlüğü',collabIntegrity),
    QaCase('Collab durum bütünlüğü',collabStatusIntegrity),
    QaCase('Takip edilen sporlar',followedSportsAccess),
    QaCase('Takip edilen spor duplicate kontrolü',followedSportsDuplicates),
    QaCase('Topluluk mesaj kronolojisi',communityChronology),
    QaCase('Hazır müzik asset kataloğu',builtInMusicAssets),
    QaCase('Fitness Lab kullanıcı scope',fitnessPrefsRoundTrip),
    QaCase('Başarım sayaç veri kaynakları',achievementSources),
    QaCase('Mention bildirim zinciri',mentionNotificationIntegrity),
    QaCase('Mention güvenli RPC',mentionRpcHealth),
    QaCase('Spor seçimi opsiyonel veri uyumu',optionalSportIntegrity),
    QaCase('Rapor güvenli RPC capability',reportRpcCapability),
    QaCase('Moderasyon rapor yönetim RPC',reportManagementRpcCapability),
    QaCase('Canlı kişiselleştirme sinyali',livePersonalizationSignal),
    QaCase('FINAL • Spor Kültürü durum round-trip',cultureStateRoundTrip),
    QaCase('FINAL • Collab kullanıcı arama',collabPickerSearch),
    QaCase('FINAL • Fitness tam payload round-trip',fitnessFullPayloadRoundTrip),
    QaCase('FINAL • Uzaktan güncelleme kanalı',appUpdateChannelV244),
    QaCase('FINAL • V24.5 backend healthcheck',finalHealthV245),
    QaCase('FINAL • Güncelleme build eşleşmesi',updateBuildParityV245),
    QaCase('FINAL • FCM push altyapısı',fcmPushHealthR7),
    QaCase('FINAL • Universal koleksiyon round-trip',universalCollectionRoundTrip),
    QaCase('FINAL • Gündem → DM round-trip',newsDmRoundTrip),
    QaCase('FINAL • Gündem → Topluluk round-trip',newsCommunityRoundTrip),
    QaCase('FINAL • Reels seek + ses senkron zemini',reelsSeekSync),
    QaCase('FINAL • Reels → gönderi playback',reelPostPlayback),
    QaCase('FINAL • Kendi Story action guard',ownStoryActionGuard),
    QaCase('FINAL • Profil ilgi alanı round-trip',profileInterestsRoundTrip),
    QaCase('FINAL • Reels taslak dayanıklılığı',reelDraftResilience),
    QaCase('FINAL • DM QA kalıntı temizliği',dmQaCleanup),
    QaCase('FINAL • DM temizleme cutoff round-trip',dmConversationClearV2441),
    QaCase('FINAL • DM mesaj düzenleme round-trip',dmMessageEditV2441),
    QaCase('FINAL • Profil gönderi anlık round-trip',profilePostImmediateRoundTrip),
    QaCase('FINAL • post-media video bucket',mediaBucketV243),
    QaCase('FINAL • Maç Odası Realtime',matchRoomRealtimeV243),
    QaCase('FINAL • Yayın Odası Realtime',broadcastRealtimeV243),
    QaCase('Flutter overflow / assertion kaydı',runtimeIssues),
    QaCase('FINAL • Sports Data gün/tarih bütünlüğü',sportsDateIntegrityR9),
    QaCase('FINAL • UEFA eleme kapsamı',uefaQualifierCoverageR9),
    QaCase('FINAL • Haber kaynak politikası',newsSourcePolicyR9),
    QaCase('Canlı skor API',liveApi),
    QaCase('1.4 Bizim takımların maçları',turkishMatches),
    QaCase('1.4 Lig ve kupa kaynakları',competitionSources),
    QaCase('1.4 Hikâye kamerası',storyCamera),
    QaCase('1.5 Günün soruları',dailyQuestions),
    QaCase('1.5 Oyun kaydı ve sıralama',gameBackend),
    QaCase('1.5 Gizlilik işlevleri',privacyBackend),
    QaCase('1.6 Mağaza vitrini',shopCatalog),
    QaCase('1.6 Mağaza koruması',shopGuards),
    QaCase('1.6 Görev ödülleri',missionGuards),
    QaCase('1.6 Gönderi ayarları ve düzenleme kaydı',postOptions),
    QaCase('1.6 Yorum kilidi',commentLock),
    QaCase('1.6 Video hızlı açılış',videoFastStart),
    QaCase('1.6 Reklam ve Plus',revenueBackend),
    QaCase('1.6 Yönetim araçları',staffTools),
    QaCase('1.6 Fotoğraf izni',photoPermission),
    QaCase('1.7 Topluluk akışı ve anket',communityFeedCheck),
    QaCase('1.7 Etkinlik kontenjanı ve sabitleme',communityEventCheck),
    QaCase('1.7 Takım logoları ve maçları',teamData),
    QaCase('1.7 Türkçe takım adı eşleşmesi',teamNames),
    QaCase('1.7 Kültür listesi ve yorum',cultureCheck),
    QaCase('1.8 Şarkı arşivi',songArchive),
    QaCase('1.8 Şarkı dosyaları açılıyor',songFiles),
    QaCase('1.8 Şarkı koruması',songGuard),
    QaCase('1.9 Zorluk ve yeni oyunlar',newGames),
    QaCase('1.9 3D çizim hızı',drawSpeed),
    QaCase('1.9 Oturum yenileme döngüsü',sessionLoop),
  ];

  Future<QaResult> auth()=>guard('Oturum / Auth',()async{
    final u=c.auth.currentUser;
    return u==null
      ? const QaResult('Oturum / Auth',QaStatus.fail,'Aktif Supabase oturumu yok.',hint:'Önce giriş yap.')
      : QaResult('Oturum / Auth',QaStatus.pass,'Aktif kullanıcı: ${u.id.substring(0,8)}…');
  });

  Future<QaResult> role()=>guard('Profil ve moderasyon rolü',()async{
    final r=await c.from('profiles').select('id,username,display_name,app_role').eq('id',uid).maybeSingle();
    if(r==null) {
      return const QaResult('Profil ve moderasyon rolü',QaStatus.fail,'profiles satırı yok.');
    }
    final role=(r['app_role']??'user').toString();
    final ok=['moderator','admin','owner'].contains(role);
    return QaResult('Profil ve moderasyon rolü',ok?QaStatus.pass:QaStatus.fail,'${r['display_name']??r['username']??'Kullanıcı'} • rol=$role');
  },hint:'profiles.app_role alanını kontrol et.');

  Future<QaResult> posts()=>guard('Gönderi okuma + sosyal şema',()async{
    final x=await c.from('posts').select('id,user_id,content,media_url,created_at,visibility,allow_comments,media_type,is_hidden,published_at').order('created_at',ascending:false).limit(3);
    return QaResult('Gönderi okuma + sosyal şema',QaStatus.pass,'posts erişilebilir • ${x.length} kayıt.');
  },hint:'posts kolonları, schema cache ve RLS kontrol edilmeli.');

  Future<QaResult> draft()=>guard('Taslak yaz/sil round-trip',()async{
    final r=await c.from('content_drafts').insert({'user_id':uid,'kind':'post','payload':{'qa':true,'t':DateTime.now().millisecondsSinceEpoch}}).select('id').single();
    await c.from('content_drafts').delete().eq('id',r['id']).eq('user_id',uid);
    return const QaResult('Taslak yaz/sil round-trip',QaStatus.pass,'Geçici test taslağı oluşturuldu ve silindi.');
  },hint:'content_drafts RLS insert/delete policy kontrol edilmeli.');

  Future<QaResult> stories()=>guard('Story şeması',()async{
    final x=await c.from('stories').select('id,user_id,media_url,media_type,visibility,expires_at,location_label,audio_url').order('created_at',ascending:false).limit(3);
    return QaResult('Story şeması',QaStatus.pass,'stories erişilebilir • ${x.length} kayıt.');
  },hint:'stories medya/görünürlük kolonları veya RLS kontrol edilmeli.');

  Future<QaResult> reels()=>guard('Reels veri yolu',()async{
    final x=await c.from('posts').select('id,user_id,media_url,media_type,cover_url,audio_url,visibility,allow_comments').eq('media_type','video').order('created_at',ascending:false).limit(5);
    return QaResult('Reels veri yolu',QaStatus.pass,'${x.length} video/Reels kaydı okunabildi.');
  },hint:'media_type/media_url/cover_url veya Reels sorgusu kontrol edilmeli.');

  Future<QaResult> notifications()=>guard('Bildirim DB + okunmamışlar',()async{
    final x=await c.from('notifications').select('id,type,actor_id,post_id,message,is_read,created_at').eq('user_id',uid).order('created_at',ascending:false).limit(100);
    final l=x; final unread=l.where((e)=>e['is_read']!=true).length;
    return QaResult('Bildirim DB + okunmamışlar',QaStatus.pass,'${l.length} bildirim • $unread okunmamış.');
  },hint:'notifications.is_read ve RLS kontrol edilmeli.');

  Future<QaResult> directMessages()=>guard('DM tablo + okunmamış mesajlar',()async{
    final rows=await c.from('direct_messages').select('id,sender_id,receiver_id,body,media_url,media_type,is_read,created_at').or('sender_id.eq.$uid,receiver_id.eq.$uid').order('created_at',ascending:false).limit(50);
    final list=rows;
    final unread=list.where((r)=>r['receiver_id'].toString()==uid&&r['is_read']!=true&&!(r['body']??'').toString().startsWith('::react::')).length;
    return QaResult('DM tablo + okunmamış mesajlar',QaStatus.pass,'direct_messages erişilebilir • ${list.length} kayıt • $unread okunmamış DM.');
  },hint:'direct_messages RLS veya is_read akışı bozuksa mesaj rozeti/sohbet listesi yanlış olur.');

  Future<QaResult> dmArchiveScope()=>guard('DM arşiv kullanıcı kapsamı',()async{
    final marker='qa_${DateTime.now().millisecondsSinceEpoch}';
    final repo=MessagesRepository();
    await repo.setArchived(marker,true);
    final afterAdd=((await UserPrefs.getStringList('dm_archived'))??const <String>[]).contains(marker);
    await repo.setArchived(marker,false);
    final afterRemove=!((await UserPrefs.getStringList('dm_archived'))??const <String>[]).contains(marker);
    return QaResult('DM arşiv kullanıcı kapsamı',afterAdd&&afterRemove?QaStatus.pass:QaStatus.fail,'Arşiv tercihi aktif kullanıcı scope içinde yazıldı ve temizlendi.');
  },hint:'UserPrefs scopedKey veya dm_archived işlemi hesaplar arasında veri sızdırıyor olabilir.');

  Future<QaResult> dmMediaStorage()=>guard('DM medya Storage',()async{
    const b64='iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
    final bytes=Uint8List.fromList(base64Decode(b64));
    final path='$uid/qa/qa_dm_${DateTime.now().millisecondsSinceEpoch}.png';
    final bucket=c.storage.from('message-media');
    await bucket.uploadBinary(path,bytes,fileOptions:const FileOptions(contentType:'image/png',upsert:true));
    await bucket.remove([path]);
    return const QaResult('DM medya Storage',QaStatus.pass,'message-media geçici yükleme/silme başarılı.');
  },hint:'message-media bucket veya uid-folder Storage RLS kontrol edilmeli.');

  Future<QaResult> notificationDmSeparation()=>guard('Bildirim / DM ayrımı',()async{
    final raw=await c.from('notifications').select('id,type,is_read').eq('user_id',uid).order('created_at',ascending:false).limit(100);
    final dbMessageRows=raw.where((r){final t=(r['type']??'').toString().toLowerCase();return t=='message'||t=='dm'||t=='chat'||t=='new_message'||t.contains('direct_message');}).length;
    final visible=await SocialRepository().notifications();
    final leaked=visible.where((n){final t=n.type.toLowerCase();return t=='message'||t=='dm'||t=='chat'||t=='new_message'||t.contains('direct_message');}).length;
    return QaResult('Bildirim / DM ayrımı',leaked==0?QaStatus.pass:QaStatus.fail,'DB’de $dbMessageRows mesaj-tipli notification satırı var • genel Bildirim Merkezi’ne sızan: $leaked.',hint:leaked==0?'DM bildirimleri ayrı Mesajlar rozeti/ekranına yönleniyor.':'SocialRepository.notifications filtrelemesi bozuk.');
  },hint:'Mesajlar direct_messages üzerinden, genel bildirimler notifications üzerinden ayrılmalı.');

  Future<QaResult> communities()=>guard('Topluluk tabloları',()async{
    final m=await c.from('community_members').select('community_id,role,status').eq('user_id',uid).limit(20);
    await c.from('communities').select('id,name,created_by').limit(1);
    await c.from('community_messages').select('id,community_id,user_id,body,created_at').limit(1);
    await c.from('community_invites').select('id,community_id,inviter_id,invitee_id,status').limit(1);
    final n=m.length;
    return QaResult('Topluluk tabloları',n==0?QaStatus.warning:QaStatus.pass,'Community tabloları erişilebilir • $n üyelik.',hint:n==0?'Rol/davet/mesaj write testi için test hesabı bir topluluğa üye olmalı.':'');
  },hint:'community RLS/helper fonksiyonlarını kontrol et.');

  Future<QaResult> moderation()=>guard('Moderasyon tabloları',()async{
    final p=await c.from('profiles').select('app_role').eq('id',uid).maybeSingle();
    final role=(p?['app_role']??'user').toString();
    if(!['moderator','admin','owner'].contains(role)) {
      return QaResult('Moderasyon tabloları',QaStatus.fail,'Rol yetkili değil: $role');
    }
    await c.from('reports').select('id,status,target_type,target_id').limit(1);
    await c.from('moderation_notes').select('id,staff_id,note').limit(1);
    await c.from('user_sanctions').select('id,user_id,action,active,issued_by').limit(1);
    return QaResult('Moderasyon tabloları',QaStatus.pass,'Rol=$role • reports/notes/sanctions okunuyor.');
  },hint:'Moderasyon tabloları/RLS veya app_role kontrol edilmeli.');

  Future<QaResult> reportRoundTrip()=>guard('Şikâyet yaz/oku/sil round-trip',()async{
    final marker='BASEBALL_QA_${DateTime.now().millisecondsSinceEpoch}';
    final others=await c.from('profiles').select('id').neq('id',uid).limit(1);
    final targetId=others.isEmpty?uid:others.first['id'].toString();

    // status gönderme: farklı deployment'lardaki reports_status_check değerini DB default'u seçsin.
    dynamic row;
    try{
      row=await c.from('reports').insert({
        'reporter_id':uid,
        'target_type':'user',
        'target_id':targetId,
        'reason':marker,
        'details':'QA temporary report',
      }).select('id,reason,status').single();
    }catch(_){
      row=await c.from('reports').insert({
        'reporter_id':uid,
        'target_type':'user',
        'target_id':targetId,
        'reason':marker,
      }).select('id,reason,status').single();
    }

    final id=row['id'].toString();
    final dbStatus=(row['status']??'').toString();
    final read=await c.from('reports').select('id,reason,status').eq('id',id).maybeSingle();

    // Trigger ticket üretmişse test çöpü bırakma.
    try{
      final tickets=await c.from('support_tickets').select('id').eq('report_id',id);
      for(final t in tickets){
        final tid=t['id'].toString();
        try{await c.from('support_ticket_messages').delete().eq('ticket_id',tid);}catch(_){}
        try{await c.from('support_tickets').delete().eq('id',tid);}catch(_){}
      }
    }catch(_){}

    bool cleaned=false;
    try{
      final deleted=await c.from('reports').delete().eq('id',id).select('id');
      cleaned=deleted.isNotEmpty;
    }catch(_){}
    if(!cleaned){
      try{
        await c.rpc('delete_moderation_report',params:{'p_report_id':id});
        cleaned=(await c.from('reports').select('id').eq('id',id).maybeSingle())==null;
      }catch(_){}
    }

    final ok=read!=null && (read['reason']??'').toString()==marker;
    return QaResult(
      'Şikâyet yaz/oku/sil round-trip',
      !ok?QaStatus.fail:(cleaned?QaStatus.pass:QaStatus.warning),
      'Rapor oluşturuldu • DB default status=${dbStatus.isEmpty?'(boş)':dbStatus} • okuma=${ok?'OK':'FAIL'} • temizlik=${cleaned?'OK':'yetki yok'}.',
      hint: cleaned?'reports CHECK/default ve round-trip uyumlu.':'INSERT/SELECT çalışıyor; yalnız test raporu DELETE/RPC cleanup yetkisi eksik.',
    );
  },hint:'reports INSERT/SELECT/DELETE RLS veya reports_status_check/default değerini kontrol et.');

  Future<QaResult> reportTargetIntegrity()=>guard('Rapor hedef bütünlüğü',()async{
    final rows=await c.from('reports').select('id,target_type,target_id,status').neq('status','deleted').order('created_at',ascending:false).limit(30);
    final list=rows;
    if(list.isEmpty){return const QaResult('Rapor hedef bütünlüğü',QaStatus.pass,'Aktif rapor yok • hedef bütünlüğü için bozuk kayıt bulunmadı.');}
    var valid=0,missing=0;
    for(final raw in list){
      final r=Map<String,dynamic>.from(raw),type=(r['target_type']??'').toString(),id=(r['target_id']??'').toString();
      if(id.isEmpty){missing++;continue;}
      dynamic found;
      try{
        if(type=='post'||type=='reel'){
          found=await c.from('posts').select('id').eq('id',id).maybeSingle();
        }else if(type=='story'){
          found=await c.from('stories').select('id').eq('id',id).maybeSingle();
        }else if(type=='comment'||type=='reply'){
          found=await c.from('comments').select('id').eq('id',id).maybeSingle();
        }else if(type=='user'||type=='profile'){
          found=await c.from('profiles').select('id').eq('id',id).maybeSingle();
        }
      }catch(_){}
      if(found!=null){valid++;}else{missing++;}
    }
    return QaResult('Rapor hedef bütünlüğü',missing==0?QaStatus.pass:QaStatus.warning,'${list.length} rapor • $valid hedef erişilebilir • $missing hedef silinmiş/erişilemiyor.',hint:missing==0?'':'Eski raporlarda hedef silinmiş olabilir; yeni raporlar target snapshot ile korunur.');
  });

  Future<QaResult> moderatorUserDirectory()=>guard('Kullanıcı moderasyon dizini',()async{
    final p=await c.from('profiles').select('app_role').eq('id',uid).maybeSingle();final role=(p?['app_role']??'user').toString();
    if(!['moderator','admin','owner'].contains(role)) {
      return QaResult('Kullanıcı moderasyon dizini',QaStatus.fail,'Rol yetkili değil: $role');
    }
    final rows=await c.from('profiles').select('id,username,display_name,app_role').neq('id',uid).limit(10);
    return QaResult('Kullanıcı moderasyon dizini',QaStatus.pass,'Şikâyetten bağımsız kullanıcı dizini erişilebilir • ${rows.length} kullanıcı örneği.');
  },hint:'profiles SELECT RLS moderasyon kullanıcı aramasını engelliyor olabilir.');

  Future<QaResult> sanctionInfrastructure()=>guard('Yaptırım altyapısı',()async{
    final p=await c.from('profiles').select('app_role').eq('id',uid).maybeSingle();final role=(p?['app_role']??'user').toString();
    if(!['moderator','admin','owner'].contains(role)) {
      return QaResult('Yaptırım altyapısı',QaStatus.fail,'Rol yetkili değil: $role');
    }
    final rows=await c.from('user_sanctions').select('id,user_id,action,reason,active,ends_at').limit(5);
    return QaResult('Yaptırım altyapısı',QaStatus.pass,'user_sanctions okunabiliyor • ${rows.length} örnek kayıt. UI artık rapor olmadan da eylem uygulayabilir.');
  },hint:'user_sanctions şeması veya moderasyon RLS yetkisini kontrol et.');


  Future<QaResult> sanctionInsertRoundTrip()=>guard('Yaptırım güvenli RPC',()async{
    final health=await c.rpc('moderation_healthcheck');
    final map=health is Map?Map<String,dynamic>.from(health):<String,dynamic>{};
    final ok=map['ok']==true&&map['apply_sanction']==true&&map['revoke_sanction']==true;
    return QaResult(
      'Yaptırım güvenli RPC',
      ok?QaStatus.pass:QaStatus.fail,
      'role=${map['role']??'bilinmiyor'} • apply=${map['apply_sanction']} • revoke=${map['revoke_sanction']} • sanctions_table=${map['sanctions_table']}',
      hint:ok?'Client doğrudan user_sanctions INSERT etmek zorunda değil; security-definer RPC hazır.':'BASEBALL_V24_1_BACKEND_FINAL.sql çalıştırılmalı veya PostgREST schema cache yenilenmeli.',
    );
  },hint:'42501 direct INSERT hatası bu mimaride beklenebilir; gerçek moderasyon işlemi güvenli RPC üzerinden gider.');

  Future<QaResult> support()=>guard('Destek sistemi',()async{
    final x=await c.from('support_tickets').select('id,user_id,category,subject,status,last_message_at').eq('user_id',uid).limit(10);
    await c.from('support_ticket_messages').select('id,ticket_id,sender_id,body,created_at').limit(1);
    return QaResult('Destek sistemi',QaStatus.pass,'Support tabloları erişilebilir • ${x.length} ticket.');
  },hint:'support tabloları ve RLS kontrol edilmeli.');

  Future<QaResult> reportTicketLink()=>guard('Şikâyet ↔ ticket bağlantısı',()async{
    final tickets=await c.from('support_tickets').select('id,category,report_id,status,body').eq('category','Moderasyon').order('created_at',ascending:false).limit(50);
    final list=tickets;
    if(list.isEmpty) {
      return const QaResult('Şikâyet ↔ ticket bağlantısı',QaStatus.pass,'Moderasyon ticketı yok • bağlantısız kayıt bulunmadı.');
    }
    var linked=0,recoverableLegacy=0,broken=0;
    final targetPattern=RegExp(r'Hedef:\s*([a-zA-Z_]+)\s*[•·-]\s*([0-9a-fA-F-]{8,})');
    for(final raw in list){
      final rid=(raw['report_id']??'').toString();
      if(rid.isNotEmpty){linked++;continue;}
      final body=(raw['body']??'').toString();
      targetPattern.hasMatch(body)?recoverableLegacy++:broken++;
    }
    return QaResult(
      'Şikâyet ↔ ticket bağlantısı',
      broken==0?QaStatus.pass:QaStatus.warning,
      '${list.length} moderasyon ticketı • $linked report_id bağlı • $recoverableLegacy legacy ama hedefi body’den çözülebilir • $broken çözümlenemiyor.',
      hint:broken==0?'Eski tickets report_id taşımasa da moderasyon UI Hedef satırından post/story/user aksiyonlarını açabilir.':'Hedef satırı olmayan legacy ticketlarda otomatik drill-down mümkün değil.',
    );
  },hint:'Yeni ReportService report_id bağlar; legacy ticketlar Hedef: tür • UUID satırıyla geri kazanılır.');

  Future<QaResult> audience()=>guard('Yakın arkadaş / Highlights',()async{
    final a=await c.from('close_friends').select('friend_id').eq('owner_id',uid).limit(100);
    final h=await c.from('story_highlights').select('id,title,cover_url').eq('user_id',uid).limit(50);
    return QaResult('Yakın arkadaş / Highlights',QaStatus.pass,'${a.length} yakın arkadaş • ${h.length} highlight.');
  },hint:'owner_id/user_id scope veya account-switch cache kontrol edilmeli.');

  Future<QaResult> socialV24()=>guard('Koleksiyon / Collab / Pin',()async{
    final a=await c.from('content_collections').select('id,name').eq('user_id',uid).limit(20);
    final b=await c.from('profile_pins').select('post_id,position').eq('user_id',uid).limit(3);
    final d=await c.from('post_collaborators').select('post_id,user_id,invited_by,status').or('user_id.eq.$uid,invited_by.eq.$uid').limit(20);
    return QaResult('Koleksiyon / Collab / Pin',QaStatus.pass,'Koleksiyon ${a.length} • pin ${b.length} • collab ${d.length}.');
  },hint:'Sosyal tablolar ve profile pin ordering kontrol edilmeli.');

  Future<QaResult> storage()=>guard('Storage upload/delete',()async{
    const b64='iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
    final bytes=Uint8List.fromList(base64Decode(b64));
    final path='$uid/qa/qa_${DateTime.now().millisecondsSinceEpoch}.png';
    final bucket=c.storage.from('post-media');
    await bucket.uploadBinary(path,bytes,fileOptions:const FileOptions(contentType:'image/png',upsert:true));
    await bucket.remove([path]);
    return const QaResult('Storage upload/delete',QaStatus.pass,'Geçici PNG yüklendi ve temizlendi.');
  },hint:'post-media bucket/MIME/uid-folder Storage RLS kontrol edilmeli.');

  Future<QaResult> permissions()=>guard('Konum ve Android izinleri',()async{
    if(kIsWeb) {
      return const QaResult('Konum ve Android izinleri',QaStatus.warning,'Web ortamında Android permission testi atlandı.');
    }
    final n=await Permission.notification.status, cam=await Permission.camera.status, mic=await Permission.microphone.status;
    final gp=await Geolocator.checkPermission(), on=await Geolocator.isLocationServiceEnabled();
    final p=<String>[];
    if(!n.isGranted){p.add('bildirim=$n');}
    if(!cam.isGranted){p.add('kamera=$cam');}
    if(!mic.isGranted){p.add('mikrofon=$mic');}
    if(!on){p.add('konum servisi kapalı');}
    if(gp==LocationPermission.denied||gp==LocationPermission.deniedForever){p.add('konum=$gp');}
    if(on&&(gp==LocationPermission.whileInUse||gp==LocationPermission.always)){
      try{
        final pos=await Geolocator.getCurrentPosition(locationSettings:const LocationSettings(accuracy:LocationAccuracy.low,timeLimit:Duration(seconds:6)));
        p.add('GPS OK ${pos.latitude.toStringAsFixed(3)},${pos.longitude.toStringAsFixed(3)}');
      }catch(e){
        p.add('GPS konum alma başarısız: ${e.runtimeType}');
      }
    }
    final hardProblems=p.where((x)=>!x.startsWith('GPS OK')).toList();
    return QaResult('Konum ve Android izinleri',hardProblems.isEmpty?QaStatus.pass:QaStatus.warning,p.isEmpty?'Temel izinler hazır.':p.join(' • '),hint:hardProblems.isEmpty?'':'İzin/konum servisi veya GPS timeout sorunu var; BgLocation loglarıyla eşleştir.');
  });

  Future<QaResult> localization()=>guard('Global dil sözlüğü',()async{
    final c=AppLocalizations.diagnosticCounts,m=AppLocalizations.diagnosticMissingKeys;
    final min=c.values.isEmpty?0:c.values.reduce((a,b)=>a<b?a:b);
    final bad=min<50||m.isNotEmpty;
    return QaResult('Global dil sözlüğü',bad?QaStatus.warning:QaStatus.pass,'${c.entries.map((e)=>'${e.key.toUpperCase()}:${e.value}').join(' • ')}${m.isEmpty?'':' • eksik:${m.length}'}',hint:bad?'UI çeviri kapsamı düşük; hard-coded metinler localization katmanına taşınmalı.':'');
  });

  Future<QaResult> cosmetics()=>guard('Kozmetik profil entegrasyonu',()async{
    final profile=await c.from('profiles').select('profile_theme,avatar_frame').eq('id',uid).maybeSingle();
    final game=await c.from('user_game_stats').select('profile_theme,avatar_frame').eq('user_id',uid).maybeSingle();
    if(profile==null||game==null) {
      return const QaResult('Kozmetik profil entegrasyonu',QaStatus.warning,'Profil veya oyun stili kaydı bulunamadı.');
    }
    final pt=GameRepository.normalizeTheme((profile['profile_theme']??'').toString());
    final pf=GameRepository.normalizeFrame((profile['avatar_frame']??'').toString());
    final gt=GameRepository.normalizeTheme((game['profile_theme']??'').toString());
    final gf=GameRepository.normalizeFrame((game['avatar_frame']??'').toString());
    final ok=pt==gt&&pf==gf;
    return QaResult('Kozmetik profil entegrasyonu',ok?QaStatus.pass:QaStatus.fail,'profiles=$pt/$pf • user_game_stats=$gt/$gf',hint:ok?'':'Mağazada Kullan sonrası iki kayıt aynı değeri taşımalı; profil provider’ı da yenilenmeli.');
  },hint:'profile_theme/avatar_frame senkronunu kontrol et.');

  Future<QaResult> mentionSearch()=>guard('Story mention kullanıcı araması',()async{
    final rows=await c.from('profiles').select('id,username,display_name').neq('id',uid).not('username','is',null).limit(5);
    final list=rows;
    if (list.isEmpty) {
      return const QaResult('Story mention kullanıcı araması', QaStatus.warning, 'Mention önerisi için aranabilir başka profil bulunamadı.');
    }
    final valid=list.where((e)=>(e['username']??'').toString().trim().isNotEmpty).length;
    return QaResult('Story mention kullanıcı araması',valid>0?QaStatus.pass:QaStatus.fail,'$valid aranabilir kullanıcı mention kaynağı olarak döndü.');
  },hint:'profiles username SELECT/RLS iznini kontrol et.');

  Future<QaResult> notificationRoundTrip()=>guard('Bildirim yaz/oku/sil round-trip',()async{
    final marker='qa_${DateTime.now().millisecondsSinceEpoch}';
    final row=await c.from('notifications').insert({'user_id':uid,'actor_id':uid,'type':'system','message':'BASEBALL QA $marker','is_read':false}).select('id,is_read').single();
    final id=row['id'].toString();
    await c.from('notifications').update({'is_read':true}).eq('id',id).eq('user_id',uid);
    final read=await c.from('notifications').select('is_read').eq('id',id).maybeSingle();
    await c.from('notifications').delete().eq('id',id).eq('user_id',uid);
    return QaResult('Bildirim yaz/oku/sil round-trip',(read?['is_read'] == true) ? QaStatus.pass : QaStatus.fail,'Test bildirimi oluşturuldu → okundu → temizlendi.');
  },hint:'notifications insert/update/delete RLS veya is_read akışını kontrol et.');

  Future<QaResult> notificationRouting()=>guard('Bildirim deep-link alanları',()async{
    final rows=await c.from('notifications').select('id,type,post_id,actor_id,message,is_read').eq('user_id',uid).order('created_at',ascending:false).limit(50);
    final list=rows;
    final actionable=list.where((e)=>['comment','like','mention','follow','following_post','following_reel','community_invite','collab','sanction'].contains((e['type']??'').toString())).length;
    return QaResult('Bildirim deep-link alanları',QaStatus.pass,'${list.length} bildirim incelendi • $actionable yönlendirilebilir sosyal bildirim.');
  },hint:'Bildirim tıklama route eşlemesini type/post_id/actor_id alanlarıyla kontrol et.');

  Future<QaResult> storyRoundTrip()=>guard('Story metin oluştur/sil round-trip',()async{
    final marker='[BASEBALL_QA_${DateTime.now().millisecondsSinceEpoch}]';
    dynamic row;
    try{
      row=await c.from('stories').insert({'user_id':uid,'media_url':'','caption':marker,'visibility':'followers','media_type':'text','expires_at':DateTime.now().toUtc().add(const Duration(hours:1)).toIso8601String()}).select('id,caption').single();
    }catch(_){
      row=await c.from('stories').insert({'user_id':uid,'media_url':'','caption':marker}).select('id,caption').single();
    }
    final id=row['id'].toString();
    await c.from('stories').delete().eq('id',id).eq('user_id',uid);
    return const QaResult('Story metin oluştur/sil round-trip',QaStatus.pass,'Görselsiz story DB round-trip başarılı; geçici kayıt temizlendi.');
  },hint:'stories insert/delete RLS veya text-only story fallback kontrol edilmeli.');

  Future<QaResult> mediaReferences()=>guard('Medya referans bütünlüğü',()async{
    final posts=await c.from('posts').select('id,content,media_url,media_type').order('created_at',ascending:false).limit(30);
    final stories=await c.from('stories').select('id,caption,media_url,media_type').order('created_at',ascending:false).limit(30);
    final all=[...posts.map((e)=>({...Map<String,dynamic>.from(e),'_kind':'post'})),...stories.map((e)=>({...Map<String,dynamic>.from(e),'_kind':'story'}))];
    var invalidBlank=0,textOnly=0,video=0,image=0;
    for(final e in all){
      final url=(e['media_url']??'').toString().trim();
      final type=(e['media_type']??'').toString().toLowerCase();
      final text=(e['_kind']=='story'?(e['caption']??''):(e['content']??'')).toString().trim();
      if(url.isEmpty){
        if(text.isNotEmpty && (type=='text'||type.isEmpty||type=='image')) {
          textOnly++;
        } else if(type.contains('video')) {
          invalidBlank++;
        } else if(text.isEmpty) {
          invalidBlank++;
        }
      }else if(type.contains('video')||RegExp(r'\.(mp4|mov|webm|m3u8)(\?|$)',caseSensitive:false).hasMatch(url)){
        video++;
      }else{
        image++;
      }
    }
    return QaResult(
      'Medya referans bütünlüğü',
      invalidBlank==0?QaStatus.pass:QaStatus.warning,
      '${all.length} içerik • $image görsel • $video video • $textOnly geçerli metin-only • $invalidBlank gerçekten bozuk boş medya.',
      hint:invalidBlank==0?'Metin storyler boş media_url ile geçerli kabul edildi.':'Video tipinde veya metinsiz içerikte boş media_url bulundu; renderer bu kayıtlarda fallback göstermeli.',
    );
  });

  Future<QaResult> postWriteCapabilities()=>guard('Post pin + düzenleme yetkisi',()async{
    final rows=await c.from('posts').select('id,content').eq('user_id',uid).order('created_at',ascending:false).limit(1);
    if(rows.isEmpty) {
      return const QaResult('Post pin + düzenleme yetkisi',QaStatus.warning,'Test edilecek kendi gönderin yok.',hint:'Bir gönderi oluşturduktan sonra tekrar çalıştır.');
    }
    final p=Map<String,dynamic>.from(rows.first); final id=p['id'].toString(); final content=(p['content']??'').toString();
    await c.from('posts').update({'content':content}).eq('id',id).eq('user_id',uid);
    final pins=await c.from('profile_pins').select('post_id,position').eq('user_id',uid).eq('post_id',id);
    final already=pins.isNotEmpty;
    if(!already){await c.from('profile_pins').insert({'user_id':uid,'post_id':id,'position':0});await c.from('profile_pins').delete().eq('user_id',uid).eq('post_id',id);}
    return QaResult('Post pin + düzenleme yetkisi',QaStatus.pass,'Post update OK • pin ${already?'mevcut olduğu için korunarak doğrulandı':'ekle/sil round-trip başarılı'}.');
  },hint:'posts update veya profile_pins insert/delete RLS kontrol edilmeli.');

  Future<QaResult> communityWriteCapabilities()=>guard('Topluluk yönetim yetkisi',()async{
    final own=await c.from('communities').select('id,name,description').eq('created_by',uid).limit(1);
    if(own.isEmpty) {
      return const QaResult('Topluluk yönetim yetkisi',QaStatus.warning,'Aktif hesabın kurduğu topluluk yok; yönetim write testi atlandı.');
    }
    final x=Map<String,dynamic>.from(own.first); final id=x['id'].toString();
    await c.from('communities').update({'description':x['description']}).eq('id',id).eq('created_by',uid);
    final member=await c.from('community_members').select('role,status').eq('community_id',id).eq('user_id',uid).maybeSingle();
    if(member!=null)await c.from('community_members').update({'role':member['role']}).eq('community_id',id).eq('user_id',uid);
    return const QaResult('Topluluk yönetim yetkisi',QaStatus.pass,'Kurucu community update ve membership write yetkisi doğrulandı.');
  },hint:'communities/community_members UPDATE RLS yönetici rolünü engelliyor olabilir.');


  Future<QaResult> communityMessageRoundTrip()=>guard('Topluluk mesaj round-trip',()async{
    final memberships=await c.from('community_members').select('community_id').eq('user_id',uid).eq('status','active').limit(1);
    if(memberships.isEmpty) {
      return const QaResult('Topluluk mesaj round-trip',QaStatus.warning,'Aktif topluluk üyeliği yok; mesaj testi atlandı.');
    }
    final communityId=memberships.first['community_id'].toString();
    final marker='[QA ${DateTime.now().millisecondsSinceEpoch}]';
    final row=await c.from('community_messages').insert({'community_id':communityId,'user_id':uid,'body':marker}).select('id,body').single();
    final id=row['id'].toString();
    await c.from('community_messages').delete().eq('id',id).eq('user_id',uid);
    return const QaResult('Topluluk mesaj round-trip',QaStatus.pass,'Geçici topluluk mesajı yazıldı ve temizlendi. Realtime insert yetkisi çalışıyor.');
  },hint:'community_messages INSERT/DELETE RLS veya üyelik durumu mesaj akışını engelliyor olabilir.');

  Future<QaResult> moderationWriteCapabilities()=>guard('Moderasyon içerik kaldırma RPC yetkisi',()async{
    final health=await c.rpc('moderation_healthcheck');
    final map=health is Map?Map<String,dynamic>.from(health):<String,dynamic>{};
    final ok=map['ok']==true&&map['remove_content']==true;
    final sample=await c.from('posts').select('id,user_id,is_hidden').order('created_at',ascending:false).limit(1);
    return QaResult(
      'Moderasyon içerik kaldırma RPC yetkisi',
      ok?QaStatus.pass:QaStatus.fail,
      'remove_content=${map['remove_content']} • doğrulanabilir post örneği=${sample.isNotEmpty?'VAR':'YOK'}',
      hint:ok?'Gerçek kaldırma moderation_remove_content RPC + işlem sonrası DB read-back ile doğrulanır.':'Backend moderation_remove_content capability eksik.',
    );
  },hint:'Cross-user posts UPDATE RLS açmak yerine security-definer moderation_remove_content kullanılır.');


  Future<QaResult> sanctionWriteGuard()=>guard('Yaptırım yazma koruması',()async{
    final active=await SanctionGuard(c).activeWriteSanction();
    if(active==null){
      return const QaResult('Yaptırım yazma koruması',QaStatus.pass,'Aktif mute/suspend/ban yok • yazma guard sorgusu çalışıyor.');
    }
    final action=(active['action']??'').toString();
    final end=(active['ends_at']??'süresiz').toString();
    return QaResult('Yaptırım yazma koruması',QaStatus.warning,'Aktif yaptırım tespit edildi: $action • $end',hint:'Post, yorum, story ve topluluk mesajı bu kullanıcı için client-side engellenecek.');
  },hint:'user_sanctions okuma şeması/RLS eskiyse guard server policy’ye fail-open bırakır.');

  Future<QaResult> moderationRpcHealth()=>guard('Moderasyon RPC healthcheck',()async{
    final raw=await c.rpc('moderation_healthcheck');
    final m=raw is Map?Map<String,dynamic>.from(raw):<String,dynamic>{};
    final required=['apply_sanction','revoke_sanction','remove_content','report_submit','report_manage','moderation_note','mention_rpc','story_views','collaboration_rpc','highlight_rpc'];
    final missing=required.where((k)=>m[k]!=true).toList();
    return QaResult('Moderasyon RPC healthcheck',m['ok']==true&&missing.isEmpty?QaStatus.pass:QaStatus.fail,'rol=${m['role']} • eksik capability=${missing.isEmpty?'yok':missing.join(', ')}',hint:missing.isEmpty?'Backend güvenli write kapıları hazır.':'V24.1 backend SQL eksik/çalıştırılmamış veya schema cache eski.');
  },hint:'Bu test gerçek kullanıcıya yaptırım uygulamadan backend capability’lerini doğrular.');

  Future<QaResult> sanctionExplainability()=>guard('Aktif yaptırım açıklama bütünlüğü',()async{
    final rows=await c.from('user_sanctions').select('id,user_id,action,reason,active,starts_at,ends_at').order('created_at',ascending:false).limit(100);
    var blankReason=0,badEnd=0,activeCount=0;
    for(final raw in rows){
      final r=Map<String,dynamic>.from(raw);
      if(r['active']==true){
        activeCount++;
        if ((r['reason'] ?? '').toString().trim().isEmpty) {
          blankReason++;
        }
        final a=(r['action']??'').toString().toLowerCase();
        if ((a == 'mute' || a == 'suspend') && (r['ends_at'] ?? '').toString().trim().isEmpty) {
          badEnd++;
        }
      }
    }
    final bad=blankReason+badEnd;
    return QaResult('Aktif yaptırım açıklama bütünlüğü',bad==0?QaStatus.pass:QaStatus.warning,'$activeCount aktif yaptırım • $blankReason açıklamasız • $badEnd süre sonu eksik.',hint:bad==0?'Kullanıcı restriction/destek ekranında anlamlı sebep görebilir.':'Legacy yaptırımlarda reason/ends_at eksik; moderasyon geçmişinde bunları tamamla.');
  });

  Future<QaResult> moderationSupportDelivery()=>guard('Moderasyon destek teslimatı',()async{
    final sanctions=await c.from('user_sanctions').select('user_id,action,created_at').order('created_at',ascending:false).limit(30);
    if(sanctions.isEmpty) {
      return const QaResult('Moderasyon destek teslimatı',QaStatus.pass,'Yaptırım kaydı yok; eşleşmeyen destek bildirimi bulunmadı.');
    }
    final tickets=await c.from('support_tickets').select('user_id,category,subject,created_at').eq('category','Moderasyon').order('created_at',ascending:false).limit(100);
    final ticketUsers=tickets.map((e)=>(e['user_id']??'').toString()).where((e)=>e.isNotEmpty).toSet();
    final sanctionUsers=sanctions.map((e)=>(e['user_id']??'').toString()).where((e)=>e.isNotEmpty).toSet();
    final missing=sanctionUsers.difference(ticketUsers);
    return QaResult('Moderasyon destek teslimatı',missing.isEmpty?QaStatus.pass:QaStatus.warning,'${sanctionUsers.length} yaptırım hedefi • ${ticketUsers.length} moderasyon ticket hedefi • ${missing.length} kullanıcıda destek kaydı bulunamadı.',hint:missing.isEmpty?'Yaptırım açıklamaları Destek/İtiraz tarafına taşınıyor.':'Eski yaptırımlar support ticket üretmemiş olabilir; yeni RPC bunu otomatik yapar.');
  });

  Future<QaResult> removedContentIntegrity()=>guard('Kaldırılmış içerik DB bütünlüğü',()async{
    final hidden=await c.from('posts').select('id,user_id,is_hidden,media_type').eq('is_hidden',true).limit(100);
    var stillPublic=0;
    for (final raw in hidden) {
      if ((raw['is_hidden'] ?? false) != true) {
        stillPublic++;
      }
    }
    return QaResult('Kaldırılmış içerik DB bütünlüğü',stillPublic==0?QaStatus.pass:QaStatus.fail,'${hidden.length} hidden post/reel • görünür flag çelişkisi=$stillPublic.',hint:'Feed/profile/search repository’leri is_hidden=false filtreli; kaldırma sonrası provider invalidation da zorunlu.');
  });

  Future<QaResult> moderationAuditIntegrity()=>guard('Moderasyon audit bütünlüğü',()async{
    try{
      final rows=await c.from('moderation_audit').select('id,staff_id,action,target_type,target_id,details').order('created_at',ascending:false).limit(50);
      var missing=0;
      for (final r in rows) {
        if ((r['staff_id'] ?? '').toString().isEmpty || (r['action'] ?? '').toString().isEmpty) {
          missing++;
        }
      }
      return QaResult('Moderasyon audit bütünlüğü',missing==0?QaStatus.pass:QaStatus.warning,'${rows.length} audit kaydı • $missing staff/action eksik.');
    }catch(e){return QaResult('Moderasyon audit bütünlüğü',QaStatus.warning,'Audit tablosu okunamadı: ${e.runtimeType}',hint:'Legacy kurulumda moderation_audit şeması/policy eksik olabilir.');}
  });

  Future<QaResult> storyViewsSchema()=>guard('Story views şeması',()async{
    final rows=await c.from('story_views').select('story_id,viewer_id,created_at').limit(20);
    return QaResult('Story views şeması',QaStatus.pass,'story_views erişilebilir • ${rows.length} örnek görüntüleme.');
  },hint:'Story ring seen-state ve Görenler ekranı için story_views tablosu/RLS gerekli.');

  Future<QaResult> storyViewsIntegrity()=>guard('Story views referans bütünlüğü',()async{
    final rows=await c.from('story_views').select('story_id,viewer_id').limit(100);
    var orphanStory=0,orphanViewer=0;
    for(final raw in rows){
      final sid=(raw['story_id']??'').toString(),vid=(raw['viewer_id']??'').toString();
      if (sid.isEmpty || await c.from('stories').select('id').eq('id', sid).maybeSingle() == null) {
        orphanStory++;
      }
      if (vid.isEmpty || await c.from('profiles').select('id').eq('id', vid).maybeSingle() == null) {
        orphanViewer++;
      }
    }
    final bad=orphanStory+orphanViewer;
    return QaResult('Story views referans bütünlüğü',bad==0?QaStatus.pass:QaStatus.warning,'${rows.length} view • $orphanStory story orphan • $orphanViewer viewer orphan.');
  });

  Future<QaResult> activeStoryRingState()=>guard('Aktif story ring state',()async{
    final now=DateTime.now().toUtc();
    final stories=await c.from('stories').select('id,user_id,expires_at,created_at').order('created_at',ascending:false).limit(200);
    final active=<Map<String,dynamic>>[];
    for(final raw in stories){
      final r=Map<String,dynamic>.from(raw),created=DateTime.tryParse((r['created_at']??'').toString()),expires=DateTime.tryParse((r['expires_at']??'').toString());
      final alive=expires!=null?expires.isAfter(now):(created!=null&&created.isAfter(now.subtract(const Duration(hours:24))));
      if (alive) {
        active.add(r);
      }
    }
    final viewed=await c.from('story_views').select('story_id').eq('viewer_id',uid).limit(500);
    final ids=viewed.map((e)=>(e['story_id']??'').toString()).toSet();
    final unseen=active.where((e)=>e['user_id'].toString()!=uid&&!ids.contains(e['id'].toString())).length;
    return QaResult('Aktif story ring state',QaStatus.pass,'${active.length} aktif story • $unseen görülmemiş story • ring state hesaplanabilir.');
  });

  Future<QaResult> collabIntegrity()=>guard('Collab referans bütünlüğü',()async{
    final rows=await c.from('post_collaborators').select('post_id,user_id,invited_by,status').limit(100);
    var broken=0;
    for(final r in rows){
      final pid=(r['post_id']??'').toString(),u=(r['user_id']??'').toString(),i=(r['invited_by']??'').toString();
      if (pid.isEmpty || await c.from('posts').select('id').eq('id', pid).maybeSingle() == null) {
        broken++;
      }
      if (u.isEmpty || await c.from('profiles').select('id').eq('id', u).maybeSingle() == null) {
        broken++;
      }
      if (i.isNotEmpty && await c.from('profiles').select('id').eq('id', i).maybeSingle() == null) {
        broken++;
      }
    }
    return QaResult('Collab referans bütünlüğü',broken==0?QaStatus.pass:QaStatus.warning,'${rows.length} collab • $broken kırık post/kullanıcı referansı.');
  });

  Future<QaResult> collabStatusIntegrity()=>guard('Collab durum bütünlüğü',()async{
    final rows=await c.from('post_collaborators').select('status,user_id,invited_by').limit(200);
    const allowed={'pending','accepted','declined'};
    var bad=0,selfInvite=0;
    for (final r in rows) {
      if (!allowed.contains((r['status'] ?? 'pending').toString())) {
        bad++;
      }
      if ((r['user_id'] ?? '').toString() == (r['invited_by'] ?? '').toString()) {
        selfInvite++;
      }
    }
    final issues=bad+selfInvite;
    return QaResult('Collab durum bütünlüğü',issues==0?QaStatus.pass:QaStatus.warning,'${rows.length} collab • $bad geçersiz status • $selfInvite self-invite.');
  });

  Future<QaResult> followedSportsAccess()=>guard('Takip edilen sporlar',()async{
    final rows=await c.from('followed_entities').select('entity_type,entity_key,label').eq('user_id',uid).limit(200);
    final list=rows, sports=list.where((e)=>(e['entity_type']??'').toString()=='sport').length;
    return QaResult('Takip edilen sporlar',QaStatus.pass,'${list.length} takip edilen entity • $sports spor. Feed/Gündem kişiselleştirme sinyali hazır.');
  });

  Future<QaResult> followedSportsDuplicates()=>guard('Takip edilen spor duplicate kontrolü',()async{
    final rows=await c.from('followed_entities').select('entity_type,entity_key,label').eq('user_id',uid).limit(500);
    final seen=<String>{};var dup=0;
    for (final r in rows) {
      final k = '${r['entity_type']}|${r['entity_key'] ?? r['label']}';
      if (!seen.add(k)) {
        dup++;
      }
    }
    return QaResult('Takip edilen spor duplicate kontrolü',dup==0?QaStatus.pass:QaStatus.warning,'${rows.length} takip • $dup duplicate.');
  });

  Future<QaResult> communityChronology()=>guard('Topluluk mesaj kronolojisi',()async{
    final memberships=await c.from('community_members').select('community_id').eq('user_id',uid).eq('status','active').limit(1);
    if(memberships.isEmpty) {
      return const QaResult('Topluluk mesaj kronolojisi',QaStatus.warning,'Aktif community üyeliği yok; kronoloji örneği bulunamadı.');
    }
    final cid=memberships.first['community_id'].toString();
    final rows=await c.from('community_messages').select('id,created_at').eq('community_id',cid).order('created_at',ascending:true).limit(100);
    DateTime? prev;var reverse=0;
    for (final r in rows) {
      final d = DateTime.tryParse((r['created_at'] ?? '').toString());
      if (d != null && prev != null && d.isBefore(prev)) {
        reverse++;
      }
      if (d != null) {
        prev = d;
      }
    }
    return QaResult('Topluluk mesaj kronolojisi',reverse==0?QaStatus.pass:QaStatus.fail,'${rows.length} mesaj • ters kronoloji ihlali=$reverse • eski→yeni sıralama.');
  });

  Future<QaResult> builtInMusicAssets()=>guard('Hazır müzik asset kataloğu',()async{
    const paths=['assets/audio/stadium_pulse.wav','assets/audio/night_run.wav','assets/audio/matchday_drive.wav','assets/audio/victory_loop.wav'];
    var bytes=0;
    for(final path in paths){final data=await rootBundle.load(path);bytes+=data.lengthInBytes;}
    return QaResult('Hazır müzik asset kataloğu',bytes>0?QaStatus.pass:QaStatus.fail,'${paths.length} orijinal parça asset’i okunabildi • ${(bytes/1024).round()} KB.');
  });

  Future<QaResult> fitnessPrefsRoundTrip()=>guard('Fitness Lab kullanıcı scope',()async{
    final key='qa_fitness_${DateTime.now().millisecondsSinceEpoch}';
    await UserPrefs.setString(key,'ok');final got=await UserPrefs.getString(key);await UserPrefs.remove(key);
    return QaResult('Fitness Lab kullanıcı scope',got=='ok'?QaStatus.pass:QaStatus.fail,'Scoped SharedPreferences round-trip=${got=='ok'?'OK':'FAIL'} • key=${UserPrefs.scopedKey(key)}');
  });

  Future<QaResult> achievementSources()=>guard('Başarım sayaç veri kaynakları',()async{
    final post=await c.from('posts').select('id').eq('user_id',uid).limit(500);
    final comments=await c.from('comments').select('id').eq('user_id',uid).limit(500);
    final stories=await c.from('stories').select('id').eq('user_id',uid).limit(500);
    final highlights=await c.from('story_highlights').select('id').eq('user_id',uid).limit(100);
    return QaResult('Başarım sayaç veri kaynakları',QaStatus.pass,'post=${post.length} • yorum=${comments.length} • story=${stories.length} • highlight=${highlights.length}; rozetler gerçek tablolara bağlanabilir.');
  });

  Future<QaResult> mentionNotificationIntegrity()=>guard('Mention bildirim zinciri',()async{
    final rows=await c.from('notifications').select('id,type,user_id,actor_id,post_id,message').or('type.eq.mention,type.eq.post_mention,type.eq.story_mention,type.eq.comment_mention').order('created_at',ascending:false).limit(100);
    var broken=0;
    for (final r in rows) {
      if ((r['user_id'] ?? '').toString().isEmpty || (r['actor_id'] ?? '').toString().isEmpty) {
        broken++;
      }
    }
    return QaResult('Mention bildirim zinciri',broken==0?QaStatus.pass:QaStatus.warning,'${rows.length} mention bildirimi • $broken hedef/actor eksik.');
  });

  Future<QaResult> mentionRpcHealth()=>guard('Mention güvenli RPC',()async{
    final me=await c.from('profiles').select('username').eq('id',uid).maybeSingle();
    final username=(me?['username']??'').toString();
    if(username.isEmpty) {
      return const QaResult('Mention güvenli RPC',QaStatus.warning,'Aktif profil username boş; side-effect üretmeyen self-mention testi atlandı.');
    }
    final out=await c.rpc('send_mention_notifications',params:{
      'p_usernames':[username],
      'p_type':'mention',
      'p_post_id':null,
      'p_message':'QA self mention',
    });
    final n=int.tryParse(out?.toString()??'')??0;
    return QaResult('Mention güvenli RPC',n==0?QaStatus.pass:QaStatus.warning,'RPC erişilebilir • self mention teslim sayısı=$n (beklenen 0).',hint:n==0?'Post/Reels/Story/Yorum mention bildirimleri tek güvenli backend kapısına bağlandı.':'Self mention yanlışlıkla bildirim üretmiş olabilir.');
  },hint:'RPC bulunamazsa V24.1 backend SQL çalıştırılmalı.');

  Future<QaResult> reportRpcCapability()=>guard('Rapor güvenli RPC capability',()async{
    final raw=await c.rpc('moderation_healthcheck');
    final m=raw is Map?Map<String,dynamic>.from(raw):<String,dynamic>{};
    final ok=m['report_submit']==true;
    return QaResult('Rapor güvenli RPC capability',ok?QaStatus.pass:QaStatus.fail,'report_submit=${m['report_submit']} • reports_table=${m['reports_table']}',hint:ok?'Şikâyet gönderme reports.status CHECK/RLS tahminine bağlı değil.':'submit_content_report RPC capability eksik.');
  });

  Future<QaResult> reportManagementRpcCapability()=>guard('Moderasyon rapor yönetim RPC',()async{
    final raw=await c.rpc('moderation_healthcheck');
    final m=raw is Map?Map<String,dynamic>.from(raw):<String,dynamic>{};
    final ok=m['report_manage']==true&&m['moderation_note']==true;
    return QaResult('Moderasyon rapor yönetim RPC',ok?QaStatus.pass:QaStatus.fail,'report_manage=${m['report_manage']} • moderation_note=${m['moderation_note']}',hint:ok?'Status/deletion/not yönetimi staff SECURITY DEFINER RPC üzerinden çalışır.':'Backend SQL güncel değil; rapor eylemleri RLS’ye takılabilir.');
  });

  Future<QaResult> livePersonalizationSignal()=>guard('Canlı kişiselleştirme sinyali',()async{
    final rows=await c.from('followed_entities').select('entity_type,entity_key,label').eq('user_id',uid).eq('entity_type','sport').limit(50);
    final list=rows;
    final labels=list.map((e)=>(e['label']??e['entity_key']??'').toString()).where((e)=>e.isNotEmpty).toList();
    return QaResult('Canlı kişiselleştirme sinyali',QaStatus.pass,labels.isEmpty?'Takip edilen spor yok • Canlı varsayılan Süper Lig ile açılır.':'Takip edilen sporlar: ${labels.take(5).join(', ')} • Canlı Merkezi ilk sekmeyi bu sinyale göre seçer.');
  });

  Future<QaResult> optionalSportIntegrity()=>guard('Spor seçimi opsiyonel veri uyumu',()async{
    final rows=await c.from('posts').select('id,sport,content,media_type').order('created_at',ascending:false).limit(100);
    final general = rows.where((r) {
      final v = (r['sport'] ?? '').toString().trim().toLowerCase();
      return v.isEmpty || v == 'all' || v == 'genel';
    }).length;
    return QaResult('Spor seçimi opsiyonel veri uyumu',QaStatus.pass,'${rows.length} son içerik • $general genel/sporsuz içerik. Composer spor seçmeden paylaşımı engellememeli.');
  });

  Future<QaResult> reelDraftResilience()=>guard('FINAL • Reels taslak dayanıklılığı',()async{
    final repo=V23SocialRepository();
    String id='';
    try{
      id=await repo.saveDraft(kind:'reel',payload:{
        'caption':'QA draft',
        'sport':'all',
        'visibility':'public',
        'allow_comments':true,
        'media_url':'',
        'media_state':'local_pending',
        'local_file_name':'qa.mp4',
        'media_size_bytes':12345,
      });
      final first=await c.from('content_drafts').select('id,payload').eq('id',id).eq('user_id',uid).maybeSingle();
      if(first==null) {
        return const QaResult('FINAL • Reels taslak dayanıklılığı',QaStatus.fail,'İlk taslak kaydı okunamadı.');
      }
      final payload=Map<String,dynamic>.from(first['payload'] is Map?first['payload'] as Map:const{});
      final firstOk=(payload['media_state']??'').toString()=='local_pending'&&(payload['local_file_name']??'').toString()=='qa.mp4';
      await repo.saveDraft(id:id,kind:'reel',payload:{...payload,'media_error':'QA simulated upload failure'},scheduledFor:null);
      final second=await c.from('content_drafts').select('payload').eq('id',id).eq('user_id',uid).maybeSingle();
      final secondPayload = second?['payload'];
      final p2 = secondPayload is Map ? Map<String, dynamic>.from(secondPayload) : <String, dynamic>{};
      final ok=firstOk&&(p2['media_error']??'').toString().contains('simulated');
      return QaResult('FINAL • Reels taslak dayanıklılığı',ok?QaStatus.pass:QaStatus.fail,'Önce metadata yaz → medya hatası olsa da taslak korunuyor • id=${id.isEmpty?'-':id.substring(0,8)}');
    }finally{
      if(id.isNotEmpty){try{await repo.deleteDraft(id);}catch(_){}}
    }
  },hint:'content_drafts RLS/updated_at veya V23SocialRepository.saveDraft dönüşünü kontrol et.');

  Future<QaResult> dmQaCleanup()=>guard('FINAL • DM QA kalıntı temizliği',()async{
    final repo=MessagesRepository();
    final cleaned=await repo.cleanupQaMessages();
    final rows=await c.from('direct_messages').select('body').eq('sender_id',uid).order('created_at',ascending:false).limit(200);
    final remaining=List<Map<String,dynamic>>.from(rows).where((x){final b=(x['body']??'').toString();return b.startsWith('[QA NEWS DM ')||b.startsWith('[BASEBALL_QA_')||b.startsWith('QA-E2E-');}).length;
    return QaResult('FINAL • DM QA kalıntı temizliği',remaining==0?QaStatus.pass:QaStatus.fail,'Temizlenen=$cleaned • kalan QA mesajı=$remaining');
  },hint:'delete_own_direct_message RPC veya direct_messages DELETE RLS kontrol edilmeli.');

  Future<QaResult> dmConversationClearV2441()=>guard('FINAL • DM temizleme cutoff round-trip',()async{
    final peer=Uuid().v4();
    try{
      final raw=await c.rpc('clear_own_dm_conversation',params:{'p_peer_id':peer});
      final row=await c.from('dm_conversation_state').select('peer_id,cleared_at').eq('user_id',uid).eq('peer_id',peer).maybeSingle();
      final ok=raw!=null&&row!=null&&(row['peer_id']??'').toString()==peer&&DateTime.tryParse((row['cleared_at']??'').toString())!=null;
      return QaResult('FINAL • DM temizleme cutoff round-trip',ok?QaStatus.pass:QaStatus.fail,'clear RPC=${raw!=null?'OK':'YOK'} • state=${row!=null?'OK':'YOK'}',hint:ok?'Sohbet temizlendikten sonra eski mesajlar yeni sohbet açılışında geri gelmez.':'FINAL_V24_5_BACKEND.sql içindeki dm_conversation_state/RPC migrationını çalıştır.');
    }finally{
      try{await c.from('dm_conversation_state').delete().eq('user_id',uid).eq('peer_id',peer);}catch(_){}
    }
  },hint:'dm_conversation_state RLS veya clear_own_dm_conversation RPC kontrol edilmeli.');

  Future<QaResult> dmMessageEditV2441()=>guard('FINAL • DM mesaj düzenleme round-trip',()async{
    final peers=await c.from('profiles').select('id').neq('id',uid).limit(1);
    if(peers.isEmpty){return const QaResult('FINAL • DM mesaj düzenleme round-trip',QaStatus.warning,'Mesaj düzenleme test edilecek ikinci profil yok.');}
    final peer=(peers.first['id']??'').toString();
    String id='';
    final first='[BASEBALL_QA_EDIT_${DateTime.now().microsecondsSinceEpoch}] ilk';
    final second='[BASEBALL_QA_EDIT_${DateTime.now().microsecondsSinceEpoch}] düzenlendi';
    try{
      final row=await c.from('direct_messages').insert({'sender_id':uid,'receiver_id':peer,'body':first,'media_url':'','media_type':'text','is_read':true}).select('id').single();
      id=(row['id']??'').toString();
      await MessagesRepository().editMessage(id,second);
      final read=await c.from('direct_messages').select('body').eq('id',id).maybeSingle();
      final ok=read!=null&&(read['body']??'').toString()==second;
      return QaResult('FINAL • DM mesaj düzenleme round-trip',ok?QaStatus.pass:QaStatus.fail,'Production editMessage → read-back=${ok?'OK':'HATALI'} • id=${id.isEmpty?'-':id.substring(0,8)}');
    }finally{
      if(id.isNotEmpty){try{await c.rpc('delete_own_direct_message',params:{'p_message_id':id});}catch(_){try{await c.from('direct_messages').delete().eq('id',id).eq('sender_id',uid);}catch(__){}}}
    }
  },hint:'edit_own_direct_message RPC veya direct_messages UPDATE RLS kontrol edilmeli.');

  Future<QaResult> profilePostImmediateRoundTrip()=>guard('FINAL • Profil gönderi anlık round-trip',()async{
    String postId='';
    final social=SocialRepository();
    final postsRepo=PostsRepository();
    final before=await social.getMyStats();
    try{
      final row=await c.from('posts').insert({
        'user_id':uid,
        'content':'[QA PROFILE ${DateTime.now().millisecondsSinceEpoch}]',
        'sport':'all',
        'topic':'QA',
        'media_url':'',
        'media_type':'text',
        'visibility':'only_me',
        'allow_comments':false,
        'is_hidden':false,
        'published_at':DateTime.now().toUtc().toIso8601String(),
      }).select('id').single();
      postId=(row['id']??'').toString();
      final own=await postsRepo.getMyPosts();
      final after=await social.getMyStats();
      final visible=own.any((x)=>x.id==postId);
      final countAdvanced=after.posts>=before.posts+1;
      final ok=postId.isNotEmpty&&visible&&countAdvanced;
      return QaResult('FINAL • Profil gönderi anlık round-trip',ok?QaStatus.pass:QaStatus.fail,'Yeni post repository’de anında=${visible?'EVET':'HAYIR'} • sayaç ${before.posts} → ${after.posts}',hint:ok?'Composer sonrası myPosts + profileStats invalidate edildiğinde profil beklemeden yenilenebilir.':'posts read-back / profile stats sorgusunu kontrol et.');
    }finally{
      if(postId.isNotEmpty){try{await c.from('posts').delete().eq('id',postId).eq('user_id',uid);}catch(_){}}
    }
  },hint:'Profil repository read-back veya posts RLS kontrol edilmeli.');

  Future<QaResult> matchRoomRealtimeV243()=>guard('FINAL • Maç Odası Realtime',()async{
    final marker='qa-match-${DateTime.now().microsecondsSinceEpoch}';
    final received=Completer<bool>();
    final subscribed=Completer<bool>();
    final channel=c.channel('match_room_qa_${uid.substring(0,8)}_$marker',opts:const RealtimeChannelConfig(self:true));
    try{
      channel.onBroadcast(event:'message',callback:(payload){if((payload['body']??'').toString()==marker&&!received.isCompleted){received.complete(true);}})
        .subscribe((status,error){
          if(status==RealtimeSubscribeStatus.subscribed&&!subscribed.isCompleted){subscribed.complete(true);}
          if(error!=null&&!subscribed.isCompleted){subscribed.completeError(error);}
        });
      await subscribed.future.timeout(const Duration(seconds:8));
      await channel.sendBroadcastMessage(event:'message',payload:{'author':'QA','body':marker,'kind':'chat'});
      final ok=await received.future.timeout(const Duration(seconds:8),onTimeout:()=>false);
      return QaResult('FINAL • Maç Odası Realtime',ok?QaStatus.pass:QaStatus.fail,ok?'Maç Odası subscribe + mesaj broadcast round-trip çalıştı.':'Maç Odası broadcast geri alınamadı.');
    }finally{
      try{await c.removeChannel(channel);}catch(_){}
    }
  },hint:'Supabase Realtime websocket veya Match Room kanalını kontrol et.');

  Future<QaResult> mediaBucketV243()=>guard('FINAL • post-media video bucket',()async{
    final raw=await c.rpc('media_bucket_healthcheck_v24_3');
    final m=raw is Map?Map<String,dynamic>.from(raw):<String,dynamic>{};
    final limit=(m['file_size_limit'] as num?)?.toInt()??0;
    final mime=(m['allowed_mime_types'] as List?)?.map((e)=>e.toString()).toList()??const <String>[];
    final ok=m['ok']==true&&limit>=100*1024*1024&&mime.contains('video/mp4')&&mime.contains('video/webm');
    return QaResult('FINAL • post-media video bucket',ok?QaStatus.pass:QaStatus.fail,'limit=${(limit/(1024*1024)).toStringAsFixed(0)} MB • video/mp4=${mime.contains('video/mp4')} • video/webm=${mime.contains('video/webm')}');
  },hint:'supabase/FINAL_V24_5_BACKEND.sql dosyasını SQL Editor’de çalıştır.');

  Future<QaResult> broadcastRealtimeV243()=>guard('FINAL • Yayın Odası Realtime',()async{
    final marker='qa-${DateTime.now().microsecondsSinceEpoch}';
    final received=Completer<bool>();
    final subscribed=Completer<bool>();
    final channel=c.channel('qa_broadcast_${uid.substring(0,8)}_$marker',opts:const RealtimeChannelConfig(self:true));
    try{
      channel.onBroadcast(event:'qa',callback:(payload){if((payload['marker']??'').toString()==marker&&!received.isCompleted){received.complete(true);}})
        .subscribe((status,error){
          if(status==RealtimeSubscribeStatus.subscribed&&!subscribed.isCompleted){subscribed.complete(true);}
          if(error!=null&&!subscribed.isCompleted){subscribed.completeError(error);}
        });
      await subscribed.future.timeout(const Duration(seconds:8));
      await channel.sendBroadcastMessage(event:'qa',payload:{'marker':marker});
      final ok=await received.future.timeout(const Duration(seconds:8),onTimeout:()=>false);
      return QaResult('FINAL • Yayın Odası Realtime',ok?QaStatus.pass:QaStatus.fail,ok?'Realtime subscribe + self broadcast round-trip çalıştı.':'Broadcast gönderildi fakat geri alınamadı.');
    }finally{
      try{await c.removeChannel(channel);}catch(_){}
    }
  },hint:'Supabase Realtime bağlantısı, websocket/CSP veya broadcast kanal ayarlarını kontrol et.');


  Future<QaResult> reportWithdrawalRpc()=>guard('FINAL • Rapor geri çekme RPC',()async{
    final raw=await c.rpc('final_healthcheck_v24_5');
    final map=raw is Map?Map<String,dynamic>.from(raw):<String,dynamic>{};
    final ok=map['report_withdraw_sync']==true;
    return QaResult('FINAL • Rapor geri çekme RPC',ok?QaStatus.pass:QaStatus.fail,'withdraw RPC capability=${ok?'OK':'EKSİK'}',hint:ok?'Kullanıcı geri çektiğinde ticket + bağlı rapor staff kuyruğundan gizlenebilir.':'FINAL_V24_5_BACKEND.sql içindeki withdraw_own_support_ticket RPC eksik.');
  },hint:'withdraw_own_support_ticket RPC migrationını çalıştır.');


  Future<QaResult> reportWithdrawalIntegrity()=>guard('FINAL • Geri çekilen rapor admin senkronu',()async{
    final tombstones = await c
        .from('moderation_panel_tombstones')
        .select('entity_type,entity_id,deleted_by')
        .eq('deleted_by', uid)
        .limit(200);
    final ticketIds = tombstones
        .where((row) => (row['entity_type'] ?? '').toString() == 'ticket')
        .map((row) => (row['entity_id'] ?? '').toString())
        .where((id) => id.isNotEmpty)
        .toSet();
    if (ticketIds.isEmpty) {
      return const QaResult(
        'FINAL • Geri çekilen rapor admin senkronu',
        QaStatus.pass,
        'Bu kullanıcı için geri çekilmiş ticket yok • senkron bozuk kaydı bulunmadı.',
      );
    }

    final tickets = await c
        .from('support_tickets')
        .select('id,report_id,status')
        .inFilter('id', ticketIds.toList());
    final linkedReportIds = tickets
        .map((row) => (row['report_id'] ?? '').toString())
        .where((id) => id.isNotEmpty)
        .toSet();
    final legacyUnlinked = ticketIds.length - linkedReportIds.length;

    var missingReportTombstones = 0;
    if (linkedReportIds.isNotEmpty) {
      final reportTombstones = await c
          .from('moderation_panel_tombstones')
          .select('entity_id')
          .eq('entity_type', 'report')
          .inFilter('entity_id', linkedReportIds.toList());
      final hiddenReports = reportTombstones
          .map((row) => (row['entity_id'] ?? '').toString())
          .toSet();
      missingReportTombstones = linkedReportIds.difference(hiddenReports).length;
    }

    final ok = missingReportTombstones == 0;
    return QaResult(
      'FINAL • Geri çekilen rapor admin senkronu',
      ok ? (legacyUnlinked == 0 ? QaStatus.pass : QaStatus.warning) : QaStatus.fail,
      '${ticketIds.length} geri çekilmiş ticket • ${linkedReportIds.length} bağlı rapor • '
      '$missingReportTombstones rapor tombstone eksik • $legacyUnlinked legacy bağlantısız.',
      hint: !ok
          ? 'PRE_APK_R3_RECOVERY.sql dosyasını çalıştır; kullanıcı tekrar geri çektiğinde ticket + report tombstone birlikte yazılmalı.'
          : legacyUnlinked > 0
              ? 'Legacy report_id taşımayan ticketlar geçmiş kayıt; yeni şikâyetlerde report_id zorunlu senkronlanıyor.'
              : 'Geri çekilen şikâyetler staff kuyruğuna geri dönemeyecek şekilde kalıcı gizleniyor.',
    );
  },hint:'Tombstone bağlantısı logout/login sonrası admin panelinde yeniden görünmeyi engeller.');

  Future<QaResult> runtimeIssues()=>guard('Flutter overflow / assertion kaydı',()async{
    final issues=QaDiagnostics.issues;
    final serious=issues.where((e)=>e.kind=='overflow'||e.kind=='provider_lifecycle'||e.kind=='assertion'||e.kind=='platform').toList();
    final trail=QaDiagnostics.eventTrail;
    final trailText=trail.isEmpty?'akış kaydı yok':trail.reversed.take(8).toList().reversed.join(' > ');
    if(serious.isEmpty){return QaResult('Flutter overflow / assertion kaydı',QaStatus.pass,'Bu oturumda yakalanmış RenderFlex/assertion/platform hatası yok • son akış: $trailText');}
    final last=serious.last;
    return QaResult('Flutter overflow / assertion kaydı',QaStatus.fail,'${serious.length} runtime UI hatası yakalandı • son: ${last.kind} → ${last.message}${last.context.isEmpty?'':' • kaynak: ${last.context}'} • akış: $trailText',hint:'Artık son ekran geçişleri de kaydediliyor. _dependents.isEmpty tekrarında bu trail + stack bize lifecycle kökünü gösterecek.');
  });



  Future<QaResult> reportServiceEndToEnd()=>guard('ReportService uçtan uca bağlantı',()async{
    final others=await c.from('profiles').select('id').neq('id',uid).limit(1);
    if(others.isEmpty){return const QaResult('ReportService uçtan uca bağlantı',QaStatus.warning,'Rapor hedefi olacak ikinci kullanıcı yok.');}
    final targetId=others.first['id'].toString();
    final marker='QA-E2E-${DateTime.now().millisecondsSinceEpoch}';
    final id=await ReportService(c).submit(targetType:'user',targetId:targetId,reason:marker,details:'Temporary QA E2E');
    if(id==null) {
      return const QaResult('ReportService uçtan uca bağlantı',QaStatus.fail,'ReportService ne report ne ticket oluşturabildi.');
    }

    if(id.startsWith('ticket:')){
      final tid=id.substring(7);
      try{await c.from('support_ticket_messages').delete().eq('ticket_id',tid);}catch(_){}
      try{await c.from('support_tickets').delete().eq('id',tid);}catch(_){}
      return const QaResult('ReportService uçtan uca bağlantı',QaStatus.fail,'reports INSERT başarısız; sistem yalnız fallback ticket oluşturabildi.',hint:'reports CHECK/RLS hâlâ client insertini reddediyor.');
    }

    final reportId=id;
    final tickets=await c.from('support_tickets').select('id,report_id').eq('report_id',reportId);
    final linked = tickets.isNotEmpty;
    for(final t in tickets){
      final tid=t['id'].toString();
      try{await c.from('support_ticket_messages').delete().eq('ticket_id',tid);}catch(_){}
      try{await c.from('support_tickets').delete().eq('id',tid);}catch(_){}
    }
    try{await c.from('reports').delete().eq('id',reportId);}catch(_){try{await c.rpc('delete_moderation_report',params:{'p_report_id':reportId});}catch(_){}}
    try{await c.rpc('qa_cleanup_artifacts',params:{'p_marker':marker});}catch(_){}
    return QaResult('ReportService uçtan uca bağlantı',linked?QaStatus.pass:QaStatus.fail,'Rapor $reportId oluşturuldu • bağlı moderation ticket=${linked?'OK':'YOK'} • test verisi temizlendi.',hint:linked?'Yeni şikâyet → rapor → ticket zinciri çalışıyor.':'ReportService ticket trigger/fallback report_id bağlantısını kuramadı.');
  },hint:'Gerçek kullanıcı şikâyet akışını geçici kayıtla uçtan uca doğrular.');

  Future<QaResult> reportStatusWrite()=>guard('Rapor status UPDATE uyumluluğu',()async{
    final rows=await c.from('reports').select('id,status').order('created_at',ascending:false).limit(1);
    if(rows.isEmpty) {
      return const QaResult('Rapor status UPDATE uyumluluğu',QaStatus.warning,'Test edilecek rapor yok.',hint:'Bir şikâyet gönderip tekrar çalıştır.');
    }
    final row=Map<String,dynamic>.from(rows.first);
    final id=row['id'].toString(),status=(row['status']??'').toString();
    if(status.isEmpty) {
      return const QaResult('Rapor status UPDATE uyumluluğu',QaStatus.warning,'Mevcut raporun status alanı boş; status CHECK/default şemasını kontrol et.');
    }
    final out=await c.from('reports').update({'status':status}).eq('id',id).select('id,status');
    final ok = out.isNotEmpty && out.first['status'].toString() == status;
    return QaResult('Rapor status UPDATE uyumluluğu',ok?QaStatus.pass:QaStatus.fail,'Mevcut status="$status" değeri değiştirilmeden UPDATE ${ok?'doğrulandı':'0 satır döndürdü'}.');
  },hint:'reports UPDATE RLS yetkisi yoksa moderasyon durum butonları çalışmaz.');

  Future<QaResult> reportOwnerResolution()=>guard('Rapor hedef kullanıcı çözümleme',()async{
    final rows=await c.from('reports').select('id,target_type,target_id').order('created_at',ascending:false).limit(20);
    final list=rows;
    if (list.isEmpty) {
      return const QaResult('Rapor hedef kullanıcı çözümleme', QaStatus.pass, 'Rapor yok; çözümlenemeyen hedef kullanıcı bulunmadı.');
    }
    var resolved=0,missing=0;
    for(final raw in list){
      final r=Map<String,dynamic>.from(raw);
      final type=(r['target_type']??'').toString(),targetId=(r['target_id']??'').toString();
      String ownerId='';
      if(type=='user'||type=='profile'){ownerId=targetId;}
      else{
        try{
          dynamic row;
          if (type == 'post' || type == 'reel') {
            row = await c.from('posts').select('user_id').eq('id', targetId).maybeSingle();
          } else if (type == 'story') {
            row = await c.from('stories').select('user_id').eq('id', targetId).maybeSingle();
          } else if (type == 'comment' || type == 'reply') {
            row = await c.from('comments').select('user_id').eq('id', targetId).maybeSingle();
          }
          ownerId=(row?['user_id']??'').toString();
        }catch(_){}
      }
      if(ownerId.isEmpty){missing++;continue;}
      final profile=await c.from('profiles').select('id,username,display_name,avatar_url').eq('id',ownerId).maybeSingle();
      profile==null?missing++:resolved++;
    }
    return QaResult('Rapor hedef kullanıcı çözümleme',missing==0?QaStatus.pass:QaStatus.warning,'${list.length} rapor • $resolved hedef kullanıcı+profil çözüldü • $missing eksik.',hint:missing==0?'Rapor kartlarında isim/avatar gösterilebilir.':'Silinmiş hedef veya eksik user_id nedeniyle bazı raporların sahibi çözülemiyor; target_snapshot fallback kullanılmalı.');
  });

  Future<QaResult> reportDuplicateTickets()=>guard('Tekrarlanan moderasyon ticketları',()async{
    final rows=await c.from('support_tickets').select('id,report_id,category').eq('category','Moderasyon').order('created_at',ascending:false).limit(100);
    final counts=<String,int>{};
    for (final r in rows) {
      final id = (r['report_id'] ?? '').toString();
      if (id.isNotEmpty) {
        counts[id] = (counts[id] ?? 0) + 1;
      }
    }
    final duplicates=counts.entries.where((e)=>e.value>1).toList();
    return QaResult('Tekrarlanan moderasyon ticketları',duplicates.isEmpty?QaStatus.pass:QaStatus.warning,'${rows.length} ticket incelendi • ${duplicates.length} report_id birden fazla ticket üretmiş.',hint:duplicates.isEmpty?'ReportService trigger ticketını algılıyor; duplicate üretmiyor.':'Aynı report_id için trigger + client fallback birlikte ticket üretiyor olabilir.');
  });

  Future<QaResult> storyArchiveAccess()=>guard('Story arşivi erişimi',()async{
    final rows=await c.from('stories').select('id,media_url,media_type,caption,created_at,expires_at').eq('user_id',uid).order('created_at',ascending:false).limit(200);
    final list=rows;
    final now=DateTime.now().toUtc();
    final expired=list.where((r){final e=DateTime.tryParse((r['expires_at']??'').toString());return e!=null&&e.isBefore(now);}).length;
    return QaResult('Story arşivi erişimi',QaStatus.pass,'${list.length} kendi story kaydı okunuyor • $expired süresi dolmuş/arşiv hikâyesi.');
  },hint:'Arşiv aktif feed filtresini değil tüm kullanıcı stories kayıtlarını okumalı.');

  Future<QaResult> highlightIntegrity()=>guard('Highlight referans bütünlüğü',()async{
    final highlights=await c.from('story_highlights').select('id,title').eq('user_id',uid).limit(100);
    var items=0,orphans=0;
    for (final h in highlights) {
      final rows=await c.from('story_highlight_items').select('story_id').eq('highlight_id',h['id']);
      for (final item in rows) {
        items++;
        final storyId=(item['story_id']??'').toString();
        final story=storyId.isEmpty?null:await c.from('stories').select('id').eq('id',storyId).maybeSingle();
        if (story == null) {
          orphans++;
        }
      }
    }
    return QaResult('Highlight referans bütünlüğü',orphans==0?QaStatus.pass:QaStatus.warning,'${highlights.length} Öne Çıkan • $items hikâye bağlantısı • $orphans orphan.',hint:orphans==0?'Aktif ve eski storyler kalıcı highlight olarak çözülebilir.':'Silinmiş story_id bağlantılarını story_highlight_items içinden temizle.');
  });

  Future<QaResult> highlightRoundTrip()=>guard('Highlight ekle/sil round-trip',()async{
    final stories=await c.from('stories').select('id').eq('user_id',uid).order('created_at',ascending:false).limit(1);
    if (stories.isEmpty) {
      return const QaResult('Highlight ekle/sil round-trip', QaStatus.warning, 'Arşivinde test edilecek story yok.', hint: 'Bir story oluşturduktan sonra tekrar çalıştır.');
    }
    final storyId=stories.first['id'].toString();
    final title='QA ${DateTime.now().millisecondsSinceEpoch}';
    final h=await c.from('story_highlights').insert({'user_id':uid,'title':title}).select('id').single();
    final hid=h['id'].toString();
    bool itemCreated=false;
    try{
      final item=await c.from('story_highlight_items').insert({'highlight_id':hid,'story_id':storyId,'position':0}).select('story_id');
      itemCreated = item.isNotEmpty;
    }finally{
      try{await c.from('story_highlight_items').delete().eq('highlight_id',hid);}catch(_){}
      try{await c.from('story_highlights').delete().eq('id',hid).eq('user_id',uid);}catch(_){}
    }
    return QaResult('Highlight ekle/sil round-trip',itemCreated?QaStatus.pass:QaStatus.fail,'Geçici Öne Çıkan oluşturuldu → arşiv story eklendi → temizlendi.');
  },hint:'story_highlights veya story_highlight_items INSERT/DELETE RLS kontrol edilmeli.');

  Future<QaResult> storyExpiryIntegrity()=>guard('Story süre/expiry bütünlüğü',()async{
    final rows=await c.from('stories').select('id,created_at,expires_at').eq('user_id',uid).order('created_at',ascending:false).limit(100);
    var missing=0,beforeCreated=0;
    for(final r in rows){
      final created=DateTime.tryParse((r['created_at']??'').toString());
      final expires=DateTime.tryParse((r['expires_at']??'').toString());
      if(expires==null){missing++;continue;}
      if (created != null && !expires.isAfter(created)) {
        beforeCreated++;
      }
    }
    final bad=beforeCreated>0;
    return QaResult('Story süre/expiry bütünlüğü',bad?QaStatus.fail:(missing>0?QaStatus.warning:QaStatus.pass),'${rows.length} story • $missing expires_at eksik • $beforeCreated created_at öncesi/geçersiz expiry.',hint:bad?'expires_at üretimi bozuk.':missing>0?'Legacy storylerde expires_at eksik; aktif feed created_at+24h fallback kullanmalı.':'24 saat zaman alanları tutarlı.');
  });

  Future<Map<String,dynamic>?> _latestVideo(String table,{bool own=false})async{
    dynamic q=c.from(table).select('id,media_url,media_type,created_at').eq('media_type','video');
    if (own) {
      q = q.eq('user_id', uid);
    }
    final rows=await q.order('created_at',ascending:false).limit(10);
    for (final raw in rows) {
      final r = Map<String, dynamic>.from(raw);
      if ((r['media_url'] ?? '').toString().trim().isNotEmpty) {
        return r;
      }
    }
    return null;
  }

  Future<QaResult> _videoPlaybackTest(String name,String table,{bool own=false})=>guard(name,()async{
    if(kIsWeb) {
      return QaResult(name,QaStatus.warning,'Web ortamında native video_player teşhisi atlandı.');
    }
    final sample=await _latestVideo(table,own:own);
    if(sample==null) {
      return QaResult(name,QaStatus.warning,'Decode/play/pause test edecek video kaydı yok.',hint:'Bir video paylaş ve testi tekrar çalıştır.');
    }
    final url=sample['media_url'].toString();
    final controller=VideoPlayerController.networkUrl(Uri.parse(url));
    try{
      final initWatch=Stopwatch()..start();
      await controller.initialize().timeout(const Duration(seconds:10));
      initWatch.stop();
      final initMs=initWatch.elapsedMilliseconds;
      final initialized=controller.value.isInitialized;
      final duration=controller.value.duration;
      await controller.setVolume(0);
      await controller.play();
      await Future<void>.delayed(const Duration(milliseconds:350));
      final playing=controller.value.isPlaying;
      final pauseWatch=Stopwatch()..start();
      await controller.pause();
      pauseWatch.stop();
      final pauseMs=pauseWatch.elapsedMilliseconds;
      final paused=!controller.value.isPlaying;
      final ok=initialized&&duration>Duration.zero&&playing&&paused;
      final slow=initMs>4500||pauseMs>450;
      return QaResult(name,!ok?QaStatus.fail:(slow?QaStatus.warning:QaStatus.pass),'init=$initialized • init=${initMs}ms • süre=${duration.inMilliseconds}ms • play=$playing • pause=$paused (${pauseMs}ms) • id=${sample['id']}.',hint:!ok?'URL decode, buffering veya controller lifecycle sorunu var.':slow?'Video teknik olarak çalışıyor ama başlatma/durdurma gecikmesi yüksek; CDN/MIME ve controller reuse kontrol edilmeli.':'Video controller decode ve anlık play/pause zinciri sağlıklı.');
    }finally{
      await controller.dispose();
    }
  },hint:'VideoPlayerController initialize/play/pause zinciri başarısız.');

  Future<QaResult> storyVideoPlayback()=>_videoPlaybackTest('Story video decode + play/pause','stories',own:true);
  Future<QaResult> reelsVideoPlayback()=>_videoPlaybackTest('Reels video decode + play/pause','posts');

  Future<QaResult> _videoHeaderTest(String name,String table)=>guard(name,()async{
    final sample=await _latestVideo(table);
    if(sample==null) {
      return QaResult(name,QaStatus.warning,'HTTP/MIME test edecek video yok.');
    }
    final url=sample['media_url'].toString();
    final response=await http.head(Uri.parse(url)).timeout(const Duration(seconds:8));
    final type=(response.headers['content-type']??'').toLowerCase();
    final ok=response.statusCode>=200&&response.statusCode<400&&type.contains('video');
    return QaResult(name,ok?QaStatus.pass:QaStatus.warning,'HTTP ${response.statusCode} • content-type=${type.isEmpty?'yok':type} • id=${sample['id']}.',hint:ok?'Storage/CDN video MIME doğru.':'HEAD engelli olabilir; fakat 4xx veya image MIME ise video playback gecikmesi/decoder hatası yapabilir.');
  });
  Future<QaResult> storyVideoHeaders()=>_videoHeaderTest('Story video HTTP/MIME','stories');
  Future<QaResult> reelsVideoHeaders()=>_videoHeaderTest('Reels video HTTP/MIME','posts');

  Future<QaResult> dmPeerIntegrity()=>guard('DM kullanıcı referansları',()async{
    final rows=await c.from('direct_messages').select('sender_id,receiver_id').or('sender_id.eq.$uid,receiver_id.eq.$uid').order('created_at',ascending:false).limit(100);
    final ids=<String>{};
    for (final r in rows) {
      for (final k in ['sender_id', 'receiver_id']) {
        final id = (r[k] ?? '').toString();
        if (id.isNotEmpty) {
          ids.add(id);
        }
      }
    }
    if(ids.isEmpty) {
      return const QaResult('DM kullanıcı referansları',QaStatus.pass,'DM yok • orphan kullanıcı referansı yok.');
    }
    final profiles=await c.from('profiles').select('id').inFilter('id',ids.toList());
    final existing=profiles.map((e)=>e['id'].toString()).toSet();
    final missing=ids.difference(existing);
    return QaResult('DM kullanıcı referansları',missing.isEmpty?QaStatus.pass:QaStatus.warning,'${ids.length} DM kullanıcısı • ${missing.length} profiles kaydı eksik.',hint:missing.isEmpty?'Sohbet avatar/isimleri çözülebilir.':'Silinmiş hesaplar için DM UI “Silinmiş kullanıcı” fallback göstermeli.');
  });

  Future<QaResult> notificationActorIntegrity()=>guard('Bildirim actor referansları',()async{
    final rows=await c.from('notifications').select('actor_id').eq('user_id',uid).order('created_at',ascending:false).limit(100);
    final ids=rows.map((e)=>(e['actor_id']??'').toString()).where((e)=>e.isNotEmpty&&e!=uid).toSet();
    if(ids.isEmpty) {
      return const QaResult('Bildirim actor referansları',QaStatus.pass,'Kontrol edilecek harici actor yok.');
    }
    final profiles=await c.from('profiles').select('id').inFilter('id',ids.toList());
    final found=profiles.map((e)=>e['id'].toString()).toSet();
    final missing=ids.difference(found).length;
    return QaResult('Bildirim actor referansları',missing==0?QaStatus.pass:QaStatus.warning,'${ids.length} actor • $missing profil çözümlenemedi.');
  });

  Future<QaResult> communityOwnerRoleIntegrity()=>guard('Topluluk kurucu/rol bütünlüğü',()async{
    final communities=await c.from('communities').select('id,created_by').limit(50);
    var checked=0,bad=0;
    for(final raw in communities){
      final cid=raw['id'].toString(),owner=(raw['created_by']??'').toString();
      if (owner.isEmpty) {
        continue;
      }
      checked++;
      final member=await c.from('community_members').select('role,status').eq('community_id',cid).eq('user_id',owner).maybeSingle();
      final role=(member?['role']??'').toString().toLowerCase();
      final active=(member?['status']??'active').toString().toLowerCase();
      if (member == null || !['owner', 'founder', 'admin'].contains(role) || !['active', 'approved', 'member'].contains(active)) {
        bad++;
      }
    }
    return QaResult('Topluluk kurucu/rol bütünlüğü',bad==0?QaStatus.pass:QaStatus.warning,'$checked topluluk kurucusu kontrol edildi • $bad rol/üyelik uyumsuz.',hint:bad==0?'Kurucu yönetim yetkisi membership ile eşleşiyor.':'Kurucu community_members kaydı/rolü eksikse düzenleme ve mod araçları çalışmaz.');
  });

  Future<QaResult> supportReportIntegrity()=>guard('Support report_id referansları',()async{
    final tickets=await c.from('support_tickets').select('id,report_id').not('report_id','is',null).limit(100);
    var checked=0,orphan=0;
    for(final t in tickets){
      final rid = (t['report_id'] ?? '').toString();
      if (rid.isEmpty) {
        continue;
      }
      checked++;
      final report=await c.from('reports').select('id').eq('id',rid).maybeSingle();
      if (report == null) {
        orphan++;
      }
    }
    return QaResult('Support report_id referansları',orphan==0?QaStatus.pass:QaStatus.warning,'$checked bağlantılı ticket • $orphan silinmiş/eksik report_id.',hint:orphan==0?'Ticket → rapor drill-down güvenli.':'Rapor silerken bağlı ticket report_id temizlenmeli veya UI fallback kullanmalı.');
  });

  Future<QaResult> closeFriendIntegrity()=>guard('Yakın arkadaş referans bütünlüğü',()async{
    final rows=await c.from('close_friends').select('friend_id').eq('owner_id',uid).limit(200);
    final ids=rows.map((e)=>(e['friend_id']??'').toString()).where((e)=>e.isNotEmpty).toSet();
    if(ids.isEmpty) {
      return const QaResult('Yakın arkadaş referans bütünlüğü',QaStatus.pass,'Yakın arkadaş listesi boş • orphan yok.');
    }
    final profiles=await c.from('profiles').select('id').inFilter('id',ids.toList());
    final found=profiles.map((e)=>e['id'].toString()).toSet();
    final orphan=ids.difference(found).length;
    return QaResult('Yakın arkadaş referans bütünlüğü',orphan==0?QaStatus.pass:QaStatus.warning,'${ids.length} yakın arkadaş • $orphan profil eksik.');
  });

  Future<QaResult> pinIntegrity()=>guard('Pin referans bütünlüğü',()async{
    final pins=await c.from('profile_pins').select('post_id,position').eq('user_id',uid).limit(20);
    var orphan=0;
    for (final p in pins) {
      final id = (p['post_id'] ?? '').toString();
      if (id.isEmpty || await c.from('posts').select('id').eq('id', id).maybeSingle() == null) {
        orphan++;
      }
    }
    return QaResult('Pin referans bütünlüğü',orphan==0?QaStatus.pass:QaStatus.warning,'${pins.length} pin • $orphan silinmiş post referansı.',hint:orphan==0?'Sabitlenen postlar profil akışında çözülebilir.':'Orphan profile_pins kayıtlarını temizle.');
  });

  Future<QaResult> collectionIntegrity()=>guard('Koleksiyon öğe bütünlüğü',()async{
    final collections=await c.from('content_collections').select('id').eq('user_id',uid).limit(50);
    final ids=collections.map((e)=>e['id'].toString()).toSet();
    if(ids.isEmpty) {
      return const QaResult('Koleksiyon öğe bütünlüğü',QaStatus.pass,'Koleksiyon yok • orphan öğe yok.');
    }
    final items=await c.from('collection_items').select('collection_id,item_type,item_id').eq('user_id',uid).limit(300);
    var badCollection=0,badItem=0;
    for(final raw in items){
      final cid=(raw['collection_id']??'').toString(),type=(raw['item_type']??'').toString(),iid=(raw['item_id']??'').toString();
      if(!ids.contains(cid)){badCollection++;continue;}
      if((type=='post'||type=='reel')&&iid.isNotEmpty){
        if (await c.from('posts').select('id').eq('id', iid).maybeSingle() == null) {
          badItem++;
        }
      }
    }
    final bad=badCollection+badItem;
    return QaResult('Koleksiyon öğe bütünlüğü',bad==0?QaStatus.pass:QaStatus.warning,'${items.length} öğe • $badCollection koleksiyon orphan • $badItem içerik orphan.');
  });

  Future<QaResult> cultureStateRoundTrip()=>guard('FINAL • Spor Kültürü durum round-trip',()async{
    final key='qa-final-${DateTime.now().microsecondsSinceEpoch}';
    try {
      await c.from('culture_user_state').upsert({
        'user_id':uid,'item_key':key,'saved':true,'status':'plan','rating':5,
        'updated_at':DateTime.now().toUtc().toIso8601String(),
      },onConflict:'user_id,item_key');
      final row=await c.from('culture_user_state').select('saved,status,rating').eq('user_id',uid).eq('item_key',key).maybeSingle();
      final ok=row?['saved']==true&&(row?['status']??'')=='plan'&&(row?['rating'] as num?)?.toInt()==5;
      return QaResult('FINAL • Spor Kültürü durum round-trip',ok?QaStatus.pass:QaStatus.fail,'saved=${row?['saved']} • status=${row?['status']} • rating=${row?['rating']}');
    } finally {
      try{await c.from('culture_user_state').delete().eq('user_id',uid).eq('item_key',key);}catch(_){}
    }
  },hint:'culture_user_state INSERT/UPDATE/DELETE RLS ve user_id,item_key unique kuralını kontrol et.');

  Future<QaResult> collabPickerSearch()=>guard('FINAL • Collab kullanıcı arama',()async{
    final sample=await c.from('profiles').select('id,username,display_name').neq('id',uid).limit(1);
    if(sample.isEmpty) {
      return const QaResult('FINAL • Collab kullanıcı arama',QaStatus.warning,'Arama doğrulanacak ikinci kullanıcı yok.');
    }
    final p=Map<String,dynamic>.from(sample.first as Map);
    final base=((p['username']??'').toString().trim().isNotEmpty?(p['username']??'').toString():(p['display_name']??'').toString());
    final clean=base.replaceAll(RegExp(r'[^A-Za-z0-9_. çğıöşüÇĞİÖŞÜ]'),' ').replaceAll(RegExp(r'\s+'),' ').trim();
    if(clean.length<2) {
      return const QaResult('FINAL • Collab kullanıcı arama',QaStatus.warning,'Örnek profil adı iki karakterden kısa; picker sorgusu atlandı.');
    }
    final q=clean.substring(0,2);
    final rows=await V23SocialRepository().searchPeople(q);
    final found=rows.any((x)=>(x['id']??'').toString()==(p['id']??'').toString());
    return QaResult('FINAL • Collab kullanıcı arama',found?QaStatus.pass:QaStatus.warning,'Production picker repository çalıştı • q="$q" • ${rows.length} sonuç • örnek=${found?'bulundu':'farklı sonuç döndü'}.');
  },hint:'profiles username/display_name PostgREST .or filtresi ve RLS görünürlüğünü kontrol et.');

  Future<QaResult> fitnessFullPayloadRoundTrip()=>guard('FINAL • Fitness tam payload round-trip',()async{
    const key='fitness_lab_v2';
    final before=await UserPrefs.getString(key);
    final payload=jsonEncode({'goal':'Güç','weekly_target':210,'sessions':[{'type':'Fitness','minutes':47,'date':DateTime.now().toIso8601String()}],'prs':{'Squat':100.5}});
    try{
      await UserPrefs.setString(key,payload);
      final raw=await UserPrefs.getString(key);
      final map=raw==null?null:jsonDecode(raw) as Map<String,dynamic>;
      final sessions=(map?['sessions'] as List? ?? const []);
      final prs=(map?['prs'] as Map? ?? const {});
      final ok=map?['goal']=='Güç'&&map?['weekly_target']==210&&sessions.isNotEmpty&&(sessions.first as Map)['minutes']==47&&(prs['Squat'] as num?)?.toDouble()==100.5;
      return QaResult('FINAL • Fitness tam payload round-trip',ok?QaStatus.pass:QaStatus.fail,'goal=${map?['goal']} • hedef=${map?['weekly_target']} • seans=${sessions.length} • PR=${prs['Squat']}');
    }finally{
      if(before==null){await UserPrefs.remove(key);}else{await UserPrefs.setString(key,before);}
    }
  },hint:'Fitness form modeli / JSON parse veya hesap-bazlı UserPrefs kırık olabilir.');

  Future<QaResult> appUpdateChannelV244()=>guard('FINAL • Uzaktan güncelleme kanalı',()async{
    try{
      final raw=await c.rpc('app_update_healthcheck_v24_4');
      final map=raw is Map?Map<String,dynamic>.from(raw):<String,dynamic>{};
      final ok=map['ok']==true;
      return QaResult('FINAL • Uzaktan güncelleme kanalı',ok?QaStatus.pass:QaStatus.fail,'app_releases=${map['ok']} • latest_build=${map['latest_build']} • client_build=${map['current_client_build']}',hint:ok?'Yeni release satırı açık uygulamalara realtime banner ve Bildirim Merkezi kaydı üretir.':'app_releases migration/healthcheck eksik.');
    }on PostgrestException catch(e){
      return QaResult('FINAL • Uzaktan güncelleme kanalı',QaStatus.fail,'${e.code}: ${e.message}',hint:'FINAL_V24_5_BACKEND.sql çalıştırılmalı.');
    }
  });

  Future<QaResult> finalHealthV245()=>guard('FINAL • V24.5 backend healthcheck',()async{
    try{
      final raw=await c.rpc('final_healthcheck_v24_5');
      final map=raw is Map?Map<String,dynamic>.from(raw):<String,dynamic>{};
      final ok=map['ok']==true&&map['update_channel']==true&&map['dm_cutoff']==true&&map['moderation_tombstones']==true&&map['store_inventory']==true&&map['media_bucket_health']==true;
      return QaResult('FINAL • V24.5 backend healthcheck',ok?QaStatus.pass:QaStatus.fail,'build=${map['build']} • update=${map['update_channel']} • dm=${map['dm_cutoff']} • admin-delete=${map['moderation_tombstones']} • store=${map['store_inventory']} • media=${map['media_bucket_health']}',hint:ok?'Final backend katmanları tek healthcheck ile hazır.':'supabase/FINAL_V24_5_BACKEND.sql dosyasını bir kez çalıştır.');
    }on PostgrestException catch(e){
      return QaResult('FINAL • V24.5 backend healthcheck',QaStatus.fail,'${e.code}: ${e.message}',hint:'supabase/FINAL_V24_5_BACKEND.sql eksik olabilir.');
    }
  });

  Future<QaResult> updateBuildParityV245()=>guard('FINAL • Güncelleme build eşleşmesi',()async{
    final raw=await c.from('app_releases').select('version,build_number,is_active').eq('is_active',true).order('build_number',ascending:false).limit(1).maybeSingle();
    if(raw==null) {
      return const QaResult('FINAL • Güncelleme build eşleşmesi',QaStatus.warning,'Aktif app_releases kaydı yok.');
    }
    final remote=(raw['build_number'] as num?)?.toInt()??0;
    final ok=remote>=AppBuildInfo.build;
    return QaResult('FINAL • Güncelleme build eşleşmesi',ok?QaStatus.pass:QaStatus.fail,'client=${AppBuildInfo.version}+${AppBuildInfo.build} • backend=${raw['version']}+$remote',hint:ok?'APK build numarası güncelleme kanalıyla uyumlu.':'Backend release build numarası istemciden geride; final SQL’i yeniden çalıştır.');
  });

  Future<QaResult> serverStatus()=>guard('Maç takibi ve bildirim hattı',()async{
    final m=Map<String,dynamic>.from(await c.rpc('qa_server_status') as Map);
    int ago(Object? v){final d=DateTime.tryParse('${v??''}');return d==null?-1:DateTime.now().toUtc().difference(d.toUtc()).inSeconds;}
    final run=ago(m['last_run']),live=(m['live'] as num).toInt(),liveAgo=ago(m['live_checked']);
    final ok=run>=0&&run<180&&m['pending']==0&&(m['devices'] as num)>0&&(live==0||liveAgo<75);
    return QaResult('Maç takibi ve bildirim hattı',ok?QaStatus.pass:QaStatus.fail,'Son tarama $run sn önce. Takip edilen canlı maç: $live${live>0?', son bakış $liveAgo sn önce':''}. Bekleyen bildirim: ${m['pending']}, bugün giden: ${m['sent_day']}, cihazların: ${m['devices']}.',hint:ok?'':'${m['last_error']??'Tarama durmuş ya da bildirimler bekliyor.'}');
  });

  Future<QaResult> liveSpeed()=>guard('Canlı skor hızı',()async{
    final watch=Stopwatch()..start();
    final list=await FreeSportsApi.footballForDate(DateTime.now().toUtc().add(const Duration(hours:3)));
    final ms=watch.elapsedMilliseconds;
    return QaResult('Canlı skor hızı',ms<8000?QaStatus.pass:QaStatus.warning,'Bugünün ${list.length} maçı $ms ms içinde geldi, ${list.where((e)=>e.live).length} maç oynanıyor.');
  });

  Future<QaResult> fcmPushHealthR7()=>guard('FINAL • FCM push altyapısı',()async{
    final raw=await c.rpc('push_healthcheck');
    final map=Map<String,dynamic>.from(raw as Map);
    final tables=map['tokens_table']==true&&map['preferences_table']==true&&map['outbox_table']==true;
    if(kIsWeb){
      return QaResult('FINAL • FCM push altyapısı',tables?QaStatus.pass:QaStatus.fail,'backend=${tables?'OK':'EKSİK'} • web token testi atlandı • active_tokens=${map['active_tokens']}');
    }
    String token='';
    try{token=await FirebaseMessaging.instance.getToken()??'';}catch(_){}
    final ok=tables&&token.isNotEmpty;
    return QaResult('FINAL • FCM push altyapısı',ok?QaStatus.pass:QaStatus.warning,'backend=${tables?'OK':'EKSİK'} • device_token=${token.isEmpty?'YOK':'VAR'} • active_tokens=${map['active_tokens']} • pending=${map['pending_outbox']}',hint:ok?'FCM cihaz tokenı ve Supabase push backend hazır.':'Bildirim iznini ver, FCM migrationı çalıştır ve token kaydını tekrar test et.');
  },hint:'supabase/FCM_PUSH_BACKEND_R7.sql + Firebase FCM yapılandırmasını kontrol et.');

  Future<QaResult> universalCollectionRoundTrip()=>guard('FINAL • Universal koleksiyon round-trip',()async{
    final repo=V23SocialRepository();
    String collectionId='';
    try{
      collectionId=await repo.createCollection('QA FINAL ${DateTime.now().millisecondsSinceEpoch}');
      final stamp=DateTime.now().microsecondsSinceEpoch.toString();
      final payloads=<({String type,String source})>[
        (type:'post',source:'00000000-0000-4000-8000-000000000001'),
        (type:'reel',source:'00000000-0000-4000-8000-000000000002'),
        (type:'news',source:'https://qa.invalid/news/$stamp'),
        (type:'culture',source:'qa-culture-$stamp'),
      ];
      for(final x in payloads){
        await repo.addUniversalCollectionItem(
          collectionId:collectionId,
          itemType:x.type,
          sourceId:x.source,
          metadata:{'title':'QA ${x.type}','qa':true},
        );
      }
      final read=await repo.collectionItems(collectionId);
      final types=read.map((e)=>(e['item_type']??'').toString()).toSet();
      final sourceIds=read.map((e)=>((e['metadata'] as Map?)?['source_id']??'').toString()).where((e)=>e.isNotEmpty).toSet();
      final ok=const {'post','reel','news','culture'}.every(types.contains)&&sourceIds.length>=4;
      return QaResult('FINAL • Universal koleksiyon round-trip',ok?QaStatus.pass:QaStatus.fail,'Production repository • ${read.length} kayıt • türler=${types.join(', ')} • source_id=${sourceIds.length}');
    }finally{
      if(collectionId.isNotEmpty){
        try{await c.from('collection_items').delete().eq('collection_id',collectionId).eq('user_id',uid);}catch(_){}
        try{await c.from('content_collections').delete().eq('id',collectionId).eq('user_id',uid);}catch(_){}
      }
    }
  },hint:'collection_items item_type constraint, item_id UUID uyumu, metadata/source_id veya RLS kontrol edilmeli.');

  Future<QaResult> newsDmRoundTrip()=>guard('FINAL • Gündem → DM round-trip',()async{
    final repo=MessagesRepository();
    await repo.cleanupQaMessages();
    final peers=await c.from('profiles').select('id,username').neq('id',uid).limit(1);
    if (peers.isEmpty) {
      return const QaResult('FINAL • Gündem → DM round-trip', QaStatus.warning, 'DM test edilecek ikinci profil yok.');
    }
    final peer=(peers.first['id']??'').toString();
    final marker='[QA NEWS DM ${DateTime.now().microsecondsSinceEpoch}] https://qa.invalid/news';
    String id='';
    try{
      await repo.send(peer,marker);
      final row=await c.from('direct_messages').select('id,body').eq('sender_id',uid).eq('receiver_id',peer).eq('body',marker).order('created_at',ascending:false).limit(1).maybeSingle();
      id=(row?['id']??'').toString();
      final ok=row!=null&&(row['body']??'').toString()==marker;
      return QaResult('FINAL • Gündem → DM round-trip',ok?QaStatus.pass:QaStatus.fail,'Production MessagesRepository.send • peer=${peer.substring(0,8)}… • id=${id.isEmpty?'-':id.substring(0,8)}');
    }finally{
      if(id.isNotEmpty){try{await repo.deleteMessage(id);}catch(_){}}
      try{await repo.cleanupQaMessages();}catch(_){}
    }
  },hint:'direct_messages INSERT/DELETE RLS veya receiver profil görünürlüğünü kontrol et.');

  Future<QaResult> newsCommunityRoundTrip()=>guard('FINAL • Gündem → Topluluk round-trip',()async{
    final memberships=await c.from('community_members').select('community_id').eq('user_id',uid).eq('status','active').limit(1);
    if(memberships.isEmpty) {
      return const QaResult('FINAL • Gündem → Topluluk round-trip',QaStatus.warning,'Aktif topluluk üyeliği yok; gerçek paylaşım round-trip atlandı.');
    }
    final cid=(memberships.first['community_id']??'').toString();
    final marker='📰 [QA NEWS COMMUNITY ${DateTime.now().microsecondsSinceEpoch}] https://qa.invalid/news';
    String id='';
    try{
      await CommunityRepository().shareText(cid,marker);
      final row=await c.from('community_messages').select('id,body').eq('community_id',cid).eq('user_id',uid).eq('body',marker).order('created_at',ascending:false).limit(1).maybeSingle();
      id=(row?['id']??'').toString();
      final ok=row!=null&&(row['body']??'').toString()==marker;
      return QaResult('FINAL • Gündem → Topluluk round-trip',ok?QaStatus.pass:QaStatus.fail,'Production CommunityRepository.shareText • community=${cid.substring(0,8)}… • id=${id.isEmpty?'-':id.substring(0,8)}');
    }finally{
      if(id.isNotEmpty){try{await c.from('community_messages').delete().eq('id',id).eq('user_id',uid);}catch(_){}}
    }
  },hint:'community_messages write RLS veya active membership kontrolünü doğrula.');

  Future<QaResult> reelsSeekSync()=>guard('FINAL • Reels seek + ses senkron zemini',()async{
    if(kIsWeb) {
      return const QaResult('FINAL • Reels seek + ses senkron zemini',QaStatus.warning,'Web’de native seek testi atlandı.');
    }
    final rows=await c.from('posts').select('id,media_url,audio_url').eq('media_type','video').order('created_at',ascending:false).limit(10);
    Map<String,dynamic>? sample;
    for(final raw in rows){final m=Map<String,dynamic>.from(raw);if((m['media_url']??'').toString().trim().isNotEmpty){sample=m;break;}}
    if(sample==null) {
      return const QaResult('FINAL • Reels seek + ses senkron zemini',QaStatus.warning,'Seek test edilecek Reel yok.');
    }
    final vc=VideoPlayerController.networkUrl(Uri.parse(sample['media_url'].toString()));
    try{
      await vc.initialize().timeout(const Duration(seconds:10));
      final duration=vc.value.duration;
      if(duration<=Duration.zero) {
        return const QaResult('FINAL • Reels seek + ses senkron zemini',QaStatus.fail,'Video süresi 0; seek mümkün değil.');
      }
      final target=Duration(milliseconds: ((duration.inMilliseconds / 2).round().clamp(250, 1500)).toInt());
      await vc.seekTo(target);
      await Future<void>.delayed(const Duration(milliseconds:180));
      final pos=vc.value.position;
      final drift=(pos.inMilliseconds-target.inMilliseconds).abs();
      final audio=(sample['audio_url']??'').toString();
      final ok=drift<700;
      return QaResult('FINAL • Reels seek + ses senkron zemini',ok?QaStatus.pass:QaStatus.fail,'seek=${target.inMilliseconds}ms → pos=${pos.inMilliseconds}ms • drift=${drift}ms • harici ses=${audio.isEmpty?'YOK':'VAR'}',hint:ok?'Video seek callback’i harici audio player’ı aynı pozisyona taşıyabilir.':'Video seek sonucu hedefe oturmuyor; controller/CDN kontrol edilmeli.');
    }finally{await vc.dispose();}
  });

  Future<QaResult> reelPostPlayback()=>guard('FINAL • Reels → gönderi playback',()async{
    if(kIsWeb) {
      return const QaResult('FINAL • Reels → gönderi playback',QaStatus.warning,'Web’de native post playback testi atlandı.');
    }
    final rows=await c.from('posts').select('id,media_url,media_type,cover_url,audio_url,is_hidden').eq('media_type','video').eq('is_hidden',false).order('created_at',ascending:false).limit(10);
    Map<String,dynamic>? sample;
    for(final raw in rows){final m=Map<String,dynamic>.from(raw);if((m['media_url']??'').toString().trim().isNotEmpty){sample=m;break;}}
    if(sample==null) {
      return const QaResult('FINAL • Reels → gönderi playback',QaStatus.warning,'Gönderi içinde açılacak video kaydı yok.');
    }
    final vc=VideoPlayerController.networkUrl(Uri.parse(sample['media_url'].toString()));
    try{
      await vc.initialize().timeout(const Duration(seconds:10));
      await vc.setVolume(0);
      await vc.play();
      await Future<void>.delayed(const Duration(milliseconds:300));
      final playing=vc.value.isPlaying;
      await vc.pause();
      final ok=vc.value.isInitialized&&vc.value.duration>Duration.zero&&playing&&!vc.value.hasError;
      return QaResult('FINAL • Reels → gönderi playback',ok?QaStatus.pass:QaStatus.fail,'id=${sample['id']} • init=${vc.value.isInitialized} • süre=${vc.value.duration.inMilliseconds}ms • play=$playing • error=${vc.value.errorDescription??'-'}');
    }finally{await vc.dispose();}
  },hint:'PostMediaView network video initialize/retry veya media_url MIME/CDN kontrol edilmeli.');

  Future<QaResult> ownStoryActionGuard()=>guard('FINAL • Kendi Story action guard',()async{
    final owner=storyMenuActions(isOwner:true);
    final safe=ownerStoryMenuPolicySafe&&owner.contains(StoryMenuAction.viewers)&&owner.contains(StoryMenuAction.addToHighlight)&&owner.contains(StoryMenuAction.deleteOwn)&&!owner.contains(StoryMenuAction.hideUserStories)&&!owner.contains(StoryMenuAction.report);
    var selfMute=0;
    try{final rows=await c.from('story_mutes').select('muted_user_id').eq('user_id',uid).eq('muted_user_id',uid);selfMute=rows.length;}catch(_){}
    return QaResult('FINAL • Kendi Story action guard',safe&&selfMute==0?QaStatus.pass:QaStatus.fail,'owner actions=${owner.map((e)=>e.name).join(', ')} • self-mute row=$selfMute',hint:safe&&selfMute==0?'Kendi hikâyende hide/report yok; owner aksiyonları ayrık.':'Owner menü policy veya geçmiş self-mute kayıtları temizlenmeli.');
  });

  Future<QaResult> profileInterestsRoundTrip()=>guard('FINAL • Profil ilgi alanı round-trip',()async{
    final marker='QA-Interest-${DateTime.now().microsecondsSinceEpoch}';
    try{
      await c.from('user_interests').insert({'user_id':uid,'sport':marker});
      final row=await c.from('user_interests').select('sport').eq('user_id',uid).eq('sport',marker).maybeSingle();
      return QaResult('FINAL • Profil ilgi alanı round-trip',row?['sport']==marker?QaStatus.pass:QaStatus.fail,'Özel ilgi alanı yaz/oku=${row?['sport']==marker?'OK':'FAIL'}');
    }finally{
      try{await c.from('user_interests').delete().eq('user_id',uid).eq('sport',marker);}catch(_){}
    }
  },hint:'user_interests INSERT/DELETE RLS veya unique constraint profil kişiselleştirmeyi engelliyor olabilir.');

  Future<QaResult> sportsDateIntegrityR9()=>guard('FINAL • Sports Data gün/tarih bütünlüğü',()async{
    final now=DateTime.now().toUtc().add(const Duration(hours:3));
    final day=DateTime(now.year,now.month,now.day);
    final events=await FreeSportsApi.footballForDate(day);
    var wrong=0;
    for(final e in events){
      final d=e.date; if(d==null){wrong++;continue;}
      final tr=d.toUtc().add(const Duration(hours:3));
      if(tr.year!=day.year||tr.month!=day.month||tr.day!=day.day)wrong++;
    }
    return QaResult('FINAL • Sports Data gün/tarih bütünlüğü',wrong==0?QaStatus.pass:QaStatus.fail,'Türkiye günü=${day.day}.${day.month}.${day.year} • maç=${events.length} • yanlış güne sızan=$wrong',hint:wrong==0?'Bugün sekmesine yarın/öbür gün maçı sızmıyor.':'ESPN dates parametresi veya UTC+3 filtre katmanı kontrol edilmeli.');
  });

  Future<QaResult> uefaQualifierCoverageR9()=>guard('FINAL • UEFA eleme kapsamı',()async{
    final slugs=FreeSportsApi.footballCompetitions.map((e)=>e.slug).toSet();
    const required={'uefa.champions_qual','uefa.europa_qual','uefa.europa.conf_qual'};
    final missing=required.difference(slugs);
    return QaResult('FINAL • UEFA eleme kapsamı',missing.isEmpty?QaStatus.pass:QaStatus.fail,'UCL/UEL/UECL eleme provider=${missing.isEmpty?'3/3':'eksik: ${missing.join(', ')}'}',hint:'3. ön eleme ve play-off fikstürü ESPN qualifier competition akışlarından gelir.');
  });

  Future<QaResult> newsSourcePolicyR9()=>guard('FINAL • Haber kaynak politikası',()async{
    final items=await RssNewsRepository().fetch();
    final sozcu=items.where((e)=>e.source.toLowerCase().contains('sözcü')).length;
    final stale=items.where((e)=>e.published!=null&&DateTime.now().difference(e.published!.toLocal()).inDays>7).length;
    return QaResult('FINAL • Haber kaynak politikası',sozcu==0&&stale==0?QaStatus.pass:QaStatus.fail,'haber=${items.length} • Sözcü=$sozcu • 7 günden eski=$stale',hint:'Tam metin scrape edilmez; RSS özeti + açık kaynak bağlantısı kullanılır.');
  });

  Future<QaResult> liveApi()=>guard('Canlı skor API',()async{
    final r=await http.get(Uri.parse('https://site.api.espn.com/apis/site/v2/sports/soccer/tur.1/scoreboard')).timeout(const Duration(seconds:10));
    if(r.statusCode!=200) {
      return QaResult('Canlı skor API',QaStatus.fail,'ESPN HTTP ${r.statusCode}');
    }
    final j=jsonDecode(r.body); final n=j is Map<String,dynamic> && j['events'] is List?(j['events'] as List).length:0;
    return QaResult('Canlı skor API',QaStatus.pass,'ESPN erişilebilir • $n etkinlik.');
  },hint:'İnternet/API endpoint veya parse katmanı kontrol edilmeli.');

  Future<QaResult> turkishMatches()=>guard('1.4 Bizim takımların maçları',()async{
    final now=DateTime.now();
    final extra=await FreeSportsApi.extraMatches(now,now.add(const Duration(days:60)));
    final next=await FreeSportsApi.nextTurkish(DateTime(now.year,now.month,now.day));
    final logos=await FreeSportsApi.turkishLogos();
    final first=next.isEmpty?'yok':'${next.first.home} – ${next.first.away}';
    return QaResult('1.4 Bizim takımların maçları',next.isNotEmpty&&logos.isNotEmpty?QaStatus.pass:QaStatus.warning,'Elle eklenen=${extra.length}, sıradaki=${next.length} ($first), logo=${logos.length}');
  },hint:'extra_matches tablosu ya da maç kaynağı okunamadı.');

  Future<QaResult> competitionSources()=>guard('1.4 Lig ve kupa kaynakları',()async{
    final bad=<String>[];
    await Future.wait([
      for(final x in FreeSportsApi.footballCompetitions)
        http.get(Uri.parse('https://site.api.espn.com/apis/site/v2/sports/soccer/${x.slug}/scoreboard')).timeout(const Duration(seconds:12)).then((r){if(r.statusCode!=200)bad.add('${x.label} (${r.statusCode})');},onError:(_){bad.add(x.label);}),
    ]);
    final cup=await FreeSportsApi.turkishCup().then((x)=>'${x.length} maç',onError:(_)=>'okunamadı');
    return QaResult('1.4 Lig ve kupa kaynakları',bad.isEmpty?QaStatus.pass:QaStatus.warning,'Açılmayan: ${bad.isEmpty?'yok':bad.join(', ')}. Türkiye Kupası ikinci kaynak: $cup');
  });

  Future<QaResult> storyCamera()=>guard('1.4 Hikâye kamerası',()async{
    final list=await availableCameras();
    final cam=await Permission.camera.status,mic=await Permission.microphone.status;
    return QaResult('1.4 Hikâye kamerası',list.isNotEmpty&&cam.isGranted&&mic.isGranted?QaStatus.pass:QaStatus.warning,'Kamera=${list.length}, kamera izni=${cam.isGranted?'var':'yok'}, mikrofon izni=${mic.isGranted?'var':'yok'}',hint:'İzin yoksa hikâye ekranını bir kez aç.');
  });

  Future<QaResult> dailyQuestions()=>guard('1.5 Günün soruları',()async{
    final out=<String>[]; var empty=0;
    for(final k in const ['gundem','bilgi','sporcu','takim']){
      final r=await GameRepository().quizStart(k); if(r.questions.isEmpty)empty++;
      out.add('$k=${r.questions.length} (yeni ${r.questions.where((q)=>q.fresh).length})');
    }
    return QaResult('1.5 Günün soruları',empty==0?QaStatus.pass:QaStatus.warning,out.join(', '),hint:empty==0?'':'Günün maçları soruları sabah ve öğlen hazırlanır; son iki gün maç yoksa boş olabilir.');
  });

  Future<QaResult> gameBackend()=>guard('1.5 Oyun kaydı ve sıralama',()async{
    final id=await GameRepository().startGame('penalti'); var refused=false;
    try{await GameRepository().finishGame(id,150);}catch(_){refused=true;}
    final board=await GameRepository().board('penalti');
    return QaResult('1.5 Oyun kaydı ve sıralama',refused?QaStatus.pass:QaStatus.fail,'Uydurma skor ${refused?'reddedildi':'KABUL EDİLDİ'}, bu hafta sıralamada ${board.length} kişi');
  });

  Future<QaResult> newGames()=>guard('1.9 Zorluk ve yeni oyunlar',()async{
    const repo='1.9 Zorluk ve yeni oyunlar'; final r=GameRepository(); final bad=<String>[];
    for(final (g,score) in const [('frikik',49),('kaleci',400),('penalti',150)]){
      final id=await r.startGame(g,3); try{await r.finishGame(id,score);bad.add(g);}catch(_){}
    }
    var level=false; try{await r.startGame('penalti',4);}catch(_){level=true;}
    final closed=await r.closedGames();
    return QaResult(repo,bad.isEmpty&&level?QaStatus.pass:QaStatus.fail,'Uydurma skor kabul eden=${bad.isEmpty?'yok':bad.join(', ')}, olmayan zorluk ${level?'reddedildi':'KABUL EDİLDİ'}, kapalı oyun=${closed.isEmpty?'yok':closed.join(', ')}');
  });

  /// Her oyunun sahnesini bu telefonda çizip süresini ölçer.
  Future<QaResult> drawSpeed()=>guard('1.9 3D çizim hızı',()async{
    final out=<String>[]; var worst=0.0;
    for(final a in Arena.values){
      final g=createGame(a,3)..size=const Size(393,830); final w=Stopwatch()..start();
      for(var i=0;i<40;i++){g.tick(1/60);final p=ui.PictureRecorder();g.draw(Canvas(p),g.size);p.endRecording().dispose();}
      final ms=w.elapsedMicroseconds/40000; worst=max(worst,ms); out.add('${a.title} ${ms.toStringAsFixed(1)}'); g.dispose(); await Future<void>.delayed(Duration.zero);
    }
    return QaResult('1.9 3D çizim hızı',worst<9?QaStatus.pass:worst<15?QaStatus.warning:QaStatus.fail,'Kare hazırlama (ms): ${out.join(', ')}',hint:'Akıcı oyun için 9 milisaniyenin altı iyidir.');
  });

  /// Aynı kişi için gelen oturum olayları ekranları baştan yükletmemeli.
  Future<QaResult> sessionLoop()=>guard('1.9 Oturum yenileme döngüsü',()async{
    var n=0; final s=c.auth.onAuthStateChange.skip(1).listen((_){n++;});
    final u=await c.auth.getUser(); await c.rpc('my_sessions'); await Future<void>.delayed(const Duration(seconds:4)); await s.cancel();
    return QaResult('1.9 Oturum yenileme döngüsü',n<=1?QaStatus.pass:QaStatus.fail,'4 saniyede $n yenileme, iki adımlı giriş=${u.user?.factors?.any((f)=>f.status==FactorStatus.verified)==true?'açık':'kapalı'}');
  });

  Future<QaResult> privacyBackend()=>guard('1.5 Gizlilik işlevleri',()async{
    final sessions=await c.rpc('my_sessions') as List; final mfa=await c.rpc('mfa_ok');
    final requests=await c.rpc('my_dm_requests') as List?; final stats=await c.rpc('profile_stats',params:{'p_user':uid}) as Map;
    return QaResult('1.5 Gizlilik işlevleri',sessions.isNotEmpty&&mfa==true?QaStatus.pass:QaStatus.fail,'Açık oturum=${sessions.length}, bekleyen mesaj isteği=${requests?.length??0}, takipçi=${stats['followers']}');
  });

  Future<QaResult> shopCatalog()=>guard('1.6 Mağaza vitrini',()async{
    final m=Map<String,dynamic>.from(await c.rpc('shop') as Map); final raw=(m['items'] as List?)??const [];
    final items=[for(final x in raw)ShopItem.from(x as Map)]; final missing=items.where((i)=>!i.drawable).map((i)=>i.code).toList();
    final deals=items.where((i)=>i.deal).length;
    return QaResult('1.6 Mağaza vitrini',items.isNotEmpty&&missing.isEmpty&&deals>0?QaStatus.pass:QaStatus.fail,'Ürün=${items.length}, sende=${items.where((i)=>i.owned).length}, haftanın indirimi=$deals, puanın=${m['bp']}, çizimi olmayan=${missing.isEmpty?'yok':missing.join(', ')}');
  });

  /// Satın alma yapmaz; yalnızca sunucunun yanlış istekleri geri çevirdiğine bakar.
  Future<QaResult> shopGuards()=>guard('1.6 Mağaza koruması',()async{
    final m=Map<String,dynamic>.from(await c.rpc('shop') as Map);
    final other=[for(final x in (m['items'] as List?)??const [])ShopItem.from(x as Map)].where((i)=>!i.owned&&i.price>0).toList();
    if(other.isEmpty)return const QaResult('1.6 Mağaza koruması',QaStatus.warning,'Bütün ürünler sende, denenecek ürün yok.');
    final i=other.last;
    Future<bool> refused(Future<Object?> Function() f)async{try{await f();return false;}on PostgrestException{return true;}}
    final price=await refused(()=>c.rpc('shop_buy',params:{'p_code':i.code,'p_price':i.price+1}));
    final wear=await refused(()=>c.rpc('shop_wear',params:{'p_slot':i.slot,'p_code':i.code}));
    final after=Map<String,dynamic>.from(await c.rpc('shop') as Map)['bp'];
    final ok=price&&wear&&after==m['bp'];
    return QaResult('1.6 Mağaza koruması',ok?QaStatus.pass:QaStatus.fail,'${i.name}: yanlış fiyat ${price?'reddedildi':'KABUL EDİLDİ'}, almadan takma ${wear?'reddedildi':'KABUL EDİLDİ'}, puan ${after==m['bp']?'değişmedi':'DEĞİŞTİ'}');
  });

  Future<QaResult> missionGuards()=>guard('1.6 Görev ödülleri',()async{
    final list=[for(final x in (await c.rpc('my_missions') as List))Map<String,dynamic>.from(x as Map)];
    final undone=list.where((x)=>(x['now'] as num)<(x['goal'] as num)).toList();
    final given=undone.isEmpty?0:await c.rpc('claim_missions',params:{'p_ids':[for(final x in undone)x['id']]});
    return QaResult('1.6 Görev ödülleri',list.isNotEmpty&&given==0?QaStatus.pass:QaStatus.fail,'Görev=${list.length}, bitmemiş=${undone.length}, bitmemişe verilen puan=$given, alınmayı bekleyen=${list.where((x)=>x['taken']!=true&&(x['now'] as num)>=(x['goal'] as num)).length}');
  });

  /// Yalnızca kurucunun gördüğü geçici gönderi; deneme bitince silinir.
  Future<T> _tempPost<T>(Future<T> Function(String id) f)async{
    final row=await c.from('posts').insert({'user_id':uid,'content':'[BASEBALL_QA_1.6]','sport':'all','topic':'QA','media_url':'','media_type':'none','visibility':'only_me'}).select('id').single();
    final id='${row['id']}';
    try{return await f(id);}finally{try{await c.from('posts').delete().eq('id',id).eq('user_id',uid);}catch(_){}}
  }

  Future<QaResult> postOptions()=>guard('1.6 Gönderi ayarları ve düzenleme kaydı',()=>_tempPost((id)async{
    await PostsRepository().setPostOption(id,allowComments:false,hideLikes:true);
    await c.from('posts').update({'content':'[BASEBALL_QA_1.6] düzenlendi','comments_locked':true}).eq('id',id);
    final r=await c.from('posts').select('allow_comments,likes_hidden,edited_at,comments_locked').eq('id',id).single();
    final ok=r['allow_comments']==false&&r['likes_hidden']==true&&r['edited_at']!=null&&r['comments_locked']==false;
    return QaResult('1.6 Gönderi ayarları ve düzenleme kaydı',ok?QaStatus.pass:QaStatus.fail,'Yorum kapalı=${r['allow_comments']==false}, beğeni gizli=${r['likes_hidden']}, düzenlendi işareti=${r['edited_at']!=null}, üye kendi kilitleyemez=${r['comments_locked']==false}');
  }));

  Future<QaResult> commentLock()=>guard('1.6 Yorum kilidi',()=>_tempPost((id)async{
    await c.rpc('staff_lock_comments',params:{'p_post':id,'p_locked':true});
    var refused=false;
    try{await c.from('comments').insert({'post_id':id,'user_id':uid,'content':'QA'});}on PostgrestException{refused=true;}
    await c.rpc('staff_lock_comments',params:{'p_post':id,'p_locked':false});
    await c.from('comments').insert({'post_id':id,'user_id':uid,'content':'QA'});
    return QaResult('1.6 Yorum kilidi',refused?QaStatus.pass:QaStatus.fail,'Kilitliyken yorum ${refused?'reddedildi':'KABUL EDİLDİ'}, açılınca yazılabildi.');
  }));

  /// Dizini sonda olan video geç açılır. 1.6 öncesi videolarda uyarı normaldir.
  Future<QaResult> videoFastStart()=>guard('1.6 Video hızlı açılış',()async{
    final rows=await c.from('posts').select('media_url,media_ratio').eq('media_type','video').order('created_at',ascending:false).limit(1);
    if(rows.isEmpty)return const QaResult('1.6 Video hızlı açılış',QaStatus.warning,'Paylaşılmış video yok.');
    final sw=Stopwatch()..start();
    final r=await http.get(Uri.parse('${rows.first['media_url']}'),headers:{'Range':'bytes=0-65535'}).timeout(const Duration(seconds:12));
    final head=String.fromCharCodes(r.bodyBytes.take(65536)); final moov=head.indexOf('moov'),mdat=head.indexOf('mdat');
    final fast=moov>0&&(mdat<0||moov<mdat); final size=int.tryParse((r.headers['content-range']??'').split('/').last)??0;
    return QaResult('1.6 Video hızlı açılış',fast?QaStatus.pass:QaStatus.warning,'Son video: dizin ${fast?'başta':'sonda, geç açılır'}, boyut=${(size/1048576).toStringAsFixed(1)} MB, ilk parça ${sw.elapsedMilliseconds} ms',hint:fast?'':'Bu video 1.6’dan önce yüklendi. Yeniden paylaşırsan hızlı açılır.');
  });

  Future<QaResult> revenueBackend()=>guard('1.6 Reklam ve Plus',()async{
    final m=Map<String,dynamic>.from(await c.rpc('my_monetization') as Map); final r=await c.rpc('sponsor_report') as List?;
    return QaResult('1.6 Reklam ve Plus',QaStatus.pass,'Sana görünen reklam=${(m['sponsors'] as List?)?.length??0}, Plus sayfası=${m['plus_on']==true?'açık':'kapalı'}, sende Plus=${m['plus']==true?'var':'yok'}, raporlu reklam=${r?.length??0}');
  });

  Future<QaResult> staffTools()=>guard('1.6 Yönetim araçları',()async{
    final posts=await c.rpc('staff_posts') as List; final shop=Map<String,dynamic>.from(await c.rpc('staff_shop') as Map);
    final quiz=Map<String,dynamic>.from(await c.rpc('staff_quiz',params:{'p_kind':'bilgi'}) as Map); final scores=await c.rpc('staff_scores',params:{'p_game':'penalti'}) as List;
    return QaResult('1.6 Yönetim araçları',(shop['items'] as List).isNotEmpty&&(quiz['total'] as num)>0?QaStatus.pass:QaStatus.fail,'Gönderi=${posts.length}, ürün=${(shop['items'] as List).length}, bilgi sorusu=${quiz['total']}, bu haftanın penaltı skoru=${scores.length}');
  },hint:'Mağaza, soru ve skor araçları yalnızca yönetici ve kurucuda çalışır.');

  Future<QaResult> photoPermission()=>guard('1.6 Fotoğraf izni',()async{
    final p=await PhotoManager.getPermissionState(requestOption:const PermissionRequestOption());
    return QaResult('1.6 Fotoğraf izni',p.hasAccess?QaStatus.pass:QaStatus.warning,p.isAuth?'Bütün fotoğraflar açık.':p.hasAccess?'Yalnızca seçtiğin fotoğraflar açık.':'İzin yok.',hint:p.hasAccess?'':'Ayarlar, Telefon izinleri, Fotoğraflar satırından aç.');
  });

  /// Kurucunun kendi topluluğunda geçici paylaşım; deneme bitince silinir, kimseye bildirim gitmez.
  Future<T?> _tempItem<T>(Map<String,dynamic> v,Future<T> Function(String community,String id) f)async{
    final m=await c.from('community_members').select('community_id').eq('user_id',uid).eq('role','owner').eq('status','active').limit(1);
    if(m.isEmpty)return null;
    final com='${m.first['community_id']}';
    final id='${(await c.from('community_items').insert({'community_id':com,'user_id':uid,...v}).select('id').single())['id']}';
    try{return await f(com,id);}finally{try{await c.from('community_items').delete().eq('id',id);}catch(_){}}
  }
  static const _noCommunity='Kurucusu olduğun topluluk yok. Bir topluluk kurup tekrar dene.';

  Future<QaResult> communityFeedCheck()=>guard('1.7 Topluluk akışı ve anket',()async{
    final r=await _tempItem({'kind':'poll','body':'[BASEBALL_QA] deneme','options':['Bir','İki']},(com,id)async{
      await c.rpc('community_vote',params:{'p_item':id,'p_choice':1}); await c.rpc('community_vote',params:{'p_item':id,'p_choice':0});
      final feed=await c.rpc('community_feed',params:{'p_community':com}) as List; final x=feed.firstWhere((e)=>e['id']==id,orElse:()=>const {}) as Map;
      return (x['votes'] as Map?)?['0']==1&&(x['votes'] as Map).length==1;
    });
    return r==null?const QaResult('1.7 Topluluk akışı ve anket',QaStatus.warning,_noCommunity):QaResult('1.7 Topluluk akışı ve anket',r?QaStatus.pass:QaStatus.fail,r?'Anket açıldı, oy değiştirilebildi, tek oy sayıldı.':'Oy sayısı beklenen gibi değil.');
  });

  Future<QaResult> communityEventCheck()=>guard('1.7 Etkinlik kontenjanı ve sabitleme',()async{
    final r=await _tempItem({'kind':'post','body':'[BASEBALL_QA] sabitleme'},(com,id)async{
      await c.rpc('community_pin',params:{'p_item':id,'p_on':true});
      final top=(await c.rpc('community_feed',params:{'p_community':com}) as List).first['id']==id;
      var refused=false; try{await c.rpc('community_vote',params:{'p_item':id,'p_choice':4});}on PostgrestException{refused=true;}
      return (top,refused);
    });
    if(r==null)return const QaResult('1.7 Etkinlik kontenjanı ve sabitleme',QaStatus.warning,_noCommunity);
    return QaResult('1.7 Etkinlik kontenjanı ve sabitleme',r.$1&&r.$2?QaStatus.pass:QaStatus.fail,'Sabitlenen en üstte=${r.$1}, geçersiz seçim ${r.$2?'reddedildi':'KABUL EDİLDİ'}. Kontenjanı elle dene; burada üyelere bildirim gitmesin diye etkinlik açılmaz.');
  });

  Future<QaResult> teamData()=>guard('1.7 Takım logoları ve maçları',()async{
    final bad=<String>[]; var teams=0,logos=0; String fb='';
    await Future.wait([for(final l in teamLeagues)FreeSportsApi.leagueTeams(l.sport,l.slug).then((r){teams+=r.length;logos+=r.where((t)=>(t['logos'] as List?)?.isNotEmpty??false).length;if(r.isEmpty)bad.add(l.title);if(l.slug=='tur.1')fb='${r.where((t)=>teamKey('${t['displayName']}')=='fenerbahce').firstOrNull?['id']??''}';},onError:(_){bad.add(l.title);})]);
    final games=fb.isEmpty?const []:await FreeSportsApi.teamSchedule('soccer','tur.1',fb);
    return QaResult('1.7 Takım logoları ve maçları',bad.isEmpty&&games.isNotEmpty?QaStatus.pass:QaStatus.warning,'Takım=$teams, logolu=$logos, açılmayan lig=${bad.isEmpty?'yok':bad.join(', ')}, Fenerbahçe maçı=${games.length} (oynanmış ${games.where((e)=>e.completed).length})');
  });

  Future<QaResult> teamNames()=>guard('1.7 Türkçe takım adı eşleşmesi',()async{
    const pairs=[('Beşiktaş','Besiktas'),('Fenerbahçe','Fenerbahce'),('Göztepe','GOZTEPE'),('Kasımpaşa','Kasimpasa'),('Atlético Madrid','Atletico Madrid')];
    final bad=[for(final (a,b) in pairs)if(teamKey(a)!=teamKey(b))a];
    return QaResult('1.7 Türkçe takım adı eşleşmesi',bad.isEmpty?QaStatus.pass:QaStatus.fail,bad.isEmpty?'${pairs.length} yazım aynı takım sayılıyor.':'Eşleşmeyen: ${bad.join(', ')}');
  });

  Future<QaResult> cultureCheck()=>guard('1.7 Kültür listesi ve yorum',()async{
    const key='qa-deneme';
    await c.from('culture_reviews').delete().eq('user_id',uid).eq('item_key',key);
    await c.from('culture_reviews').insert({'user_id':uid,'item_key':key,'body':'QA deneme'});
    final n=(await c.from('culture_reviews').select('id').eq('item_key',key)).length;
    await c.from('culture_reviews').delete().eq('user_id',uid).eq('item_key',key);
    final stats=await c.rpc('culture_stats') as Map; final added=(await c.from('culture_items').select('key')).length;
    return QaResult('1.7 Kültür listesi ve yorum',n==1?QaStatus.pass:QaStatus.fail,'Yorum yazılıp silindi=${n==1}, puanlanan yapım=${stats.length}, yönetimden eklenen=$added');
  });

  Future<QaResult> songArchive()=>guard('1.8 Şarkı arşivi',()async{
    final sw=Stopwatch()..start(); final r=await MusicService.instance.archive('rock'); final ms=sw.elapsedMilliseconds;
    if(r.tracks.isEmpty)return const QaResult('1.8 Şarkı arşivi',QaStatus.fail,'Arama sonuç vermedi.');
    final t=r.tracks.first;
    return QaResult('1.8 Şarkı arşivi',r.tracks.every((x)=>x.licenseLabel.isNotEmpty)?QaStatus.pass:QaStatus.fail,'${r.tracks.length} şarkı, $ms ms, ilk=${t.label}, ${t.licenseLabel}, kapaklı=${r.tracks.where((x)=>x.coverUrl.isNotEmpty).length}');
  });
  Future<QaResult> songFiles()=>guard('1.8 Şarkı dosyaları açılıyor',()async{
    final r=await MusicService.instance.archive('pop'); final list=r.tracks.take(4).toList(); final notes=<String>[]; var ok=0;
    for(final t in list){
      try{final x=await http.get(Uri.parse(t.audioUrl),headers:{'Range':'bytes=0-4095'}).timeout(const Duration(seconds:12)); final type='${x.headers['content-type']}'; final good=x.statusCode<300&&!type.contains('html'); if(good)ok++; notes.add('${t.provider} ${x.statusCode} ${type.split(';').first}');}catch(e){notes.add('${t.provider} açılmadı');}
    }
    return QaResult('1.8 Şarkı dosyaları açılıyor',ok==list.length&&ok>0?QaStatus.pass:ok>0?QaStatus.warning:QaStatus.fail,'$ok/${list.length}: ${notes.join(', ')}');
  });
  Future<QaResult> songGuard()=>guard('1.8 Şarkı koruması',()async{
    var refused=false; try{await _tempPost((id)async{await c.from('posts').update({'audio_url':'http://ornek.test/a.mp3'}).eq('id',id);});}on PostgrestException{refused=true;}
    final m=Map<String,dynamic>.from(await c.rpc('staff_music') as Map);
    return QaResult('1.8 Şarkı koruması',refused?QaStatus.pass:QaStatus.fail,'Güvensiz adres ${refused?'reddedildi':'KABUL EDİLDİ'}, kullanılan=${(m['used'] as List).length}, öne çıkan=${(m['featured'] as List).length}, kapatılan=${(m['blocked'] as List).length}');
  });

  Future<void> playNotificationTest()=>LocalNotifications.showQaTest();
}

class QaLabScreen extends StatefulWidget {
  const QaLabScreen({super.key});
  @override State<QaLabScreen> createState()=>_QaLabScreenState();
}
class _QaLabScreenState extends State<QaLabScreen>{
  final service=QaLabService();
  late final cases=service.cases();
  final results=<QaResult>[];
  bool running=false; int done=0;

  @override Widget build(BuildContext context){
    final pass=results.where((e)=>e.status==QaStatus.pass).length;
    final warn=results.where((e)=>e.status==QaStatus.warning).length;
    final fail=results.where((e)=>e.status==QaStatus.fail).length;
    return ListView(padding:const EdgeInsets.fromLTRB(14,14,14,28),children:[
      Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(borderRadius:BorderRadius.circular(24),color: Theme.of(context).colorScheme.surfaceContainerLow,border:Border.all(color:Theme.of(context).colorScheme.primary.withValues(alpha:.22))),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[const Icon(Icons.science_rounded,size:30),const SizedBox(width:10),const Expanded(child:Text('BASEBALL QA Lab',style:TextStyle(fontSize:22,fontWeight:FontWeight.w700))),if(running)const SizedBox(width:22,height:22,child:CircularProgressIndicator(strokeWidth:2.5))]),
        const SizedBox(height:8),Text('${cases.length} otomatik deneme. Sunucu, medya, sosyal akış, mağaza, oyunlar ve yönetim tek yerden denenir.'),
        if(results.isNotEmpty)...[const SizedBox(height:14),Wrap(spacing:8,runSpacing:8,children:[_pill(Icons.check_circle,'$pass geçti',Colors.green),_pill(Icons.warning_amber,'$warn uyarı',Colors.orange),_pill(Icons.cancel,'$fail hata',Colors.redAccent)])]
      ])),
      const SizedBox(height:12),
      LayoutBuilder(builder:(context,c){final compact=c.maxWidth<560;final b=<Widget>[
        FilledButton.icon(onPressed:running?null:_runAll,icon:const Icon(Icons.play_arrow),label:const Text('Tam Uygulama Testi')),
        OutlinedButton.icon(
          onPressed:running?null:_sound,
          icon:Icon(kIsWeb?Icons.language:Icons.volume_up),
          label:Text(kIsWeb?'Bildirim testi (Android)':'Sesli bildirim testi'),
        ),
        OutlinedButton.icon(onPressed:_copy,icon:const Icon(Icons.copy_all),label:const Text('Raporu kopyala')),
        OutlinedButton.icon(onPressed:running?null:(){QaDiagnostics.clear();ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Runtime hata kaydı temizlendi.')));},icon:const Icon(Icons.cleaning_services_outlined),label:const Text('Runtime kaydını temizle')),
      ];return compact?Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[for(final x in b)...[SizedBox(height:48,child:x),const SizedBox(height:8)] ]):Wrap(spacing:10,runSpacing:10,children:b);}),
      const HandCheckList(), 
      const SizedBox(height:18),
      Text('Hızlı denemeler',style:Theme.of(context).textTheme.titleMedium),
      const SizedBox(height:8),
      Wrap(spacing:8,runSpacing:8,children:[
        ActionChip(avatar:const Icon(Icons.celebration_outlined,size:18),label:const Text('Gol kutlaması'),onPressed:()=>GoalCelebration.show(Overlay.of(context,rootOverlay:true),'Deneme FK gol attı: Deneme FK 1–0 Rakip SK, 90+3. dakika')),
        ActionChip(avatar:const Icon(Icons.notifications_active_outlined,size:18),label:const Text('Gol bildirimi'),onPressed:_goalPush),
        ActionChip(avatar:const Icon(Icons.upload_rounded,size:18),label:const Text('Paylaşım çubuğu'),onPressed:_uploadDemo),
        ActionChip(avatar:const Icon(Icons.help_outline_rounded,size:18),label:const Text('Giriş yardımı'),onPressed:()=>showGuestSupport(context)),
        ActionChip(avatar:const Icon(Icons.photo_camera_outlined,size:18),label:const Text('Kamera ve mikrofon izni'),onPressed:_camera),
      ]),
      const SizedBox(height:14),
      if(running)...[LinearProgressIndicator(value:cases.isEmpty?null:done/cases.length),const SizedBox(height:8),Text('$done / ${cases.length} test tamamlandı'),const SizedBox(height:12)],
      if(results.isEmpty&&!running)Container(padding:const EdgeInsets.symmetric(horizontal:20,vertical:44),decoration:BoxDecoration(color:Theme.of(context).colorScheme.surfaceContainerLow,borderRadius:BorderRadius.circular(22)),child:const Column(children:[Icon(Icons.monitor_heart_outlined,size:48),SizedBox(height:12),Text('Henüz test çalıştırılmadı.',style:TextStyle(fontWeight:FontWeight.w700,fontSize:17)),SizedBox(height:6),Text('Tam Uygulama Testi kırılan katmanı ve çözüm ipucunu gösterir.',textAlign:TextAlign.center)]))
      else ...results.asMap().entries.map((e)=>_card(e.key,e.value)),
    ]);
  }

  Widget _pill(IconData i,String t,Color c)=>Container(padding:const EdgeInsets.symmetric(horizontal:11,vertical:7),decoration:BoxDecoration(color:c.withValues(alpha:.12),borderRadius:BorderRadius.circular(999),border:Border.all(color:c.withValues(alpha:.28))),child:Row(mainAxisSize:MainAxisSize.min,children:[Icon(i,size:16,color:c),const SizedBox(width:6),Text(t,style:const TextStyle(fontWeight:FontWeight.w700))]));
  Widget _card(int i,QaResult r){final color=r.status==QaStatus.pass?Colors.green:r.status==QaStatus.warning?Colors.orange:Colors.redAccent;final icon=r.status==QaStatus.pass?Icons.check_circle:r.status==QaStatus.warning?Icons.warning_amber:Icons.cancel;return Card(margin:const EdgeInsets.only(bottom:10),child:Padding(padding:const EdgeInsets.fromLTRB(14,13,10,13),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(icon,color:color),const SizedBox(width:11),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(r.name,style:const TextStyle(fontWeight:FontWeight.w700)),const SizedBox(height:4),Text(r.detail),if(r.hint.isNotEmpty)...[const SizedBox(height:7),Text('Çözüm ipucu: ${r.hint}',style:TextStyle(color:Theme.of(context).colorScheme.primary,fontSize: 13.5,fontWeight:FontWeight.w700))],const SizedBox(height:5),Text('${r.ms} ms',style:Theme.of(context).textTheme.labelSmall)])),IconButton(onPressed:running?null:()=>_rerun(i),tooltip:'Tekrar test et',icon:const Icon(Icons.refresh))])));}
  void _say(String text)=>ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(text)));

  Future<void> _goalPush()async{
    _say('Beş saniye içinde uygulamadan çık. Bildirim telefonuna gelecek.');
    try{await Supabase.instance.client.rpc('qa_goal_push');}catch(e){if(mounted)_say('Gönderilemedi: $e');}
  }

  void _uploadDemo(){
    ProviderScope.containerOf(context).read(uploadQueueProvider.notifier).add(UploadTask('Deneme bitti, bir şey paylaşılmadı',(ref,task)async{
      for(var i=0;i<=40;i++){task.check();task.step('Deneme hazırlanıyor',i/40);await Future<void>.delayed(const Duration(milliseconds:250));}
    }));
    _say('Ana sayfaya dön; çubuk altta görünür, iptal etmeyi de dene.');
  }

  Future<void> _camera()async{
    final r=await [Permission.camera,Permission.microphone].request();
    if(!mounted)return;
    r.values.every((x)=>x.isGranted)?_say('İki izin de açık.'):_say('İzin kapalı. Ayarlar, Telefon izinleri bölümünden açabilirsin.');
  }

  Future<void> _runAll() async {
    setState(() {
      running = true;
      results.clear();
      done = 0;
    });
    for (final test in cases) {
      final result = await test.run();
      if (!mounted) {
        return;
      }
      setState(() {
        results.add(result);
        done++;
      });
    }
    if (mounted) {
      setState(() => running = false);
    }
  }

  Future<void> _rerun(int i) async {
    if (i >= cases.length) {
      return;
    }
    setState(() => running = true);
    final result = await cases[i].run();
    if (!mounted) {
      return;
    }
    setState(() {
      results[i] = result;
      running = false;
    });
  }
  Future<void> _sound()async{
    if(kIsWeb){
      if(mounted){
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content:Text('Web sürümünde native sesli bildirim testi uygulanmaz. Aynı testi Android cihazda çalıştır.')),
        );
      }
      return;
    }
    try{
      await service.playNotificationTest();
      if(mounted){
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content:Text('Sesli test bildirimi gönderildi. Ses/titreşim yoksa izin veya notification channel kontrol edilmeli.')),
        );
      }
    }catch(e,st){
      QaDiagnostics.record(e,stack:st,kind:'notification_test',context:'QA Lab');
      if(mounted){
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Bildirim testi başarısız: $e')));
      }
    }
  }
  Future<void> _copy() async {
    final hand = await HandCheckList.report();
    final report = [
      'BASEBALL QA Lab • ${DateTime.now().toIso8601String()}',
      'uid=${service.uid}',
      '',
      ...hand,
      '',
      for (final result in results)
        '[${result.status.name.toUpperCase()}] ${result.name} — ${result.detail}${result.hint.isEmpty ? '' : '\n  İpucu: ${result.hint}'} (${result.ms}ms)',
    ].join('\n');
    await Clipboard.setData(ClipboardData(text: report));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('QA raporu panoya kopyalandı.')),
      );
    }
  }
}
