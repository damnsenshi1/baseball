import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../services/free_sports_api.dart';

export 'news_screens.dart';

class RssNewsItem {
  const RssNewsItem({required this.title,required this.link,required this.source,required this.category,this.description='',this.imageUrl='',this.published});
  final String title,link,source,category,description,imageUrl; final DateTime? published;
}
class _Feed{const _Feed(this.source,this.category,this.url);final String source,category,url;}

class RssNewsRepository {
  // Bir kaynak bozulursa diğerleri akışı beslemeye devam eder. Kategori "Otomatik" ise
  // başlık + açıklamadan spor dalı tespit edilir.
  static const feeds=< _Feed>[
    // Önce resmi/aktif Türkçe RSS akışları. Böylece ana Gündem İngilizce ESPN
    // haberleriyle dolmaz; ESPN yalnızca eksik spor dallarına fallback olur.
    _Feed('TRT Spor','Otomatik','https://www.trtspor.com.tr/?feed=rss2'),
    _Feed('A Spor','Otomatik','https://www.aspor.com.tr/rss/news.xml'),
    _Feed('A Spor','Futbol','https://www.aspor.com.tr/rss/spor-toto-super-lig.xml'),
    _Feed('A Spor','Futbol','https://www.aspor.com.tr/rss/milli-takim.xml'),
    _Feed('A Spor','Basketbol','https://www.aspor.com.tr/rss/basketbol.xml'),
    _Feed('A Spor','Otomatik','https://www.aspor.com.tr/rss/diger-sporlar.xml'),
    // Bu kaynaklar erişilebildiği cihazlarda ek çeşitlilik sağlar. Birinin bozulması
    // tüm akışı düşürmez; her feed bağımsız yüklenir.
    _Feed('NTV Spor','Otomatik','https://www.ntvspor.net/rss/anasayfa'),
    _Feed('NTV Spor','Futbol','https://www.ntvspor.net/rss/futbol'),
    _Feed('NTV Spor','Basketbol','https://www.ntvspor.net/rss/basketbol'),
    _Feed('Fanatik','Otomatik','https://www.fanatik.com.tr/rss/anasayfa'),
    _Feed('Fotomaç','Otomatik','https://www.fotomac.com.tr/rss/anasayfa.xml'),
    _Feed('Motorsport Türkiye','Formula 1','https://tr.motorsport.com/rss/f1/news/'),
    _Feed('Motorsport Türkiye','Motor sporları','https://tr.motorsport.com/rss/news/'),
  ];

  Future<String> _text(String url) async {
    Object? last;

    // Web'de haber sitelerinin çoğu CORS izni vermiyor. Supabase Edge Function
    // yalnızca whitelist'teki spor kaynaklarını server-side çekerek Türkçe RSS'in
    // Chrome'da da Android'deki kadar güvenilir görünmesini sağlar.
    if(kIsWeb){
      try{
        final response=await Supabase.instance.client.functions.invoke('news-proxy',body:{'url':url});
        final data=response.data;
        if(data is Map && (data['text']??'').toString().isNotEmpty)return (data['text']??'').toString();
      }catch(e){last=e;}
    }

    final direct=Uri.parse(url);
    final candidates=kIsWeb?<Uri>[
      Uri.parse('https://api.allorigins.win/raw?url=${Uri.encodeComponent(url)}'),
      Uri.parse('https://corsproxy.io/?url=${Uri.encodeComponent(url)}'),
      direct,
    ]:<Uri>[direct];
    for(final u in candidates){
      try{
        final r=await http.get(u,headers:{'Accept':'application/rss+xml, application/xml, text/xml, text/html','User-Agent':'Mozilla/5.0 BASEBALL/1.2'}).timeout(const Duration(seconds:9));
        if(r.statusCode>=200&&r.statusCode<300&&r.bodyBytes.isNotEmpty)return utf8.decode(r.bodyBytes,allowMalformed:true);
        last='HTTP ${r.statusCode}';
      }catch(e){last=e;}
    }

    // Android'de de doğrudan site geçici engel verirse kendi proxy'mize düş.
    if(!kIsWeb){
      try{
        final response=await Supabase.instance.client.functions.invoke('news-proxy',body:{'url':url});
        final data=response.data;
        if(data is Map && (data['text']??'').toString().isNotEmpty)return (data['text']??'').toString();
      }catch(e){last=e;}
    }
    throw Exception(last??'İçerik alınamadı');
  }

  static const _cacheKey = 'v30_haber_onbellek';

