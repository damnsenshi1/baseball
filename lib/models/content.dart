class LeagueInfo {
  final String id, name, shortName, country, flag, description;
  final int teams;
  const LeagueInfo(
    this.id,
    this.name,
    this.shortName,
    this.country,
    this.flag,
    this.teams,
    this.description,
  );
}

class NewsArticle {
  final String id, category, title, summary, region, imageUrl, url;
  final DateTime publishedAt;
  const NewsArticle({
    required this.id,
    required this.category,
    required this.title,
    required this.summary,
    required this.region,
    required this.publishedAt,
    this.imageUrl = '',
    this.url = '',
  });
}

class StandingRow {
  final String team, pct, division;
  final int wins, losses;
  const StandingRow({
    required this.team,
    required this.wins,
    required this.losses,
    required this.pct,
    required this.division,
  });
}
