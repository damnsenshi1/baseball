import 'package:flutter/foundation.dart';

class NewsShareDraft {
  const NewsShareDraft({required this.title,required this.source,required this.url,this.description='',this.imageUrl='',this.category='Gündem'});
  final String title,source,url,description,imageUrl,category;
  String encode({String comment=''}) {
    String clean(String v)=>v.replaceAll('\n',' ').replaceAll('|||',' ').trim();
    return '[BASEBALL_NEWS]|||${clean(title)}|||${clean(source)}|||${clean(url)}|||${clean(description)}|||${clean(imageUrl)}|||${clean(category)}|||${clean(comment)}';
  }
  static NewsShareDraft? decode(String value){
    if(!value.startsWith('[BASEBALL_NEWS]|||'))return null;
    final p=value.split('|||'); if(p.length<7)return null;
    return NewsShareDraft(title:p[1],source:p[2],url:p[3],description:p[4],imageUrl:p[5],category:p[6]);
  }
  static String comment(String value){final p=value.split('|||');return p.length>7?p.sublist(7).join('|||'):'';}
}
final ValueNotifier<NewsShareDraft?> newsShareDraft = ValueNotifier<NewsShareDraft?>(null);
