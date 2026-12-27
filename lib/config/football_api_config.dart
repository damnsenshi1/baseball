class FootballApiConfig {
  static const apiKey = String.fromEnvironment(
    'FOOTBALL_DATA_API_KEY',
    defaultValue: 'CcijrCfZBuqDzBWp3qSrBEZCqBUfQVz4CWGHWF91iaEw',
  );

  static const baseUrl = 'https://api.football-data.org/v4';

  static bool get configured => apiKey.trim().isNotEmpty;
}