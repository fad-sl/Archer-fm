import 'package:flutter_test/flutter_test.dart';

import 'package:archer_fm/arena/arena_economy.dart';
import 'package:archer_fm/arena/arena_map.dart';
import 'package:archer_fm/arena/arena_match.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Match with the local hero standing next to P2's hero, no armies.
  Future<ArenaMatch> duel(String heroId) async {
    final m = ArenaMatch(map: await ArenaMap.load(), localHeroId: heroId);
    for (final army in m.playerArmies.values) {
      for (final u in army.units) {
        u.applyDamage(u.health);
      }
    }
    m.update(const Duration(milliseconds: 50));
    final me = m.localHero, foe = m.heroes[1];
    me
      ..x = 0
      ..y = -18
      ..facingX = 1
      ..facingY = 0;
    foe
      ..x = 2
      ..y = -18
      ..health = 5000; // survive the hit so effects can be observed
    foe.gearHealth = 5000;
    return m;
  }

  test('abilities cost energy, which regenerates; basic attacks are free',
      () async {
    final m = await duel('ranger');
    final me = m.localHero;
    expect(me.energy, ArenaBalance.maxEnergy);
    expect(m.attackWithHero(me, step: 0), isTrue);
    expect(me.energy, ArenaBalance.maxEnergy);
    expect(m.ultimateWithHero(me, 1), isTrue);
    expect(me.energy, ArenaBalance.maxEnergy - m.ultimateEnergyCost(1));
    me.energy = 5;
    me.ultCooldowns[0] = 0;
    expect(m.ultimateWithHero(me, 1), isFalse, reason: 'not enough energy');
    m.update(const Duration(seconds: 5));
    expect(me.energy, closeTo(5 + 5 * ArenaBalance.energyPerSecond, 0.01));
  });

  test('flame burns: damage keeps ticking after the hit', () async {
    final m = await duel('flame');
    final foe = m.heroes[1];
    expect(m.ultimateWithHero(m.localHero, 1), isTrue);
    expect(m.statusEffects[foe.id]?.first.kind, StatusKind.burn);
    final after = foe.health;
    m.update(const Duration(seconds: 2));
    expect(foe.health, lessThan(after));
  });

  test('burn and poison stack', () async {
    final m = await duel('flame');
    final foe = m.heroes[1];
    m.ultimateWithHero(m.localHero, 1);
    m.localHero.ultCooldowns[0] = 0;
    m.localHero.energy = 100;
    m.ultimateWithHero(m.localHero, 1);
    expect(m.statusEffects[foe.id]!.length, 2);
  });

  test('shadow vanish blinks forward', () async {
    final m = await duel('shadow');
    final me = m.localHero;
    final x0 = me.x;
    expect(m.ultimateWithHero(me, 1), isTrue);
    expect(me.x, greaterThan(x0 + 3));
    expect(me.isProtected, isTrue);
  });

  test('storm bolt stuns: the target cannot move or attack', () async {
    final m = await duel('storm');
    final foe = m.heroes[1];
    expect(m.ultimateWithHero(m.localHero, 1), isTrue);
    expect(m.isHeroDisabled(foe), isTrue);
    expect(m.attackWithHero(foe, step: 0), isFalse);
    final x = foe.x;
    m.moveHeroBy(foe, 1, 0, const Duration(milliseconds: 200));
    expect(foe.x, x);
    m.update(const Duration(seconds: 2));
    expect(m.isHeroDisabled(foe), isFalse);
  });

  test('ranger piercing arrow hits along the facing line only', () async {
    final m = await duel('ranger');
    final me = m.localHero, foe = m.heroes[1];
    me.level = 10;
    foe.x = me.x + 9; // far, but on the line
    final before = foe.health;
    expect(m.ultimateWithHero(me, 2), isTrue);
    expect(foe.health, lessThan(before));
    // Behind the hero: not hit.
    me.ultCooldowns[1] = 0;
    me.energy = 100;
    foe.x = me.x - 5;
    final again = foe.health;
    m.ultimateWithHero(me, 2);
    expect(foe.health, again);
  });

  test('locked abilities follow levels 1/10/20/30', () async {
    final m = await duel('ranger');
    expect(m.canUseUltimate(m.localHero, 2), isFalse);
    m.localHero.level = 30;
    for (final slot in [2, 3, 4]) {
      expect(m.canUseUltimate(m.localHero, slot), isTrue);
    }
  });
}
