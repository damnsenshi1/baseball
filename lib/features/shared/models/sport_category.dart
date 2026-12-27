enum SportCategory {
  all,
  futbol,
  basketbol,
  baseball,
  f1,
  tenis,
  voleybol,
  esports,
  fitness,
  dovusSporlari,
  ufc,
  kickboks,
  motorSporlari,
  ralli,
  motocross,
  olimpiyatlar,
  bilardo,
  golf,
  yuzme,
  atletizm,
  bisiklet,
  sporKulturu,
}

extension SportCategoryExtension on SportCategory {
  String get title {
    switch (this) {
      case SportCategory.all: return 'Tümü';
      case SportCategory.futbol: return '⚽ Futbol';
      case SportCategory.basketbol: return '🏀 Basketbol';
      case SportCategory.baseball: return '⚾ Baseball';
      case SportCategory.f1: return '🏎 F1';
      case SportCategory.tenis: return '🎾 Tenis';
      case SportCategory.voleybol: return '🏐 Voleybol';
      case SportCategory.esports: return '🎮 E-Spor';
      case SportCategory.fitness: return '🏋️ Fitness';
      case SportCategory.dovusSporlari: return '🥊 Dövüş Sporları';
      case SportCategory.ufc: return '🥋 UFC / MMA';
      case SportCategory.kickboks: return '🥊 Kick Boks';
      case SportCategory.motorSporlari: return '🏁 Motor Sporları';
      case SportCategory.ralli: return '🚗 Ralli / WRC';
      case SportCategory.motocross: return '🏍️ Motocross';
      case SportCategory.olimpiyatlar: return '🏅 Olimpiyatlar';
      case SportCategory.bilardo: return '🎱 Bilardo';
      case SportCategory.golf: return '⛳ Golf';
      case SportCategory.yuzme: return '🏊 Yüzme';
      case SportCategory.atletizm: return '🏃 Atletizm';
      case SportCategory.bisiklet: return '🚴 Bisiklet';
      case SportCategory.sporKulturu: return '🎌 Spor Anime & Manga';
    }
  }

  String get dbValue => name;
  bool matches(String label) => title == label || (this == SportCategory.all && label == 'Tümü');
}

class SportCategoryX {
  static SportCategory fromDb(String? value) {
    final normalized = (value ?? '').trim().toLowerCase();
    return SportCategory.values.firstWhere(
      (sport) => sport.name.toLowerCase() == normalized,
      orElse: () => SportCategory.all,
    );
  }
}
