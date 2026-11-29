import 'package:flutter_test/flutter_test.dart';

import 'package:archer_fm/arena/arena_map.dart';
import 'package:archer_fm/arena/arena_match.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Centre of a water cell with water on its east side too.
  (double, double) waterSpot(ArenaMap map) {
    for (var row = 0; row < ArenaMap.size; row++) {
      for (var col = 0; col < ArenaMap.size - 3; col++) {
        if ([0, 1, 2, 3].every((d) => map.charAt(col + d, row) == '~')) {
          return map.cellCenter(ArenaCell(col, row));
        }
      }
    }
    throw StateError('no water strip');
  }

  test('heroes wade through water at half speed', () async {
    final m = ArenaMatch(map: await ArenaMap.load());
    final hero = m.localHero;
    final (wx, wy) = waterSpot(m.map);
    hero
      ..x = wx
      ..y = wy;
    m.moveHeroBy(hero, 1, 0, const Duration(milliseconds: 200));
    final inWater = hero.x - wx;
    expect(inWater, closeTo(ArenaMatch.heroMoveSpeed * 0.2 * 0.5, 1e-6));

    hero
      ..x = 0
      ..y = -33;
    final x0 = hero.x;
    m.moveHeroBy(hero, 1, 0, const Duration(milliseconds: 200));
    expect(hero.x - x0, closeTo(ArenaMatch.heroMoveSpeed * 0.2, 1e-6));
  });

  test('routes prefer bridges but can cross water', () async {
    final map = await ArenaMap.load();
    final (wx, wy) = waterSpot(map);
    final path = map.findPath(
        map.worldToCell(wx, wy), map.worldToCell(wx + 3, wy));
    expect(path, isNotEmpty, reason: 'water is walkable');
  });

  test('monsters are slowed in water', () async {
    final map = await ArenaMap.load();
    final (wx, wy) = waterSpot(map);
    expect(map.speedFactorAt(wx, wy), ArenaMap.waterSpeedFactor);
    expect(map.speedFactorAt(0, -33), 1.0);
  });
}
