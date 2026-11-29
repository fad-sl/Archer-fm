import 'package:flutter_test/flutter_test.dart';

import 'package:archer_fm/arena/arena_map.dart';
import 'package:archer_fm/arena/arena_match.dart';

/// Plan rules for the local bots match (PROJECT_STATUS.md, section 3).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ArenaMatch> newMatch({
    Duration duration = const Duration(minutes: 10),
    String hero = 'ranger',
  }) async {
    final map = await ArenaMap.load();
    return ArenaMatch(map: map, matchDuration: duration, localHeroId: hero);
  }

  void destroyAllCrystalsOf(ArenaMatch match, String ownerId) {
    for (final c in match.map.crystals.where((c) => c.ownerId == ownerId)) {
      c.applyDamage(c.maxHealth);
    }
  }

  test('every player starts with seven crystals and zero score', () async {
    final match = await newMatch();
    for (final p in match.map.players) {
      expect(match.aliveCrystalsCount(p.id), 7);
      expect(match.scoreOf(p.id), 0);
    }
  });

  test('local player keeps the chosen hero; bots take the others', () async {
    final match = await newMatch(hero: 'storm');
    expect(match.localHero.heroId, 'storm');
    expect(match.heroes.map((h) => h.heroId).toSet(),
        {'ranger', 'flame', 'shadow', 'storm'});
  });

  test('unknown hero id is rejected', () async {
    final map = await ArenaMap.load();
    expect(() => ArenaMatch(map: map, localHeroId: 'nobody'),
        throwsArgumentError);
  });

  test('castle cannot be attacked directly', () async {
    final match = await newMatch();
    final attacker = match.heroes.first;
    expect(match.isCastleVulnerable('P2'), isFalse);
    expect(match.damageCastle(attacker, 'P2', 99999), isFalse);
  });

  test('castle falls with the last crystal but the player stays', () async {
    final match = await newMatch();
    destroyAllCrystalsOf(match, 'P2');
    match.update(const Duration(milliseconds: 100));
    expect(match.isCastleDestroyed('P2'), isTrue);
    expect(match.isEliminated('P2'), isFalse);
    expect(match.isOver, isFalse, reason: 'three players still own crystals');
  });

  test('match ends at once when only one player owns crystals', () async {
    final match = await newMatch();
    for (final id in ['P2', 'P3', 'P4']) {
      destroyAllCrystalsOf(match, id);
    }
    match.update(const Duration(milliseconds: 100));
    expect(match.isOver, isTrue);
    expect(match.winnerId, 'P1');
  });

  test('time up: highest score wins', () async {
    final match = await newMatch(duration: const Duration(minutes: 10));
    match.scores['P3'] = 300;
    match.scores['P1'] = 100;
    match.update(const Duration(minutes: 10));
    expect(match.isOver, isTrue);
    expect(match.winnerId, 'P3');
    expect(match.remainingTime, Duration.zero);
  });

  test('time up with tied score: more crystals wins', () async {
    final match = await newMatch();
    match.scores['P1'] = 200;
    match.scores['P2'] = 200;
    final p1Crystal =
        match.map.crystals.firstWhere((c) => c.ownerId == 'P1');
    p1Crystal.applyDamage(p1Crystal.maxHealth);
    match.update(const Duration(minutes: 10));
    expect(match.winnerId, 'P2');
  });

  test('simulation stops after the match is over', () async {
    final match = await newMatch();
    match.update(const Duration(minutes: 10));
    final elapsed = match.elapsedMatch;
    match.update(const Duration(seconds: 5));
    expect(match.elapsedMatch, elapsed);
  });

  test('respawn after 10 seconds with 5 seconds of protection', () async {
    final match = await newMatch();
    final hero = match.heroes[1];
    hero.applyDamage(hero.health.toDouble());
    expect(hero.isAlive, isFalse);
    expect(hero.respawnRemaining, 10);
    match.update(const Duration(seconds: 9));
    expect(hero.isAlive, isFalse);
    match.update(const Duration(milliseconds: 1100));
    expect(hero.isAlive, isTrue);
    expect(hero.isProtected, isTrue);
    expect(hero.applyDamage(9999), isFalse);
    expect(hero.health, hero.maxHealth);
    match.update(const Duration(seconds: 5));
    expect(hero.isProtected, isFalse);
  });

  test('destroying an enemy crystal with an attack scores points', () async {
    final match = await newMatch();
    for (final unit in match.playerArmies['P2']!.units) {
      unit.applyDamage(unit.health);
    }
    match.update(const Duration(milliseconds: 50));
    final hero = match.localHero;
    final target =
        match.map.crystals.firstWhere((c) => c.ownerId == 'P2');
    target.health = 1;
    hero.x = target.x;
    hero.y = target.y - 1.5;
    expect(match.attackWithHero(hero, step: 0), isTrue);
    expect(target.isAlive, isFalse);
    expect(match.scoreOf(hero.ownerId), ArenaMatch.scoreCrystal);
  });

  test('allowed durations follow the plan', () {
    expect(ArenaMatch.allowedDurationsMinutes, [10, 20, 30, 45, 60]);
  });

  test('equipped gear raises the local hero health and damage only',
      () async {
    final map = await ArenaMap.load();
    final match = ArenaMatch(
        map: map, localGearHealth: 120, localGearAttack: 20);
    expect(match.localHero.maxHealth, match.heroes[1].maxHealth + 120);
    expect(match.localHero.health, match.localHero.maxHealth);
    expect(match.damageScale(match.localHero),
        closeTo(match.damageScale(match.heroes[1]) + 0.2, 1e-9));
  });
}
