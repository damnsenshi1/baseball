import 'dart:convert';
import 'package:http/http.dart' as http;

class F1Api {
 static Future<dynamic> calendar() async {
  final r=await http.get(Uri.parse('https://api.jolpi.ca/ergast/f1/current.json'));
  return jsonDecode(r.body);
 }
}

class SportsDbApi {
 static const base='https://www.thesportsdb.com/api/v1/json/123';
 static Future<dynamic> team(String name) async {
  final r=await http.get(Uri.parse('$base/searchteams.php?t=$name'));
  return jsonDecode(r.body);
 }
}

class WeatherApi {
 static Future<dynamic> forecast(double lat,double lon) async {
  final r=await http.get(Uri.parse('https://api.open-meteo.com/v1/forecast?latitude=$lat&longitude=$lon&hourly=temperature_2m'));
  return jsonDecode(r.body);
 }
}

class NewsDataApi {
 final String key; NewsDataApi(this.key);
 Future<dynamic> latest() async {
  final r=await http.get(Uri.parse('https://newsdata.io/api/1/latest?apikey=$key&category=sports&language=tr'));
  return jsonDecode(r.body);
 }
}
