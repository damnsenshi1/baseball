import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/football_api_config.dart';

class FootballMatch {
  final int id;
  final String competition, home, away, homeCrest, awayCrest, status;
  final int? homeScore, awayScore;
  final DateTime utcDate;
  const FootballMatch({required this.id,required this.competition,required this.home,required this.away,required this.homeCrest,required this.awayCrest,required this.status,required this.utcDate,this.homeScore,this.awayScore});
}

class FootballDataApi {
  static Future<dynamic> _get(String path,[Map<String,String>? query]) async {
    if(!FootballApiConfig.configured){throw StateError('FOOTBALL_DATA_API_KEY tanımlı değil.');}
    final uri=Uri.parse('${FootballApiConfig.baseUrl}$path').replace(queryParameters: query);
    final res=await http.get(uri,headers:{'X-Auth-Token':FootballApiConfig.apiKey,'Accept':'application/json'}).timeout(const Duration(seconds:12));
    if(res.statusCode<200||res.statusCode>=300){throw Exception('Football-Data ${res.statusCode}: ${res.body}');}
    return jsonDecode(res.body);
  }

  static Future<List<FootballMatch>> matches({DateTime? date}) async {
    final d=date??DateTime.now();
    final day='${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
    final j=await _get('/matches',{'dateFrom':day,'dateTo':day});
    final out=<FootballMatch>[];
    for(final m in (j['matches']??const [])){
      out.add(FootballMatch(
        id:(m['id'] as num).toInt(), competition:(m['competition']?['name']??'Futbol').toString(),
        home:(m['homeTeam']?['name']??'Ev Sahibi').toString(), away:(m['awayTeam']?['name']??'Deplasman').toString(),
        homeCrest:(m['homeTeam']?['crest']??'').toString(), awayCrest:(m['awayTeam']?['crest']??'').toString(),
        status:(m['status']??'SCHEDULED').toString(), utcDate:DateTime.tryParse((m['utcDate']??'').toString())?.toLocal()??d,
        homeScore:(m['score']?['fullTime']?['home'] as num?)?.toInt(), awayScore:(m['score']?['fullTime']?['away'] as num?)?.toInt(),
      ));
    }
    return out;
  }
}
