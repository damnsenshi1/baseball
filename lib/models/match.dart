class Match {
  final String id;
  final String homeTeam, awayTeam, homeTeamLogo, awayTeamLogo, status, league;
  final int homeScore, awayScore, inning, outs;
  final bool topInning;
  final DateTime dateTime;
  final List<bool> bases;
  final String pitcher, batter, detail;
  Match({
    required this.id,
    required this.homeTeam,
    required this.awayTeam,
    required this.homeTeamLogo,
    required this.awayTeamLogo,
    required this.homeScore,
    required this.awayScore,
    required this.status,
    required this.dateTime,
    required this.league,
    this.inning = 0,
    this.outs = 0,
    this.topInning = true,
    this.bases = const [false, false, false],
    this.pitcher = '',
    this.batter = '',
    this.detail = '',
  });
  String get inningLabel =>
      inning == 0 ? '' : '${topInning ? 'TOP' : 'BOT'} $inning';
}
