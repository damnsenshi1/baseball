class LeagueCatalog {
  final String sport;
  final String league;
  final List<String> teams;
  const LeagueCatalog(this.sport, this.league, this.teams);
}

const sportsCatalog = <LeagueCatalog>[
  LeagueCatalog('⚽ Futbol','Türkiye • Süper Lig',['Fenerbahçe','Galatasaray','Beşiktaş','Trabzonspor','Başakşehir','Samsunspor','Göztepe','Konyaspor','Antalyaspor','Kasımpaşa']),
  LeagueCatalog('⚽ Futbol','İngiltere • Premier League',['Arsenal','Chelsea','Liverpool','Manchester City','Manchester United','Tottenham','Newcastle United','Aston Villa']),
  LeagueCatalog('⚽ Futbol','İspanya • La Liga',['Real Madrid','Barcelona','Atlético Madrid','Athletic Club','Real Sociedad','Sevilla','Villarreal','Real Betis']),
  LeagueCatalog('⚽ Futbol','İtalya • Serie A',['Inter','Milan','Juventus','Napoli','Roma','Lazio','Atalanta','Fiorentina']),
  LeagueCatalog('⚽ Futbol','Almanya • Bundesliga',['Bayern Münih','Borussia Dortmund','Bayer Leverkusen','RB Leipzig','Eintracht Frankfurt','Stuttgart']),
  LeagueCatalog('🏀 Basketbol','NBA • Doğu',['Boston Celtics','New York Knicks','Miami Heat','Milwaukee Bucks','Cleveland Cavaliers','Philadelphia 76ers']),
  LeagueCatalog('🏀 Basketbol','NBA • Batı',['Los Angeles Lakers','Golden State Warriors','Denver Nuggets','Dallas Mavericks','Phoenix Suns','Oklahoma City Thunder']),
  LeagueCatalog('🏀 Basketbol','EuroLeague',['Fenerbahçe Beko','Anadolu Efes','Real Madrid Basket','Barcelona Basket','Olympiacos','Panathinaikos','Monaco','Partizan']),
  LeagueCatalog('⚾ Baseball','MLB • American League',['New York Yankees','Boston Red Sox','Toronto Blue Jays','Houston Astros','Seattle Mariners','Texas Rangers']),
  LeagueCatalog('⚾ Baseball','MLB • National League',['Los Angeles Dodgers','New York Mets','Chicago Cubs','San Diego Padres','Atlanta Braves','Philadelphia Phillies']),
  LeagueCatalog('🏐 Voleybol','Türkiye',['Fenerbahçe Medicana','VakıfBank','Eczacıbaşı Dynavit','Galatasaray Daikin','Ziraat Bankkart','Halkbank']),
  LeagueCatalog('🏎️ Formula 1','Formula 1',['Ferrari','McLaren','Mercedes','Red Bull Racing','Aston Martin','Williams','Alpine']),
  LeagueCatalog('🏒 Buz Hokeyi','NHL',['New York Rangers','Boston Bruins','Toronto Maple Leafs','Edmonton Oilers','Colorado Avalanche','Vegas Golden Knights']),
];

// BASEBALL V2 geniş spor ekosistemi. Takımı olmayan branşlarda son alan,
// kullanıcının takip edebileceği alt konu/organizasyon olarak kullanılır.
const expandedSportsCatalog = <LeagueCatalog>[
  LeagueCatalog('🎾 Tenis','ATP / WTA',['ATP Tour','WTA Tour','Grand Slam','Davis Cup','Billie Jean King Cup']),
  LeagueCatalog('🎮 E-Spor','Rekabetçi Oyunlar',['CS2','Valorant','League of Legends','Dota 2','EA Sports FC','PUBG']),
  LeagueCatalog('🏋️ Fitness & Bodybuilding','Fitness Rehberi',['Hareket Kütüphanesi','Kas Grupları','Programlar','Beslenme & Makrolar','Protein Rehberi','Bodybuilding']),
  LeagueCatalog('🥊 Dövüş Sporları','MMA / UFC',['UFC','MMA','ONE Championship']),
  LeagueCatalog('🥊 Dövüş Sporları','Striking',['Kick Boks','Boks','Muay Thai']),
  LeagueCatalog('🏁 Motor Sporları','Ralli / WRC',['WRC','Dakar Rally','Rallycross']),
  LeagueCatalog('🏁 Motor Sporları','Motosiklet',['MotoGP','Motocross','Superbike']),
  LeagueCatalog('🏅 Olimpiyatlar','Olimpik Branşlar',['Atletizm','Yüzme','Jimnastik','Halter','Okçuluk','Güreş','Judo']),
  LeagueCatalog('🎱 Bilardo','Bilardo & Snooker',['8 Top','9 Top','3 Bant','Snooker']),
  LeagueCatalog('⛳ Golf','Golf',['PGA Tour','DP World Tour','Majors','LIV Golf']),
  LeagueCatalog('🚴 Bisiklet','Bisiklet',['Tour de France','Giro d’Italia','Vuelta','MTB']),
  LeagueCatalog('🎌 Spor Kültürü','Anime & Manga',['Blue Lock','Haikyuu!!','Kuroko’s Basketball','Slam Dunk','Hajime no Ippo','Ao Ashi','Captain Tsubasa','Initial D']),
];

List<LeagueCatalog> get fullSportsCatalog => [...sportsCatalog, ...expandedSportsCatalog];
