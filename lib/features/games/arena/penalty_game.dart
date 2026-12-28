import 'kick_game.dart';
import 'scene/scene3d.dart';

/// Penaltı serisi: üç kaçırışta biter, kaleci her golden sonra biraz daha iyileşir.
class PenaltyGame extends KickGame {
  PenaltyGame([super.seed, super.level = 2]) {
    next();
  }
  int misses = 0, goals = 0;

  static const _skills = [
    KeeperSkill(read: .5, react: .27, speed: 5.4, reach: 2.4, error: .5),
    KeeperSkill(read: .6, react: .23, speed: 5.9, reach: 2.55, error: .46),
    KeeperSkill(read: .74, react: .19, speed: 6.5, reach: 2.6, error: .38),
  ];

  @override
  KeeperSkill get skill => _skills[level - 1].harder((goals / 12).clamp(0, 1).toDouble());

  @override
  String get info => '${3 - misses} hak';

  @override
  bool get finished => misses >= 3;

  @override
  void judged(bool good) => good ? goals++ : misses++;

  @override
  void next() {
    // Üç vuruşta bir köşede halka çıkar; içinden geçen gol iki kat sayılır.
    target = shots % 3 == 2 ? V3((rnd.nextBool() ? 1 : -1) * (2.1 + rnd.nextDouble() * .95), .55 + rnd.nextDouble() * 1.35, 0) : null;
  }
}