  Future<List<RssNewsItem>> fetch() async {
    try {
      final turkishGroups=<List<RssNewsItem>>[...await Future.wait(feeds.map(_load)),await _tesfed()];
      final international=await _espnSports();
      final seen=<String>{},all=<RssNewsItem>[];
      final now=DateTime.now();

      void addGroups(Iterable<List<RssNewsItem>> groups) {
        for(final g in groups){for(final n in g){
          final published=n.published?.toLocal();
          if(published!=null && now.difference(published).inDays>7)continue;
          final key=_dedupeKey(n.title);
          if(key.isNotEmpty && seen.add(key))all.add(n);
        }}
      }

      // Türkçe kaynaklar her zaman önce. ESPN; Baseball/NFL/NHL gibi Türkçe
      // kapsamı zayıf dalları besler ve ana akışın en altına düşer.
      addGroups(turkishGroups);
      addGroups([international]);
      bool intl(RssNewsItem n)=>n.source=='ESPN';
      all.sort((a,b){
        if(intl(a)!=intl(b))return intl(a)?1:-1;
        return (b.published??DateTime(2000)).compareTo(a.published??DateTime(2000));
      });
      if (all.isNotEmpty) {
        await _saveCache(all);
        return all;
      }
    } catch (_) {}
    return _readCache();
  }

