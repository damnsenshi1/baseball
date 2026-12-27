import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

class EspnNewsItem {
  const EspnNewsItem({required this.title,required this.description,required this.link,required this.imageUrl,required this.published,required this.category});
  final String title,description,link,imageUrl,category; final DateTime? published;
  EspnNewsItem copyWith({String? title,String? description})=>EspnNewsItem(title:title??this.title,description:description??this.description,link:link,imageUrl:imageUrl,published:published,category:category);
}
const espnNewsCategories=['Tümü','Futbol','Basketbol','Baseball','F1','Tenis'];
final espnNewsCategoryProvider=StateProvider<String>((ref)=>'Tümü');

class TurkishNewsTranslator {
  static final Map<String,String> _cache={};
  Future<String> translate(String text) async {
    final clean=text.trim(); if(clean.isEmpty)return clean; if(_cache[clean]!=null)return _cache[clean]!;
    try {
      final uri=Uri.https('api.mymemory.translated.net','/get',{'q':clean,'langpair':'en|tr'});
      final r=await http.get(uri,headers:const {'Accept':'application/json'}).timeout(const Duration(seconds:8));
      if(r.statusCode==200){final j=jsonDecode(r.body) as Map<String,dynamic>;final data=j['responseData'] as Map<String,dynamic>?;final translated=(data?['translatedText']??'').toString().trim();if(translated.isNotEmpty){_cache[clean]=translated;return translated;}}
    } catch (_) {}
    return clean;
  }
}

class EspnNewsService {
  static const _paths=<String,String>{'Futbol':'soccer/eng.1','Basketbol':'basketball/nba','Baseball':'baseball/mlb','F1':'racing/f1','Tenis':'tennis/atp'};
  final _translator=TurkishNewsTranslator();
  Future<List<EspnNewsItem>> fetch(String category) async {
    final categories=category=='Tümü'?_paths.keys.toList():[category]; final out=<EspnNewsItem>[];
    for(final c in categories){final path=_paths[c];if(path==null)continue;try{
      final uri=Uri.parse('https://site.api.espn.com/apis/site/v2/sports/$path/news?limit=${category=='Tümü'?8:30}');
      final response=await http.get(uri,headers:const {'Accept':'application/json'}).timeout(const Duration(seconds:12)); if(response.statusCode!=200)continue;
      final root=jsonDecode(response.body) as Map<String,dynamic>;final articles=(root['articles'] as List?)??const [];
      for(final raw in articles){final a=Map<String,dynamic>.from(raw as Map);final images=(a['images'] as List?)??const [];final links=a['links'] is Map?Map<String,dynamic>.from(a['links'] as Map):const <String,dynamic>{};final web=links['web'] is Map?Map<String,dynamic>.from(links['web'] as Map):const <String,dynamic>{};
        final originalTitle=(a['headline']??'ESPN').toString(); final originalDescription=(a['description']??'').toString();
        final trTitle=await _translator.translate(originalTitle); final trDescription=await _translator.translate(originalDescription);
        out.add(EspnNewsItem(title:trTitle,description:trDescription,link:(web['href']??'').toString(),imageUrl:images.isNotEmpty?((images.first as Map)['url']??'').toString():'',published:DateTime.tryParse((a['published']??a['lastModified']??'').toString()),category:c));
      }
    }catch(_){}}
    out.sort((a,b)=>(b.published??DateTime(2000)).compareTo(a.published??DateTime(2000))); if(out.isEmpty)throw Exception('ESPN haberleri alınamadı');return out;
  }
}
final espnNewsProvider=FutureProvider<List<EspnNewsItem>>((ref){final c=ref.watch(espnNewsCategoryProvider);return EspnNewsService().fetch(c);});
