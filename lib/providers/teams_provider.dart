import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/team.dart';

final teamsProvider = Provider<List<BaseballTeam>>(
  (ref) => const [
    BaseballTeam('nyy', 'New York Yankees', 'NYY', 'MLB', 'New York', '🗽'),
    BaseballTeam(
      'lad',
      'Los Angeles Dodgers',
      'LAD',
      'MLB',
      'Los Angeles',
      '🌴',
    ),
    BaseballTeam('bos', 'Boston Red Sox', 'BOS', 'MLB', 'Boston', '🧦'),
    BaseballTeam('chc', 'Chicago Cubs', 'CHC', 'MLB', 'Chicago', '🐻'),
    BaseballTeam('sd', 'San Diego Padres', 'SD', 'MLB', 'San Diego', '⚾'),
    BaseballTeam('nym', 'New York Mets', 'NYM', 'MLB', 'New York', '🏙️'),
    BaseballTeam('tigers', 'Hanshin Tigers', 'HT', 'NPB', 'Nishinomiya', '🐯'),
    BaseballTeam('giants', 'Yomiuri Giants', 'YG', 'NPB', 'Tokyo', '🗼'),
    BaseballTeam('eagles', 'Hanwha Eagles', 'HE', 'KBO', 'Daejeon', '🦅'),
    BaseballTeam('twins', 'LG Twins', 'LGT', 'KBO', 'Seoul', '🇰🇷'),
  ],
);