  String _dedupeKey(String title){
    var x=title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9çğıöşü ]'),' ').replaceAll(RegExp(r'\s+'),' ').trim();
    const noise=['son dakika','flaş','özel','açıklandı','işte detaylar'];
    for(final n in noise){x=x.replaceAll(n,'').trim();}
    final words=x.split(' ').where((w)=>w.length>2).take(12).toList();
    return words.join(' ');
  }

  Future<void> _saveCache(List<RssNewsItem> items) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = items.take(180).map((n) => {
        'title': n.title,
        'link': n.link,
        'source': n.source,
        'category': n.category,
        'description': n.description,
        'image_url': n.imageUrl,
        'published': n.published?.toIso8601String(),
      }).toList();
      await prefs.setString(_cacheKey, jsonEncode(payload));
    } catch (_) {}
  }

  Future<List<RssNewsItem>> _readCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = prefs.getString(_cacheKey);
      if (value == null || value.isEmpty) return const [];
      final rows = (jsonDecode(value) as List).cast<Map<String, dynamic>>();
      final now=DateTime.now();
      return rows.map((n) => RssNewsItem(
        title: (n['title'] ?? '').toString(),
        link: (n['link'] ?? '').toString(),
        source: (n['source'] ?? '').toString(),
        category: (n['category'] ?? 'Diğer').toString(),
        description: (n['description'] ?? '').toString(),
        imageUrl: (n['image_url'] ?? '').toString(),
        published: DateTime.tryParse((n['published'] ?? '').toString()),
      )).where((n) => n.title.isNotEmpty && n.link.isNotEmpty && !n.source.toLowerCase().contains('sözcü') && (n.published==null || now.difference(n.published!.toLocal()).inDays<=7)).toList();
    } catch (_) {
      return const [];
    }
  }
  Future<List<RssNewsItem>> _espnSports() async {
    final configs=<({String sport,String league,String category})>[
      (sport:'soccer',league:'tur.1',category:'Futbol'),
      (sport:'soccer',league:'uefa.champions',category:'Futbol'),
      (sport:'basketball',league:'nba',category:'Basketbol'),
      (sport:'baseball',league:'mlb',category:'Beyzbol'),
      (sport:'football',league:'nfl',category:'Amerikan futbolu'),
      (sport:'hockey',league:'nhl',category:'Buz hokeyi'),
    ];
    final out=<RssNewsItem>[];
    for(final c in configs){
      try{
        final rows=await FreeSportsApi.news(sport:c.sport,league:c.league);
        for(final a in rows.take(20)){
          if(a.headline.trim().isEmpty||a.link.trim().isEmpty)continue;
          out.add(RssNewsItem(title:a.headline.trim(),link:a.link.trim(),source:'ESPN',category:c.category,description:a.description.trim(),imageUrl:a.imageUrl,published:a.published));
        }
      }catch(_){}
    }
    return out;
  }

  Future<List<RssNewsItem>> _tesfed() async {
    try {
      final html=await _text('https://tesfed.org.tr/haberler/');
      final out=<RssNewsItem>[],seen=<String>{};
      final re=RegExp(r'''<a\b[^>]*href=["'](https?://tesfed\.org\.tr/[^"'#?]+/?)["'][^>]*>([\s\S]*?)</a>''',caseSensitive:false);
      for(final m in re.allMatches(html)){
        final link=(m.group(1)??'').trim(); final title=_clean(m.group(2)??'');
        if(title.length<16||title.length>180||title.toLowerCase().contains('detay')||title.toLowerCase().contains('devamını'))continue;
        if(link.endsWith('/haberler/')||link.endsWith('/duyurular/')||link.endsWith('/hakkimizda/')||!seen.add(title.toLowerCase()))continue;
        final low=title.toLowerCase();
        if(!['espor','cs2','valorant','league of legends','pubg','dota','rocket league','mobile legends','nba 2k','trackmania','rainbow six','honor of kings','apex'].any(low.contains))continue;
        final before=html.substring((m.start-180).clamp(0,html.length).toInt(),m.start);
        final dm=RegExp(r'(\d{2})[./](\d{2})[./](\d{4})').allMatches(before).toList(); DateTime? dt;
        if(dm.isNotEmpty){final d=dm.last;dt=DateTime.tryParse('${d.group(3)}-${d.group(2)}-${d.group(1)}');}
        out.add(RssNewsItem(title:title,link:link,source:'TESFED',category:'E-spor',published:dt,description:'Türkiye Espor Federasyonu resmi haber akışı.'));
        if(out.length>=50)break;
      }
      return out;
    } catch (_) { return const []; }
  }

  Future<List<RssNewsItem>> _load(_Feed f) async {try{final body=await _text(f.url);return RegExp(r'<item\b[\s\S]*?</item>',caseSensitive:false).allMatches(body).map((m)=>_parse(m.group(0)!,f)).whereType<RssNewsItem>().take(60).toList();}catch(_){return [];}}
  RssNewsItem? _parse(String x,_Feed f){
    final title=_clean(_tag(x,'title')),link=_clean(_tag(x,'link'));if(title.isEmpty||link.isEmpty)return null;
    final rawContent=_tag(x,'content:encoded'),rawDesc=_tag(x,'description');final desc=_clean(rawContent.isNotEmpty?rawContent:rawDesc);final pub=_tag(x,'pubDate');
    final category=f.category=='Otomatik'?_category('$title $desc'):f.category;
    return RssNewsItem(title:title,link:link,source:f.source,category:category,description:desc,imageUrl:_image(x,'$rawContent $rawDesc'),published:_parseRssDate(pub));
  }
  DateTime? _parseRssDate(String raw){
    final direct=DateTime.tryParse(raw.trim());if(direct!=null)return direct;
    // RFC 822/1123: Thu, 13 Aug 2026 10:45:00 +0300 / GMT
    final m=RegExp(r'^(?:[A-Za-z]{3},\s*)?(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s+([+-]\d{4}|GMT|UTC)',caseSensitive:false).firstMatch(raw.trim());
    if(m==null)return null;
    const months={'jan':1,'feb':2,'mar':3,'apr':4,'may':5,'jun':6,'jul':7,'aug':8,'sep':9,'oct':10,'nov':11,'dec':12};
    final month=months[m.group(2)!.toLowerCase()];if(month==null)return null;
    var dt=DateTime.utc(int.parse(m.group(3)!),month,int.parse(m.group(1)!),int.parse(m.group(4)!),int.parse(m.group(5)!),int.tryParse(m.group(6)??'0')??0);
    final zone=m.group(7)!.toUpperCase();
    if(zone!='GMT'&&zone!='UTC'){
      final sign=zone.startsWith('-')?-1:1;final hh=int.tryParse(zone.substring(1,3))??0;final mm=int.tryParse(zone.substring(3,5))??0;
      dt=dt.subtract(Duration(minutes:sign*(hh*60+mm)));
    }
    return dt;
  }

  String _category(String value){
    final s=value.toLowerCase(); bool has(List<String> x)=>x.any(s.contains);
    if(RegExp(r'(^|[^a-zçğıöşü])e-?spor([^a-zçğıöşü]|$)',caseSensitive:false).hasMatch(s)||has(['esports','counter-strike','cs2','valorant','league of legends','dota 2','pubg','rocket league','mobile legends']))return 'E-spor';
    if(has(['ufc','mma','octagon','ultimate fighting','one championship']))return 'Dövüş sporları';
    if(has(['kick boks','kickboks','kickboxing','muay thai']))return 'Dövüş sporları';
    if(has(['bodybuilding','vücut geliştirme','fitness','protein','antrenman','kas grubu','powerlifting']))return 'Diğer';
    if(has(['wrc','dakar','ralli','rally','rallycross']))return 'Motor sporları';
    if(has(['motocross','mxgp','supercross']))return 'Motor sporları';
    if(has(['olimpiyat','olympic','atletizm','jimnastik','halter','okçuluk']))return 'Olimpiyatlar';
    if(has(['bilardo','snooker','3 bant','9 top']))return 'Bilardo';
    if(has(['golf','pga tour','dp world tour','ryder cup']))return 'Golf';
    if(has(['formula 1','formula1','f1 ','grand prix','verstappen','norris','leclerc','hamilton','ferrari','mclaren','mercedes','red bull racing','aston martin']))return 'Formula 1';
    if(has(['basketbol','nba','euroleague','eurocup','fiba','anadolu efes','basketbol süper']))return 'Basketbol';
    if(has(['voleybol','filenin','sultanlar ligi','efeler ligi','vnl','cev']))return 'Voleybol';
    if(has(['tenis','wimbledon','roland garros','us open','australian open','atp','wta','sinner','alcaraz','djokovic']))return 'Tenis';
    if(has(['mlb','baseball','beyzbol','yankees','dodgers','mets','red sox']))return 'Beyzbol';
    if(has(['motogp','superbike','wrc','ralli','nascar','indycar','formula e']))return 'Motor sporları';
    if(has(['futbol','süper lig','şampiyonlar ligi','uefa','galatasaray','fenerbahçe','beşiktaş','trabzonspor','transfer','premier lig','la liga','serie a','bundesliga','tff']))return 'Futbol';
    return 'Diğer';
  }
  String _tag(String x,String tag){final m=RegExp('<$tag(?:\\s[^>]*)?>([\\s\\S]*?)</$tag>',caseSensitive:false).firstMatch(x);return (m?.group(1)??'').replaceAll('<![CDATA[','').replaceAll(']]>','').trim();}
  String _image(String x,String html){for(final re in [RegExp(r'''<media:content[^>]+url=["']([^"']+)''',caseSensitive:false),RegExp(r'''<media:thumbnail[^>]+url=["']([^"']+)''',caseSensitive:false),RegExp(r'''<enclosure[^>]+url=["']([^"']+)''',caseSensitive:false),RegExp(r'''<img[^>]+src=["']([^"']+)''',caseSensitive:false)]){final v=re.firstMatch('$x $html')?.group(1)??'';if(v.startsWith('http'))return _entity(v);}return '';}
  String _clean(String s)=>_entity(s.replaceAll(RegExp(r'<script[\s\S]*?</script>',caseSensitive:false),' ').replaceAll(RegExp(r'<style[\s\S]*?</style>',caseSensitive:false),' ').replaceAll(RegExp(r'<[^>]+>'),' ').replaceAll(RegExp(r'\s+'),' ').trim());
  String _entity(String s)=>s.replaceAll('&amp;','&').replaceAll('&quot;','"').replaceAll('&#39;',"'").replaceAll('&apos;',"'").replaceAll('&nbsp;',' ').replaceAll('&lt;','<').replaceAll('&gt;','>');

  Future<String> articleBody(RssNewsItem item) async {
    // Tam makale kopyalanmaz. RSS özeti kısa kaldığında kaynak sayfanın
    // og/meta/JSON-LD description alanından daha zengin bir kaynak özeti alınır.
    final rss=item.description.replaceAll(RegExp(r'\s*Devamı için tıklayınız.*$',caseSensitive:false),'').trim();
    String meta='';
    if(item.link.startsWith('https://') && item.source!='ESPN') {
      try {
        final response=await Supabase.instance.client.functions.invoke('news-proxy',body:{'url':item.link,'mode':'article_meta'});
        final data=response.data;
        if(data is Map) meta=(data['description']??'').toString().replaceAll(RegExp(r'\s+'),' ').trim();
      } catch (_) {}
    }
    if(meta.length>rss.length+40)return meta;
    if(rss.isNotEmpty)return rss;
    if(meta.isNotEmpty)return meta;
    return 'Kaynak bu haber için ayrıntılı bir özet sağlamadı. Haberin tamamını kaynakta okuyabilirsin.';
  }
}
final rssNewsRepositoryProvider=Provider((ref)=>RssNewsRepository());
final rssNewsProvider=FutureProvider<List<RssNewsItem>>((ref)=>ref.read(rssNewsRepositoryProvider).fetch());
final articleBodyProvider=FutureProvider.family<String,RssNewsItem>((ref,item)=>ref.read(rssNewsRepositoryProvider).articleBody(item));

