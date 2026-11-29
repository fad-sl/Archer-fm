import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:archer_fm/arena/arena_economy.dart';
import 'package:archer_fm/arena/arena_map.dart';
import 'package:archer_fm/arena/arena_match.dart';
import 'package:archer_fm/game/inventory/inventory.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('weapons differ in damage, range, speed and target count', () async {
    final map = await ArenaMap.load();
    final long = ArenaMatch(map: map, localWeaponId: 'ranger_longbow');
    final twin = ArenaMatch(
        map: await ArenaMap.load(), localWeaponId: 'ranger_twinshot');
    final a = long.localHero, b = twin.localHero;
    expect(a.weaponMultiplier, greaterThan(b.weaponMultiplier));
    expect(a.weaponCooldown, greaterThan(b.weaponCooldown));
    expect(b.weaponTargets, 2);
    expect(long.rangeFor(a), 6.0, reason: 'bows are ranged');
    final flame = ArenaMatch(
        map: await ArenaMap.load(), localHeroId: 'flame');
    expect(flame.rangeFor(flame.localHero), lessThan(3));
  });

  test("another hero's weapon falls back to the starting weapon", () async {
    final m = ArenaMatch(
        map: await ArenaMap.load(),
        localHeroId: 'storm',
        localWeaponId: 'ranger_longbow');
    expect(m.localHero.weaponId, 'storm_spear');
  });

  test('multi-target weapon hits two nearby enemies', () async {
    final m = ArenaMatch(
        map: await ArenaMap.load(), localWeaponId: 'ranger_twinshot');
    for (final army in m.playerArmies.values) {
      for (final u in army.units) {
        u.applyDamage(u.health);
      }
    }
    m.update(const Duration(milliseconds: 50));
    final me = m.localHero, a = m.heroes[1], b = m.heroes[2];
    me
      ..x = 0
      ..y = -18;
    a
      ..x = 2
      ..y = -18;
    b
      ..x = -2.5
      ..y = -18;
    final ha = a.health, hb = b.health;
    expect(m.attackWithHero(me, step: 0), isTrue);
    expect(a.health, lessThan(ha));
    expect(b.health, lessThan(hb));
  });

  test('random resources and chests appear and can be picked up', () async {
    final m = ArenaMatch(map: await ArenaMap.load(), random: math.Random(3));
    for (var i = 0; i < 950; i++) {
      m.update(const Duration(milliseconds: 100));
    }
    expect(m.piles.where((p) => p.mineId == 'wild'), isNotEmpty);
    expect(m.mapChests, isNotEmpty);
    final chest = m.mapChests.first;
    m.localHero
      ..x = chest.x
      ..y = chest.y
      ..protectionRemaining = 99;
    m.update(const Duration(milliseconds: 100));
    expect(m.chestsCollected[m.localHero.ownerId], 1);
  });

  test('chests found on the map are opened after the match', () {
    final inv = Inventory(random: math.Random(5));
    final r = inv.grantMatchReward(score: 0, won: false, chestsFound: 2);
    expect(r.chest, isNotNull);
    final total = r.chest!.items.length +
        r.chest!.convertedDuplicates.values.fold<int>(0, (a, b) => a + b);
    expect(total, greaterThan(0));
    expect(ArenaBalance.maxMapChests, greaterThan(0));
  });
}
