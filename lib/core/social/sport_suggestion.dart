import '../../features/shared/models/sport_category.dart';

/// Lightweight on-device suggestion only. It never forces a sport choice and
/// never changes the user's selection automatically.
SportCategory? suggestSportFromText(String raw) {
  final text=raw.toLowerCase();
  if(text.trim().length<4)return null;
  bool has(Iterable<String> words)=>words.any(text.contains);
  if(has(['fenerbahçe','galatasaray','beşiktaş','trabzon','şampiyonlar ligi','premier league','la liga','süper lig','transfer','forvet','kaleci','futbol','gol']))return SportCategory.futbol;
  if(has(['nba','euroleague','basketbol','smaç','potaya','lakers','celtics']))return SportCategory.basketbol;
  if(has(['mlb','baseball','home run','pitcher','yankees']))return SportCategory.baseball;
  if(has(['formula 1','formula1',' f1','grand prix','verstappen','ferrari','mclaren']))return SportCategory.f1;
  if(has(['tenis','wimbledon','grand slam','atp','wta','alcaraz','sinner']))return SportCategory.tenis;
  if(has(['voleybol','sultanlar ligi','vnl']))return SportCategory.voleybol;
  if(has(['ufc','mma','octagon']))return SportCategory.ufc;
  if(has(['boks','kickboks','kick box']))return SportCategory.dovusSporlari;
  if(has(['fitness','antrenman','gym','spor salonu','bench','squat']))return SportCategory.fitness;
  if(has(['ralli','wrc']))return SportCategory.ralli;
  if(has(['motocross','mxgp']))return SportCategory.motocross;
  if(has(['bisiklet','tour de france','giro']))return SportCategory.bisiklet;
  if(has(['yüzme','havuz']))return SportCategory.yuzme;
  if(has(['atletizm','maraton','100 metre']))return SportCategory.atletizm;
  if(has(['golf','pga']))return SportCategory.golf;
  if(has(['bilardo','snooker']))return SportCategory.bilardo;
  if(has(['espor','e-spor','valorant','cs2','league of legends','lol']))return SportCategory.esports;
  return null;
}
