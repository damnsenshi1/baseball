import 'package:flutter_test/flutter_test.dart';

import 'package:sport_hub/features/gamification/models.dart';
import 'package:sport_hub/features/stories/stories_providers.dart';
import 'package:sport_hub/providers/app_settings_provider.dart';

void main() {
  group('ThemePacks', () {
    test('contains all six theme packs', () {
      expect(ThemePacks.all.length, 6);
      expect(ThemePacks.all, contains(ThemePacks.baseball));
      expect(ThemePacks.all, contains(ThemePacks.amoled));
    });

    test('every pack has a label and seed color', () {
      for (final pack in ThemePacks.all) {
        expect(ThemePacks.label(pack), isNotEmpty);
        expect(ThemePacks.seed(pack), isNotNull);
      }
    });
  });

  group('Achievements', () {
    test('catalog has unique ids and positive thresholds', () {
      final ids = achievementsCatalog.map((a) => a.id).toSet();
      expect(ids.length, achievementsCatalog.length);
      for (final a in achievementsCatalog) {
        expect(a.threshold, greaterThan(0));
      }
    });
  });

  group('Story', () {
    test('expires after 24 hours', () {
      final fresh = Story(
        id: '1',
        userId: 'u',
        authorName: 'a',
        createdAt: DateTime.now(),
      );
      final old = Story(
        id: '2',
        userId: 'u',
        authorName: 'a',
        createdAt: DateTime.now().subtract(const Duration(hours: 25)),
      );
      expect(fresh.expired, isFalse);
      expect(old.expired, isTrue);
    });
  });
}
